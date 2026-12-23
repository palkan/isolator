# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector::Request do
  it "normalizes the method and scheme and separates the query from the path" do
    request = described_class.new(method: :get, scheme: "HTTPS", host: "example.com",
      port: "443", path: "/events?limit=3", client: "net_http")

    expect(request.to_h).to eq(method: "GET", scheme: "https", host: "example.com",
      port: 443, path: "/events", client: :net_http, query: "limit=3")
    expect(request.request_uri).to eq "/events?limit=3"
  end

  it "copies and freezes the request attributes" do
    host = +"example.com"
    path = +"/events"
    query = +"limit=3"
    request = described_class.new(method: :post, scheme: :https, host: host,
      port: 443, path: path, client: :net_http, query: query)

    host.replace("other.com")
    path.replace("/other")
    query.clear

    expect(request.host).to eq "example.com"
    expect(request.path).to eq "/events"
    expect(request.query).to eq "limit=3"
    expect(request).to be_frozen
    expect([request.method, request.scheme, request.host, request.path, request.query]).to all(be_frozen)
    expect(Ractor.shareable?(request)).to be true if defined?(Ractor)
  end

  it "uses the root path for an empty path" do
    request = described_class.new(method: :get, scheme: :http, host: "example.com",
      port: 80, path: "", client: :httpx)

    expect(request.request_uri).to eq "/"
    expect(request.query).to be_nil
  end
end
