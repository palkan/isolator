# frozen_string_literal: true

require "spec_helper"

describe "TrafficInspector adapter" do
  let(:request) do
    TrafficInspector::Request.new(method: :get, scheme: :http, host: "example.com",
      port: 80, path: "/test.php?lang=ruby", client: :net_http)
  end

  def within_transaction(connection_id = 42)
    registration = Isolator.incr_transactions!(connection_id)
    yield
  ensure
    Isolator.decr_transactions!(connection_id, registration)
  end

  def instrument
    TrafficInspector.instrument(request) { :response }
  end

  it "does not rediscover HTTP clients when transactions begin" do
    expect(TrafficInspector).not_to receive(:activate)
    within_transaction { expect { instrument }.to raise_error(Isolator::HTTPError) }
    Isolator.disable { within_transaction { expect(instrument).to eq :response } }
  end

  it "filters the full stack before applying the backtrace limit" do
    Isolator.config.backtrace_limit = 1
    Isolator.config.backtrace_filter = ->(frames) do
      expect(frames.first.path).to end_with("traffic_inspector/subscription.rb")
      frames.select { |frame| frame.path == __FILE__ }
    end
    within_transaction do
      expect { instrument }.to raise_error(Isolator::HTTPError, %r{GET example.com:80/test.php\?lang=ruby}) do |error|
        expect(error.backtrace_locations.size).to eq 1
        expect(error.backtrace_locations.first.base_label).to eq "instrument"
        expect(error.backtrace.first).to include("traffic_inspector_spec.rb")
      end
    end

    expect(instrument).to eq :response
  end

  it "leaves an independent subscription active after the transaction" do
    outcomes = []
    TrafficInspector.after_request { |req, outcome| outcomes << [req, outcome] }

    within_transaction do
      expect { instrument }.to raise_error(Isolator::HTTPError)
    end

    expect(instrument).to eq :response
    expect(outcomes.map(&:first)).to eq [request, request]
    expect(outcomes.first.last).to be_blocked
    expect(outcomes.last.last).to be_dispatched
  end

  it "keeps checking until the last transaction closes" do
    within_transaction(42) do
      within_transaction(43) do
        expect { instrument }.to raise_error(Isolator::HTTPError)
      end

      expect { instrument }.to raise_error(Isolator::HTTPError)
    end

    expect(instrument).to eq :response
  end

  it "respects scoped Isolator activation" do
    Isolator.disable do
      within_transaction do
        expect(instrument).to eq :response

        Isolator.enable do
          expect { instrument }.to raise_error(Isolator::HTTPError)
        end
      end
    end

    expect(instrument).to eq :response
  end

  it "respects adapter activation changes inside the transaction" do
    within_transaction do
      Isolator.adapters.http.disable!
      expect(instrument).to eq :response

      Isolator.adapters.http.enable!
      expect { instrument }.to raise_error(Isolator::HTTPError)
    end
  ensure
    Isolator.adapters.http.enable!
  end

  it "exposes the normalized request to ignore predicates" do
    adapter = Isolator.adapters.http
    predicate = adapter.ignore_if { |operation| operation.request.path == "/test.php" }.last

    within_transaction do
      expect(instrument).to eq :response
      expect {
        TrafficInspector.instrument(request.with(path: "/other")) { :response }
      }.to raise_error(Isolator::HTTPError)
    end
  ensure
    adapter.remove_ignore(predicate)
  end

  it "reports a request without a host and port" do
    unix_request = request.with(scheme: :unix, host: nil, port: nil, path: "/info", query: nil, client: :excon)

    within_transaction do
      expect {
        TrafficInspector.instrument(unix_request) { :response }
      }.to raise_error(Isolator::HTTPError, %r{\[excon\] GET /info\z})
    end
  end

  it "uses the transaction manager's execution context" do
    within_transaction do
      expect(Thread.new { instrument }.value).to eq :response
      Fiber.new do
        if Isolator.within_transaction?
          expect { instrument }.to raise_error(Isolator::HTTPError)
        else
          expect(instrument).to eq :response
        end
      end.resume
    end
  end
end
