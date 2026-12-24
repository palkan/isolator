# frozen_string_literal: true

require "net/http"
require "traffic_inspector/core"

describe "TrafficInspector core entry point" do
  it "loads the API without activating adapters and allows deferred activation" do
    expect(defined?(TrafficInspector::Adapters::NetHttpAdapter)).to be_nil

    expect(TrafficInspector.active_adapters).to eq []
    calls = []
    TrafficInspector.before_request { |request| calls << request }
    request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.com",
      port: 443, path: "/", client: :net_http)

    expect(TrafficInspector.instrument(request) { :response }).to eq :response
    expect(calls).to eq [request]
    expect(defined?(TrafficInspector::Adapters::NetHttpAdapter)).to be_nil

    expect(TrafficInspector.activate).to eq [:net_http]
    expect(TrafficInspector.activate).to eq []
    expect(TrafficInspector.active_adapters).to eq [:net_http]
    expect(Net::HTTP.ancestors.count(TrafficInspector::Adapters::NetHttpAdapter)).to eq 1

    require "httpclient"
    expect(defined?(TrafficInspector::Adapters::HTTPClientAdapter)).to be_nil

    expect(TrafficInspector.activate).to eq [:httpclient]
    TrafficInspector.reset!
    expect(TrafficInspector.active_adapters).to contain_exactly(:net_http, :httpclient)

    require "excon"
    require "traffic_inspector"
    expect(TrafficInspector.active_adapters).to contain_exactly(:net_http, :httpclient, :excon)
    expect(HTTPClient.ancestors).to include TrafficInspector::Adapters::HTTPClientAdapter
  end
end
