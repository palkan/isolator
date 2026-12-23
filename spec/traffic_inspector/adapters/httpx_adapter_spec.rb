# frozen_string_literal: true

require "spec_helper"

describe HTTPX do
  include_context "HTTP request subscriptions"

  let(:url) { "#{FakeWeb.url}/?lang=ruby" }

  it "inspects requests and responses" do
    response = nil
    expect {
      response = HTTPX.post("#{FakeWeb.url}/data", params: {lang: "ruby"}, body: "author=Matz",
        headers: {"x-custom" => "value"})
    }.to change { FakeWeb.requests.size }.by(1)

    expect(response.status).to eq 201
    expect(response.to_s).to eq "Created"
    expect_attempt(client: :httpx, method: :post, path: "/data?lang=ruby", status: 201)
  end

  it "inspects each request in a batch" do
    responses = HTTPX.request("GET", [url, "#{FakeWeb.url}/?lang=other"])

    expect(responses.map(&:status)).to eq [200, 200]
    expect(captured_requests.map(&:request_uri)).to eq ["/?lang=ruby", "/?lang=other"]
    expect(captured_outcomes.map { |_, outcome| outcome.status }).to eq [200, 200]
  end

  it "preserves lazy streaming responses" do
    response = HTTPX.plugin(:stream).get(url, stream: true)
    expect(captured_requests).to be_empty

    expect(response.each.to_a.join).to eq "OK"
    expect_attempt(client: :httpx, method: :get, path: "/?lang=ruby", status: 200)
  end

  it "reports an error response without changing the return value" do
    listener = TCPServer.new("127.0.0.1", 0)
    port = listener.addr[1]
    listener.close

    response = HTTPX.get("http://127.0.0.1:#{port}/")
    expect(response).to be_a(HTTPX::ErrorResponse)
    expect(captured_outcomes.size).to eq 1
    expect(captured_outcomes.first.last.exception_class).to eq response.error.class
    expect(captured_outcomes.first.last).to be_dispatched
  end

  it "skips inactive subscriptions" do
    before_subscription.disable!
    after_subscription.disable!
    expect(HTTPX.get(url).status).to eq 200
    expect(captured_requests).to be_empty
    expect(captured_outcomes).to be_empty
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
