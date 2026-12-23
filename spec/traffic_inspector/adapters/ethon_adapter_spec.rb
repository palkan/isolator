# frozen_string_literal: true

require "spec_helper"

describe Ethon do
  let(:headers) { {"accept-encoding" => "gzip;q=1.0,deflate;q=0.6,identity;q=0.3", "accept" => "*/*", "user-agent" => "Ruby", "host" => "127.0.0.1:#{FakeWeb.port}"} }
  let(:get_request) do
    easy = Ethon::Easy.new
    easy.http_request("#{FakeWeb.url}/?lang=ruby&author=matz", :get, headers: headers)
    easy.perform
  end

  let(:get_request_dynamic_params) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/?lang=ruby", :get, params: {author: "matz"}, headers: headers)
    easy.perform
  end

  let(:post_request) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/data?lang=ruby", :post, body: "author=Matz")
    easy.perform
  end
  let(:post_json) do
    easy = Ethon::Easy.new
    easy.http_request("127.0.0.1:#{FakeWeb.port}/json",
      :post,
      headers: {"Content-Type" => "application/json; charset=UTF-8"},
      body: JSON.generate({"lang" => "Ruby", "author" => "Matz"}))
    easy.perform
  end

  it_behaves_like "an inspected HTTP client", :ethon

  it "preserves completion errors and allows the handle to be reused" do
    outcomes = []
    TrafficInspector.after_request { |_, outcome| outcomes << outcome }
    failure = RuntimeError.new("completion failed")
    easy = Ethon::Easy.new
    easy.http_request(FakeWeb.url, :get)
    easy.on_complete { raise failure }

    expect { easy.perform }.to raise_error(RuntimeError) { |error| expect(error).to equal(failure) }
    easy.reset
    easy.http_request(FakeWeb.url, :get)
    expect(easy.perform).to eq :ok

    expect(outcomes.map(&:exception_class)).to eq [RuntimeError, nil]
    expect(outcomes.last.status).to eq 200
  end
end
