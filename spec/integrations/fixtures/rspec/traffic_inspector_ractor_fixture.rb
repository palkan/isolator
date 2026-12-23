# frozen_string_literal: true

require "traffic_inspector/core"
require_relative "../../../support/fake_web"

describe "TrafficInspector Ractor support" do
  after { TrafficInspector.reset! }

  it "keeps callbacks and activation local while sharing immutable request and outcome values" do
    request = TrafficInspector::Request.new(method: :get, scheme: :https,
      host: "example.com", port: 443, path: "/", client: :net_http)
    main_calls = []
    TrafficInspector.before_request { |req| main_calls << req }

    workers = [200, 201].map do |status|
      Ractor.new(request, status) do |req, code|
        initially_active = TrafficInspector.active?
        outcomes = []
        before = TrafficInspector.before_request { |attempt| raise "blocked" if attempt.path == "/blocked" }
        after = TrafficInspector.after_request { |attempt, outcome| outcomes << outcome }
        before.disable!
        local_activation = [Fiber.new { before.enabled? }.resume, Thread.new { before.enabled? }.value]
        before.enable!
        result = TrafficInspector.instrument(req, status: ->(response) { response }) { code }

        begin
          TrafficInspector.instrument(req.with(path: "/blocked")) { raise "unexpected dispatch" }
        rescue RuntimeError => error
          raise unless error.message == "blocked"
        end

        before.unsubscribe
        after.unsubscribe
        [initially_active, local_activation, result, outcomes, TrafficInspector.active?]
      end
    end

    workers.each_with_index do |worker, index|
      initially_active, local_activation, result, outcomes, finally_active = worker.respond_to?(:value) ? worker.value : worker.take

      expect(initially_active).to be false
      expect(local_activation).to eq [true, true]
      expect(result).to eq(200 + index)
      expect(outcomes.size).to eq 2
      expect(outcomes.first.status).to eq result
      expect(outcomes.first).to be_dispatched
      expect(outcomes.last).to be_blocked
      expect(outcomes.last.exception_class).to eq RuntimeError
      expect(outcomes).to all(satisfy { |outcome| Ractor.shareable?(outcome) })
      expect(finally_active).to be false
    end

    expect(main_calls).to be_empty
    expect(TrafficInspector).to be_active
    TrafficInspector.instrument(request) { :response }
    expect(main_calls).to eq [request]
  end

  it "completes a deferred request on another thread in a worker Ractor" do
    worker = Ractor.new do
      request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.com",
        port: 443, path: "/", client: :custom)
      events = []
      subscription = TrafficInspector.after_request { |req, outcome| events << [req, outcome] }
      completion = TrafficInspector.instrument(request, deferred: true) { |complete| complete }
      subscription.unsubscribe
      Thread.new { completion.call(status: 204) }.value
      completion.call(status: 500)
      events
    end

    events = worker.respond_to?(:value) ? worker.value : worker.take
    expect(events.size).to eq 1
    expect(events.first.first.client).to eq :custom
    expect(events.first.last.status).to eq 204
    expect(events.first.last).to be_dispatched
  end

  it "inspects real Net::HTTP requests in a worker Ractor" do
    TrafficInspector.activate

    worker = Ractor.new(FakeWeb.port) do |port|
      requests = []
      outcomes = []
      TrafficInspector.before_request do |request|
        requests << request
        raise "blocked" if request.path == "/blocked"
      end
      TrafficInspector.after_request { |request, outcome| outcomes << outcome }

      http = Net::HTTP.new("127.0.0.1", port, nil)
      # Timeout's global state is inaccessible from worker Ractors on Ruby 3.4.
      http.open_timeout = nil
      response = http.get("/")

      begin
        http.get("/blocked")
      rescue RuntimeError => error
        raise unless error.message == "blocked"
      end

      [response.body, requests, outcomes]
    end

    body, requests, outcomes = worker.respond_to?(:value) ? worker.value : worker.take
    expect(body).to eq "OK"
    expect(requests.map(&:path)).to eq ["/", "/blocked"]
    expect(requests.map(&:client)).to eq [:net_http, :net_http]
    expect(outcomes.first.status).to eq 200
    expect(outcomes.last).to be_blocked
    expect(outcomes.last.exception_class).to eq RuntimeError
    expect(TrafficInspector).not_to be_active
  end
end
