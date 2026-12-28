# frozen_string_literal: true

require "isolator/ssrf"

Isolator.config.raise_exceptions = true

describe Isolator::SSRF do
  it "checks requests without loading other adapters or filtering libraries" do
    expect(defined?(SsrfFilter)).to be_nil
    expect(Isolator.adapters.keys).to eq(["ssrf"])
    request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.org",
      port: 443, path: "/", client: :net_http)
    expect { TrafficInspector.instrument(request) { :sent } }.to raise_error(Isolator::UnfilteredRequestError)
  end

  it "checks requests in workers independently of the main Ractor" do
    skip unless defined?(Ractor) && Ractor.respond_to?(:shareable_proc)

    Isolator::Ignorer.register({"ssrf" => [{"origin" => "https://allowed.test"}]}, path: "rules.yml")
    worker = described_class.filtered do
      Ractor.new do
        request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.org",
          port: 443, path: "/", client: :net_http)
        results = []
        results << TrafficInspector.instrument(request.with(host: "allowed.test")) { :allowed }
        results << Isolator::SSRF.filtered { TrafficInspector.instrument(request) { :filtered } }
        TrafficInspector.instrument(request) { :unexpected }
      rescue Isolator::UnfilteredRequestError
        results << :blocked
      end
    end
    expect(worker.value).to eq([:allowed, :filtered, :blocked])
  end

  it "scopes filtering to the current fiber" do
    described_class.filtered do
      expect(Thread.new { Isolator::SSRF.filtered? }.value).to be(false)
      expect(Fiber.new { Isolator::SSRF.filtered? }.resume).to be(false)
      expect { described_class.filtered { raise "failed" } }.to raise_error("failed")
      expect(described_class).to be_filtered
    end
    expect(described_class).not_to be_filtered
  end
end
