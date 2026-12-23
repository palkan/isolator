# frozen_string_literal: true

require "spec_helper"

describe Typhoeus do
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }
  let(:get_request) { Typhoeus::Request.new("127.0.0.1:#{FakeWeb.port}/?lang=ruby&author=matz", method: :get, headers: headers).run }
  let(:get_request_dynamic_params) do
    Typhoeus::Request.new("127.0.0.1:#{FakeWeb.port}/?lang=ruby",
      method: :get,
      headers: headers,
      params: {author: "matz"}).run
  end
  let(:post_request) { Typhoeus::Request.new("127.0.0.1:#{FakeWeb.port}/data?lang=ruby", method: :post, body: "author=Matz").run }

  let(:post_json) do
    Typhoeus::Request.new("127.0.0.1:#{FakeWeb.port}/json",
      method: :post,
      body: JSON.generate({"lang" => "Ruby", "author" => "Matz"}),
      headers: {"Content-Type" => "application/json"}).run
  end

  context "with Hydra" do
    include_context "HTTP request subscriptions"

    it "inspects requests made through Hydra" do
      hydra = Typhoeus::Hydra.new
      first = Typhoeus::Request.new("#{FakeWeb.url}/?lang=ruby")
      second = Typhoeus::Request.new("#{FakeWeb.url}/?lang=other")
      hydra.queue(first)
      hydra.queue(second)

      expect { hydra.run }.to change { FakeWeb.requests.size }.by(2)
      expect(captured_requests.map(&:request_uri)).to contain_exactly("/?lang=ruby", "/?lang=other")
      expect(captured_outcomes.map { |_, outcome| outcome.status }).to eq [200, 200]
    end
  end

  it_behaves_like "an inspected HTTP client", :ethon
end
