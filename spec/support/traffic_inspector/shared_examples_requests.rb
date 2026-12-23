# frozen_string_literal: true

RSpec.shared_context "HTTP request subscriptions" do
  let(:captured_requests) { [] }
  let(:captured_outcomes) { [] }
  let(:before_subscription) { TrafficInspector.before_request { |request| captured_requests << request } }
  let(:after_subscription) { TrafficInspector.after_request { |request, outcome| captured_outcomes << [request, outcome] } }

  before do
    before_subscription
    after_subscription
  end

  def expect_attempt(client:, method:, path:, status:, port: FakeWeb.port)
    expect(captured_requests.size).to eq 1
    request = captured_requests.first
    expect(request).to eq TrafficInspector::Request.new(
      method: method, scheme: :http, host: "127.0.0.1",
      port: port, path: path, client: client
    )
    expect(captured_outcomes.size).to eq 1
    observed_request, outcome = captured_outcomes.first
    expect(observed_request).to equal(request)
    expect(outcome.status).to eq status
    expect(outcome).to be_dispatched
    expect(outcome).not_to be_failed
    expect(outcome.duration).to be >= 0
  end
end

RSpec.shared_examples "an inspected HTTP client" do |client|
  include_context "HTTP request subscriptions"

  it "inspects a GET request" do
    expect { get_request }.to change { FakeWeb.requests.size }.by(1)
    path = (client == :httpclient) ? "/?lang=ruby&author=matz&" : "/?lang=ruby&author=matz"
    expect_attempt(client: client, method: :get, path: path, status: 200)
    expect(TrafficInspector.data).to be_empty
  end

  it "inspects a GET request with dynamic params" do
    get_request_dynamic_params
    path = (client == :excon) ? "/?author=matz&lang=ruby" : "/?lang=ruby&author=matz"
    expect_attempt(client: client, method: :get, path: path, status: 200)
  end

  it "inspects a POST request" do
    post_request
    expect_attempt(client: client, method: :post, path: "/data?lang=ruby", status: 201)
  end

  it "inspects a JSON request" do
    post_json
    expect_attempt(client: client, method: :post, path: "/json", status: 200)
  end

  it "skips mapping when no subscriptions are active" do
    before_subscription.disable!
    after_subscription.disable!

    expect(TrafficInspector::Request).not_to receive(:new)
    expect { get_request }.to change { FakeWeb.requests.size }.by(1)
    expect(captured_requests).to be_empty
    expect(captured_outcomes).to be_empty
  end

  it "blocks dispatch and reports the failure when a before callback raises" do
    error = Class.new(StandardError)
    TrafficInspector.before_request { raise error, "blocked" }

    expect { expect { get_request }.to raise_error(error, "blocked") }.not_to change { FakeWeb.requests.size }
    expect(captured_requests.size).to eq 1
    expect(captured_outcomes.size).to eq 1
    expect(captured_outcomes.first.last).to be_blocked
    expect(captured_outcomes.first.last.exception_class).to eq error
  end

  it "preserves Isolator transaction checks" do
    expect {
      User.transaction do
        User.first
        expect { get_request }.to raise_error(Isolator::HTTPError, %r{GET 127\.0\.0\.1:#{FakeWeb.port}/})
      end
    }.not_to change { FakeWeb.requests.size }
  end
end
