# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector::Subscription do
  let(:callback) { ->(request) {} }

  it "allows consumers to enable and disable their own subscriptions" do
    first = TrafficInspector.before_request(&callback)
    first.default_enabled = false
    second = TrafficInspector.before_request(&callback)

    expect(first).not_to be_enabled
    expect(second).to be_enabled
    expect(TrafficInspector).to be_active

    first.enable!
    second.disable!

    expect(first).to be_enabled
    expect(second).not_to be_enabled
    expect(TrafficInspector).to be_active

    first.disable!
    expect(TrafficInspector).not_to be_active
  end

  it "uses Ractor-wide defaults with fiber-local activation overrides" do
    disabled = TrafficInspector.before_request(&callback)
    disabled.default_enabled = false
    enabled = TrafficInspector.before_request(&callback)
    disabled.enable!
    enabled.disable!

    expect([disabled.enabled?, enabled.enabled?]).to eq [true, false]
    expect(Fiber.new { [disabled.enabled?, enabled.enabled?] }.resume).to eq [false, true]
    expect(Thread.new { [disabled.enabled?, enabled.enabled?] }.value).to eq [false, true]

    disabled.reset_activation!
    enabled.reset_activation!
    expect([disabled.enabled?, enabled.enabled?]).to eq [false, true]
  end

  it "allows a consumer to change the default for other execution contexts" do
    subscription = TrafficInspector.before_request(&callback)
    subscription.default_enabled = false
    subscription.disable!
    subscription.default_enabled = true

    expect(subscription).not_to be_enabled
    expect(Fiber.new { subscription.enabled? }.resume).to be true
    expect(Thread.new { subscription.enabled? }.value).to be true

    subscription.reset_activation!
    expect(subscription).to be_enabled
  end

  it "removes a subscription even if another fiber enabled it" do
    subscription = TrafficInspector.before_request(&callback)
    subscription.default_enabled = false
    fiber = Fiber.new do
      subscription.enable!
      Fiber.yield subscription.enabled?
      subscription.enabled?
    end

    expect(fiber.resume).to be true
    expect(subscription.unsubscribe).to be true
    expect(subscription.unsubscribe).to be false
    expect(subscription.enable!).to be false
    expect(fiber.resume).to be false
    expect(subscription).not_to be_enabled
    expect(TrafficInspector).not_to be_active
  end

  it "resets subscriptions with TrafficInspector" do
    subscription = TrafficInspector.before_request(&callback)
    TrafficInspector.reset!

    expect(subscription).not_to be_enabled
    expect(TrafficInspector).not_to be_active
  end

  it "registers a callable or a block for a specific callback type" do
    first = TrafficInspector.subscribe(:before, callback)
    second = TrafficInspector.after_request { |request, outcome| }

    expect(first).to be_enabled
    expect(second).to be_enabled
  end

  it "rejects missing callbacks, non-callable callbacks, and unknown callback types" do
    expect { TrafficInspector.subscribe(:before) }.to raise_error(ArgumentError, /callable/)
    expect { TrafficInspector.subscribe(:before, true) }.to raise_error(ArgumentError, /callable/)
    expect { TrafficInspector.subscribe(:unknown, callback) }.to raise_error(ArgumentError, /Unknown callback type/)
  end
end
