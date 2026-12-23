# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector::Instrumentation do
  let(:request) do
    TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.com",
      port: 443, path: "/events", client: :net_http)
  end
  let(:outcomes) { [] }

  def record_outcomes
    TrafficInspector.after_request { |attempt, outcome| outcomes << [attempt, outcome] }
  end

  it "runs callbacks in registration order with around callbacks nested" do
    events = []
    response = Object.new

    %i[first second].each do |name|
      TrafficInspector.before_request { |req| events << [name, :before, req] }
      TrafficInspector.around_request do |req, &dispatch|
        events << [name, :enter, req]
        expect(dispatch.call).to equal(response)
        events << [name, :exit]
        :ignored
      end
      TrafficInspector.after_request { |req, outcome| events << [name, :after, req, outcome] }
    end

    result = TrafficInspector.instrument(request, status: ->(value) { 202 }) do
      events << :dispatch
      response
    end

    expect(result).to equal(response)
    expect(events[0..6]).to eq [
      [:first, :before, request],
      [:second, :before, request],
      [:first, :enter, request],
      [:second, :enter, request],
      :dispatch,
      [:second, :exit],
      [:first, :exit]
    ]
    outcome = events[7].last
    expect(events[7..]).to eq [[:first, :after, request, outcome], [:second, :after, request, outcome]]
    expect(outcome.status).to eq 202
    expect(outcome).to be_dispatched
    expect(outcome).not_to be_failed
    expect(outcome.exception_class).to be_nil
    expect(outcome.duration).to be >= 0
    expect(outcome).to be_frozen
    expect(Ractor.shareable?(outcome)).to be true if defined?(Ractor)
  end

  it "runs no instrumentation when every subscription is inactive" do
    TrafficInspector.before_request { raise "unexpected callback" }.disable!
    expect(TrafficInspector.instrument(request, status: ->(_) { raise "unexpected status extraction" }) { :response }).to eq :response
  end

  it "keeps legacy storage and its filters independent of subscriptions" do
    record_outcomes
    TrafficInspector.enable!

    TrafficInspector.instrument(request, status: ->(_) { 200 }) { :response }
    expect(TrafficInspector.data.size).to eq 1
    item = TrafficInspector.data.first
    expect(item.request.to_h).to include(method: "GET", host: "example.com", port: 443, query: "/events")
    expect(item.response.status).to eq 200

    TrafficInspector.config.url_blacklist = /example\.com/
    TrafficInspector.instrument(request, status: ->(_) { 200 }) { :response }
    expect(TrafficInspector.data.size).to eq 1

    TrafficInspector.disable!
    TrafficInspector.instrument(request, status: ->(_) { 200 }) { :response }
    expect(TrafficInspector.data.size).to eq 1
    expect(outcomes.size).to eq 3
  end

  it "reports a before hook violation to every after hook and skips dispatch" do
    violation = RuntimeError.new("blocked")
    record_outcomes
    TrafficInspector.before_request { raise violation }
    TrafficInspector.before_request { raise "unexpected callback" }
    record_outcomes
    dispatched = false

    expect {
      TrafficInspector.instrument(request) { dispatched = true }
    }.to raise_error(RuntimeError) { |error| expect(error).to equal(violation) }

    expect(dispatched).to be false
    expect(outcomes.size).to eq 2
    expect(outcomes.first.first).to equal(request)
    outcome = outcomes.first.last
    expect(outcomes.last.last).to equal(outcome)
    expect(outcome).to be_blocked
    expect(outcome.exception_class).to eq RuntimeError
    expect(outcome.status).to be_nil
  end

  it "reports a violation raised by an around hook before dispatch" do
    record_outcomes
    TrafficInspector.around_request { raise "blocked" }

    expect { TrafficInspector.instrument(request) { raise "unexpected dispatch" } }.to raise_error("blocked")
    expect(outcomes.first.last).to be_blocked
    expect(outcomes.first.last.exception_class).to eq RuntimeError
  end

  it "preserves a transport exception when hooks rescue or raise other exceptions" do
    transport_error = IOError.new("transport failed")
    record_outcomes
    TrafficInspector.around_request do |req, &dispatch|
      dispatch.call
    rescue IOError
      :ignored
    end
    TrafficInspector.after_request { raise "observer failed" }
    record_outcomes

    expect {
      TrafficInspector.instrument(request) { raise transport_error }
    }.to raise_error(IOError) { |error| expect(error).to equal(transport_error) }

    expect(outcomes.size).to eq 2
    expect(outcomes.first.last).to be_dispatched
    expect(outcomes.first.last.exception_class).to eq IOError
  end

  it "runs remaining after hooks before propagating an observer error" do
    TrafficInspector.after_request { raise "observer failed" }
    record_outcomes

    expect { TrafficInspector.instrument(request) { :response } }.to raise_error("observer failed")
    expect(outcomes.first.last).to be_dispatched
    expect(outcomes.first.last).not_to be_failed
  end

  it "prevents an around hook from dispatching twice" do
    calls = 0
    record_outcomes
    TrafficInspector.around_request do |req, &dispatch|
      dispatch.call
      dispatch.call
    rescue TrafficInspector::DispatchError
    end

    expect { TrafficInspector.instrument(request) { calls += 1 } }.to raise_error(TrafficInspector::DispatchError, /once/)
    expect(calls).to eq 1
    expect(outcomes.first.last).to be_dispatched
    expect(outcomes.first.last.exception_class).to eq TrafficInspector::DispatchError
  end

  it "rejects an around hook that returns without dispatching" do
    record_outcomes
    TrafficInspector.around_request { :response }

    expect {
      TrafficInspector.instrument(request) { raise "unexpected dispatch" }
    }.to raise_error(TrafficInspector::DispatchError, /must call/)
    expect(outcomes.first.last).to be_blocked
  end

  it "rejects a saved continuation after the attempt completes" do
    calls = 0
    continuation = nil
    record_outcomes
    TrafficInspector.around_request do |req, &dispatch|
      continuation = dispatch
      dispatch.call
    end

    TrafficInspector.instrument(request) { calls += 1 }

    expect { continuation.call }.to raise_error(TrafficInspector::DispatchError, /no longer active/)
    expect(calls).to eq 1
    expect(outcomes.size).to eq 1
  end

  it "takes a subscription snapshot when dispatch starts" do
    events = []
    removed = []
    initial = TrafficInspector.before_request do
      events << :initial
      removed.each(&:unsubscribe)
      TrafficInspector.after_request { events << :new }
    end
    removed << TrafficInspector.subscribe(:before) { events << :removed_before }
    removed << TrafficInspector.subscribe(:after) { events << :removed_after }

    TrafficInspector.instrument(request) { events << :dispatch }
    expect(events).to eq [:initial, :removed_before, :dispatch, :removed_after]

    initial.unsubscribe
    TrafficInspector.instrument(request) { events << :dispatch }
    expect(events.last(2)).to eq [:dispatch, :new]
  end

  it "reports deferred outcomes after dispatch returns, using the original callback snapshot" do
    record_outcomes
    completion = nil
    events = []
    around = TrafficInspector.around_request do |req, &dispatch|
      events << :enter
      dispatch.call
      events << :exit
    end

    result = TrafficInspector.instrument(request, deferred: true) do |complete|
      events << :dispatch
      completion = complete
      :queued
    end

    expect(events).to eq [:enter, :dispatch, :exit]
    expect(result).to eq :queued
    expect(outcomes).to be_empty

    around.unsubscribe
    TrafficInspector.reset!
    Thread.new { completion.call(status: 201) }.value
    completion.call(status: 202)

    expect(outcomes.size).to eq 1
    expect(outcomes.first.first).to equal(request)
    expect(outcomes.first.last.status).to eq 201
    expect(outcomes.first.last).to be_dispatched
  end

  it "waits for around callbacks to finish when deferred dispatch completes immediately" do
    events = []
    TrafficInspector.around_request do |req, &dispatch|
      events << :enter
      dispatch.call
      events << :exit
    end
    TrafficInspector.after_request { |req, outcome| events << outcome.status }

    expect(TrafficInspector.instrument(request, deferred: true) { |complete|
      complete.call(status: 200)
      :response
    }).to eq :response
    expect(events).to eq [:enter, :exit, 200]
  end

  it "reports a deferred dispatch failure once even if its completion callback is called later" do
    record_outcomes
    failure = IOError.new("failed")
    completion = nil

    expect {
      TrafficInspector.instrument(request, deferred: true) do |complete|
        completion = complete
        raise failure
      end
    }.to raise_error(IOError) { |error| expect(error).to equal(failure) }

    completion.call(status: 200)
    expect(outcomes.size).to eq 1
    expect(outcomes.first.last).to be_dispatched
    expect(outcomes.first.last.exception_class).to eq IOError
  end
end
