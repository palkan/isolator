# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

require "isolator"
require "excon"
require "webmock"
require "vcr"
require "faraday"
require "vcr/middleware/faraday"
require "tmpdir"
require_relative "../../../support/fake_web"

WebMock.enable!
WebMock.allow_net_connect!

describe "HTTP stubs and replays" do
  include WebMock::API

  around do |example|
    Dir.mktmpdir do |directory|
      VCR.configure do |config|
        config.cassette_library_dir = directory
        config.hook_into :webmock
        config.allow_http_connections_when_no_cassette = true
      end

      TrafficInspector.enable!
      example.run
    end
  ensure
    TrafficInspector.reset!
    WebMock.reset!
  end

  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  it "stores a WebMock stub loaded after TrafficInspector" do
    stub_request(:get, url).to_return(status: 201, body: "Stubbed", headers: {"x-test" => "yes"})

    expect { expect(Net::HTTP.get(URI(url))).to eq "Stubbed" }.not_to change { FakeWeb.requests.size }
    expect(TrafficInspector.data.size).to eq 1
    item = TrafficInspector.data.first
    expect(item.request.to_h).to include(method: "GET", host: "127.0.0.1", port: FakeWeb.port, query: "/?lang=ruby")
    expect(item.response.to_h).to include(status: 201, body: "Stubbed", headers: include("X-Test" => "yes"))
  end

  it "preserves a simulated network failure" do
    stub_request(:get, url).to_raise(SocketError)

    expect { Net::HTTP.get(URI(url)) }.to raise_error(SocketError)
    expect(TrafficInspector.data.size).to eq 1
    expect(TrafficInspector.data.first.response).to be_nil
  end

  it "does not duplicate a stubbed Excon request" do
    stub_request(:get, "#{FakeWeb.url}/").to_return(status: 200, body: "Stubbed")

    expect(Excon.get(FakeWeb.url).body).to eq "Stubbed"
    expect(TrafficInspector.data.size).to eq 1
    expect(TrafficInspector.data.first.response.body).to eq "Stubbed"
  end

  it "stores real requests and WebMock cassette replays once each" do
    VCR.use_cassette("webmock", record: :once) do
      expect { expect(Net::HTTP.get(URI(url))).to eq "OK" }.to change { FakeWeb.requests.size }.by(1)
    end
    expect(TrafficInspector.data.size).to eq 1

    TrafficInspector.clear!
    VCR.use_cassette("webmock", record: :none) do
      expect { expect(Net::HTTP.get(URI(url))).to eq "OK" }.not_to change { FakeWeb.requests.size }
    end
    expect(TrafficInspector.data.size).to eq 1
    expect(TrafficInspector.data.first.response.body).to eq "OK"
  end

  it "stores and blocks Faraday cassette replays" do
    connection = Faraday.new do |builder|
      builder.use VCR::Middleware::Faraday
      builder.adapter :net_http
    end

    VCR.use_cassette("faraday", record: :once) do
      expect { expect(connection.get(url).body).to eq "OK" }.to change { FakeWeb.requests.size }.by(1)
    end
    expect(TrafficInspector.data.size).to eq 1
    TrafficInspector.clear!

    VCR.use_cassette("faraday", record: :none) do
      expect { expect(connection.get(url).body).to eq "OK" }.not_to change { FakeWeb.requests.size }
    end
    expect(TrafficInspector.data.size).to eq 1
    expect(TrafficInspector.data.first.response.body).to eq "OK"

    VCR.use_cassette("faraday", record: :none) do
      Isolator.incr_transactions!(42)
      begin
        expect { connection.get(url) }.to raise_error(Isolator::HTTPError)
      ensure
        Isolator.decr_transactions!(42)
      end
    end
  ensure
    connection&.close
  end
end
