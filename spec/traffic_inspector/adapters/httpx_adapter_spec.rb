# frozen_string_literal: true

require "spec_helper"

describe HTTPX do
  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  it "inspects requests and responses", enabled: true do
    response = nil
    expect {
      response = HTTPX.post("#{FakeWeb.url}/data", params: {lang: "ruby"}, body: "author=Matz",
        headers: {"x-custom" => "value"})
    }.to change { FakeWeb.requests.size }.by(1)

    expect(response.status).to eq 201
    expect(response.to_s).to eq "Created"
    expect(TrafficInspector.data.size).to eq 1
    item = TrafficInspector.data.first
    expect(item.request.to_h).to include(host: "127.0.0.1", port: FakeWeb.port,
      method: "POST", query: "/data?lang=ruby", body: "author=Matz",
      headers: include("x-custom" => "value"))
    expect(item.response.to_h).to include(status: 201, body: "Created", timing: 0.0006)
  end

  it "inspects each request in a batch", enabled: true do
    responses = HTTPX.request("GET", [url, "#{FakeWeb.url}/?lang=other"])

    expect(responses.map(&:status)).to eq [200, 200]
    expect(TrafficInspector.data.map { |item| item.request.query }).to eq ["/?lang=ruby", "/?lang=other"]
    expect(TrafficInspector.data.map { |item| item.response.body }).to eq ["OK", "OK"]
  end

  it "preserves lazy streaming responses", enabled: true do
    response = HTTPX.plugin(:stream).get(url, stream: true)
    expect(TrafficInspector.data).to be_empty

    expect(response.each.to_a.join).to eq "OK"
    expect(TrafficInspector.data.size).to eq 1
    expect(TrafficInspector.data.first.response.status).to eq 200
  end

  it "does not store disabled requests" do
    expect(HTTPX.get(url).status).to eq 200
    expect(TrafficInspector.data).to be_empty
  end

  it "blocks a request within a transaction" do
    expect {
      User.transaction do
        User.first
        expect { HTTPX.get(url) }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{FakeWeb.port}/\?lang=ruby})
      end
    }.not_to change { FakeWeb.requests.size }
  end
end
