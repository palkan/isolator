# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

require "isolator"
require "excon"
require "webmock"
require "vcr"
require "faraday"
require "vcr/middleware/faraday"
require "tmpdir"
require "tempfile"
require_relative "../../../support/fake_web"
require_relative "../../../support/traffic_inspector/subscription_cleanup"

WebMock.enable!
WebMock.allow_net_connect!

describe "HTTP stubs and replays" do
  include WebMock::API

  let(:requests) { [] }
  let(:outcomes) { [] }

  around do |example|
    Dir.mktmpdir do |directory|
      VCR.configure do |config|
        config.cassette_library_dir = directory
        config.hook_into :webmock
        config.allow_http_connections_when_no_cassette = true
      end

      TrafficInspector.activate
      example.run
    end
  ensure
    WebMock.reset!
  end

  before do
    TrafficInspector.before_request { |request| requests << request }
    TrafficInspector.after_request { |request, outcome| outcomes << [request, outcome] }
  end

  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  it "inspects a WebMock stub loaded after TrafficInspector" do
    expect(TrafficInspector.active_adapters).to include(:webmock, :vcr)
    stub_request(:get, url).to_return(status: 201, body: "Stubbed", headers: {"x-test" => "yes"})

    expect { expect(Net::HTTP.get(URI(url))).to eq "Stubbed" }.not_to change { FakeWeb.requests.size }
    expect(requests).to eq [TrafficInspector::Request.new(method: :get, scheme: :http, host: "127.0.0.1",
      port: FakeWeb.port, path: "/?lang=ruby", client: :webmock)]
    expect(outcomes.size).to eq 1
    expect(outcomes.first.first).to equal(requests.first)
    expect(outcomes.first.last.status).to eq 201
  end

  it "blocks a dynamic stub before evaluating its response" do
    stub_request(:get, url).to_return { raise "stub evaluated" }
    TrafficInspector.before_request { raise "blocked" }

    expect { Net::HTTP.get(URI(url)) }.to raise_error("blocked")
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1
    expect(outcomes.first.last).to be_blocked
  end

  it "blocks a WebMock stub inside a transaction before evaluating its response" do
    stub_request(:get, url).to_return { raise "stub evaluated" }

    Isolator.incr_transactions!(42)
    begin
      expect { Net::HTTP.get(URI(url)) }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{FakeWeb.port}/\?lang=ruby})
    ensure
      Isolator.decr_transactions!(42)
    end

    expect(outcomes.size).to eq 1
    expect(outcomes.first.last).to be_blocked
    expect(outcomes.first.last.exception_class).to eq Isolator::HTTPError
  end

  it "ignores WebMock stubs but checks real requests to the same URL" do
    stub = stub_request(:get, url).to_return(status: 200, body: "Stubbed")
    Isolator.incr_transactions!(42)

    adapter = Isolator.adapters.http
    Tempfile.create("ignores") do |file|
      file.write("http:\n  - client: webmock\n")
      file.flush
      Isolator::Ignorer.prepare(path: file.path)
    end
    predicate = adapter.ignores.last

    expect(Net::HTTP.get(URI(url))).to eq "Stubbed"
    remove_request_stub(stub)
    expect { Net::HTTP.get(URI(url)) }.to raise_error(Isolator::HTTPError, /\[net_http\] GET/)
  ensure
    adapter.ignores.delete(predicate) if predicate
    Isolator.decr_transactions!(42)
  end

  it "preserves a simulated network failure" do
    stub_request(:get, url).to_raise(SocketError)

    expect { Net::HTTP.get(URI(url)) }.to raise_error(SocketError)
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1
    expect(outcomes.first.last.exception_class).to eq SocketError
  end

  it "does not duplicate a stubbed Excon request" do
    stub_request(:get, "#{FakeWeb.url}/").to_return(status: 200, body: "Stubbed")

    expect(Excon.get(FakeWeb.url).body).to eq "Stubbed"
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1
    expect(outcomes.first.last.status).to eq 200
  end

  it "keeps simultaneous identical stubbed requests separate" do
    stub_request(:get, url).to_return(status: 200, body: "Stubbed")
    entered = Queue.new
    release = Queue.new
    TrafficInspector.around_request do |request, &dispatch|
      entered << request
      release.pop
      dispatch.call
    end

    workers = Array.new(2) { Thread.new { Net::HTTP.get(URI(url)) } }
    begin
      2.times { expect(entered.pop(timeout: 5)).to be_a(TrafficInspector::Request) }
    ensure
      release.close
      workers.each(&:join)
    end

    expect(workers.map(&:value)).to eq ["Stubbed", "Stubbed"]
    expect(requests.size).to eq 2
    expect(requests.first).not_to equal(requests.last)
    expect(outcomes.map { |request, _| request.object_id }).to match_array(requests.map(&:object_id))
    expect(outcomes.map { |_, outcome| outcome.status }).to eq [200, 200]
  end

  it "reports a stubbed transport once in log-only mode" do
    stub_request(:get, "#{FakeWeb.url}/").to_return(status: 200, body: "Stubbed")
    Isolator.config.raise_exceptions = false
    Isolator.incr_transactions!(42)

    expect(Isolator).to receive(:notify).once.and_call_original
    expect(Excon.get(FakeWeb.url).body).to eq "Stubbed"
  ensure
    Isolator.decr_transactions!(42)
    Isolator.config.raise_exceptions = true
  end

  it "inspects nested stubbed requests independently" do
    calls = 0
    stub_request(:get, url).to_return do
      calls += 1
      Net::HTTP.get(URI(url)) if calls == 1
      {status: 200, body: "OK"}
    end

    expect(Net::HTTP.get(URI(url))).to eq "OK"
    expect(calls).to eq 2
    expect(requests.size).to eq 2
    expect(outcomes.size).to eq 2
  end

  it "inspects real requests and WebMock cassette replays once each" do
    VCR.use_cassette("webmock", record: :once) do
      expect { expect(Net::HTTP.get(URI(url))).to eq "OK" }.to change { FakeWeb.requests.size }.by(1)
    end
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1

    requests.clear
    outcomes.clear
    VCR.use_cassette("webmock", record: :none) do
      expect { expect(Net::HTTP.get(URI(url))).to eq "OK" }.not_to change { FakeWeb.requests.size }
    end
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1
    expect(outcomes.first.last.status).to eq 200
  end

  it "inspects and blocks Faraday cassette replays" do
    connection = Faraday.new do |builder|
      builder.use VCR::Middleware::Faraday
      builder.adapter :net_http
    end

    VCR.use_cassette("faraday", record: :once) do
      expect { expect(connection.get(url).body).to eq "OK" }.to change { FakeWeb.requests.size }.by(1)
    end
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1
    requests.clear
    outcomes.clear

    VCR.use_cassette("faraday", record: :none) do
      expect { expect(connection.get(url).body).to eq "OK" }.not_to change { FakeWeb.requests.size }
    end
    expect(requests.size).to eq 1
    expect(outcomes.size).to eq 1
    expect(outcomes.first.last.status).to eq 200

    events = []
    subscription = TrafficInspector.around_request do |request, &dispatch|
      events << [:before, request.client]
      response = dispatch.call
      events << [:after, response.status]
    end

    VCR.use_cassette("faraday", record: :none) do
      expect(connection.get(url).body).to eq "OK"
    end
    expect(events).to eq [[:before, :vcr], [:after, 200]]
    subscription.unsubscribe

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
