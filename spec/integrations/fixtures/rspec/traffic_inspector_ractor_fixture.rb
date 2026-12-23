# frozen_string_literal: true

require "traffic_inspector/core"

describe "TrafficInspector Ractor support" do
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
        [before, after].each do |subscription|
          subscription.default_enabled = false
          subscription.enable!
        end
        local_activation = [Fiber.new { before.enabled? }.resume, Thread.new { before.enabled? }.value]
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
      expect(local_activation).to eq [false, false]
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
end
