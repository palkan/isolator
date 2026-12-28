# frozen_string_literal: true

require "isolator"
require "webmock"
require "vcr"
require "tmpdir"
require "logger"
require "ssrf_filter"
require "isolator/ssrf"
require_relative "../../../support/fake_web"

WebMock.enable!
WebMock.allow_net_connect!

describe Isolator::SSRF do
  include WebMock::API

  let(:url) { "https://example.org/webhook" }
  let(:adapter) { Isolator.adapters.ssrf }

  before do
    Isolator.config.raise_exceptions = true
    stub_request(:any, url).to_return(body: "OK")
  end

  after do
    WebMock.reset!
    Isolator.clear_transactions!
    Isolator.config.report = nil
    Isolator.config.logger = nil
  end

  it "blocks unfiltered requests before dispatch and respects both toggles" do
    expect { Net::HTTP.get(URI(FakeWeb.url)) }.to raise_error(Isolator::UnfilteredRequestError)
    expect(FakeWeb.requests).to be_empty
    expect(Isolator.disable { Net::HTTP.get(URI(url)) }).to eq("OK")
    adapter.disable!
    expect(Net::HTTP.get(URI(url))).to eq("OK")
  ensure
    adapter.enable!
  end

  it "marks SsrfFilter dispatches and restores the previous state" do
    resolver = ->(_) { [IPAddr.new("93.184.216.34")] }
    response = SsrfFilter.post(url, resolver:) { |res| expect(res.code).to eq("200") }
    expect(response.code).to eq("200")
    expect { SsrfFilter.get(url, resolver: ->(_) { raise "failed" }) }.to raise_error("failed")
    expect { Net::HTTP.get(URI(url)) }.to raise_error(Isolator::UnfilteredRequestError)
  end

  it "keeps transaction checks active for filtered and ignored requests" do
    Isolator.incr_transactions!(42)
    expect { described_class.filtered { Net::HTTP.get(URI(url)) } }.to raise_error(Isolator::HTTPError)
    predicate = adapter.ignore_if { |op| op.request.host == "example.org" }.last
    expect { Net::HTTP.get(URI(url)) }.to raise_error(Isolator::HTTPError)
  ensure
    adapter.remove_ignore(predicate)
  end

  it "checks ignored HTTP requests inside transactions" do
    predicate = Isolator.adapters.http.ignore_if { true }.last
    Isolator.incr_transactions!(42)
    expect { Net::HTTP.get(URI(url)) }.to raise_error(Isolator::UnfilteredRequestError)
  ensure
    Isolator.adapters.http.remove_ignore(predicate)
  end

  it "leaves sandbox enforcement to the HTTP adapter" do
    allow(Isolator).to receive(:sandbox?).and_return(true)
    expect { described_class.filtered { Net::HTTP.get(URI(url)) } }.to raise_error(Isolator::HTTPError, /sandbox/)
    Isolator.adapters.http.disable!
    expect(described_class.filtered { Net::HTTP.get(URI(url)) }).to eq("OK")
  ensure
    Isolator.adapters.http.enable!
  end

  it "logs and reports without raising when configured" do
    reports = []
    log = StringIO.new
    Isolator.config.raise_exceptions = false
    Isolator.config.report = reports.method(:push)
    Isolator.config.logger = Logger.new(log)
    Isolator.incr_transactions!(42)
    expect(Net::HTTP.get(URI(url))).to eq("OK")
    expect(reports.map(&:class)).to eq([Isolator::HTTPError, Isolator::UnfilteredRequestError])
    expect(log.string).to include("GET example.org")
  end

  it "combines exact YAML origins with other request fields" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "rules.yml")
      File.write(path, "ssrf:\n  - origin: https://EXAMPLE.org\n    method: GET\n")
      rules = Isolator::Ignorer.prepare(path:)
      expect(Net::HTTP.get(URI(url))).to eq("OK")
      expect { Net::HTTP.post(URI(url), "") }.to raise_error(Isolator::UnfilteredRequestError)
      %w[https://example.org.invalid https://example.org:8443 http://example.org:443].each do |other|
        stub_request(:get, other)
        expect { Net::HTTP.get(URI(other)) }.to raise_error(Isolator::UnfilteredRequestError)
      end
    ensure
      adapter.remove_ignore(rules.fetch(adapter)) if rules
    end
  end

  it "rejects malformed or overly specific origins" do
    %w[example.org ftp://example.org https:// https://user@example.org https://example.org/path
      https://*.example.org https://example.org: https://example.org?q https://example.org#fragment https://example.org:99999].each do |origin|
      expect { Isolator::Ignorer.register({"ssrf" => [{"origin" => origin}]}, path: "rules.yml") }
        .to raise_error(Isolator::Ignorer::ParseError, /origin/)
    end
  end

  it "supports inline SSRF ignores" do
    Dir.mktmpdir do |dir|
      Isolator.config.inline_ignores = [dir]
      path = File.join(dir, "client.rb")
      File.write(path, "Net::HTTP.get(URI('#{url}')) # isolator:disable ssrf")
      expect { load path }.not_to raise_error
      expect { Net::HTTP.get(URI(url)) }.to raise_error(Isolator::UnfilteredRequestError)
    ensure
      Isolator.config.inline_ignores = false
    end
  end

  it "checks VCR replays" do
    Dir.mktmpdir do |dir|
      VCR.configure do |config|
        config.cassette_library_dir = dir
        config.hook_into :webmock
        config.allow_http_connections_when_no_cassette = true
      end
      uri = URI(FakeWeb.url)
      VCR.use_cassette("ssrf", record: :once) { described_class.filtered { Net::HTTP.get(uri) } }
      VCR.use_cassette("ssrf", record: :none) do
        expect { Net::HTTP.get(uri) }.to raise_error(Isolator::UnfilteredRequestError)
      end
    end
  ensure
    FakeWeb.requests.clear
  end
end
