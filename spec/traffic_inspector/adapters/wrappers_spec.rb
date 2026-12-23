# frozen_string_literal: true

require "spec_helper"
require "faraday"
require "faraday/excon"
require "httparty"
require "rest-client"

describe "HTTP wrapper clients" do
  include_context "HTTP request subscriptions"

  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  shared_examples "an inspected wrapper" do |transport|
    it "reports one attempt through #{transport} and preserves the response" do
      expect { expect(get_request.body).to eq "OK" }.to change { FakeWeb.requests.size }.by(1)
      expect_attempt(client: transport, method: :get, path: "/?lang=ruby", status: 200)
    end

    it "propagates the transaction violation before sending a request" do
      User.transaction do
        User.first
        expect {
          expect { get_request }.to raise_error(Isolator::HTTPError)
        }.not_to change { FakeWeb.requests.size }
      end

      expect(captured_outcomes.size).to eq 1
      expect(captured_outcomes.first.last).to be_blocked
    end
  end

  %i[net_http excon].each do |transport|
    context "with Faraday and #{transport}" do
      let(:connection) { Faraday.new { |builder| builder.adapter transport } }
      let(:get_request) { connection.get(url) }

      after { connection.close }

      include_examples "an inspected wrapper", transport
    end
  end

  context "with HTTParty" do
    let(:get_request) { HTTParty.get(url) }

    include_examples "an inspected wrapper", :net_http

    it "reports both sides of a redirect" do
      expect {
        expect(HTTParty.get("#{FakeWeb.url}/redirect").body).to eq "OK"
      }.to change { FakeWeb.requests.size }.by(2)

      expect(captured_requests.map(&:request_uri)).to eq ["/redirect", "/?redirected=true"]
      expect(captured_outcomes.map { |_, outcome| outcome.status }).to eq [302, 200]
    end
  end

  context "with RestClient" do
    let(:get_request) { RestClient.get(url) }

    include_examples "an inspected wrapper", :net_http
  end
end
