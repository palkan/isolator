# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector::Subscription, :standalone_traffic_inspector do
  let(:callback) { ->(request) {} }

  it "allows consumers to enable and disable their own subscriptions" do
    first = TrafficInspector.before_request(&callback)
    first.disable!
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

  it "keeps activation changes local to the current fiber" do
    subscription = TrafficInspector.before_request(&callback)
    subscription.disable!

    expect(subscription).not_to be_enabled
    expect(Fiber.new { subscription.enabled? }.resume).to be true
    expect(Thread.new { subscription.enabled? }.value).to be true

    subscription.reset_activation!
    expect(subscription).to be_enabled
  end

  it "removes a subscription even if another fiber enabled it" do
    subscription = TrafficInspector.before_request(&callback)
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

  it "clears subscriptions from a registry" do
    subscriptions = TrafficInspector::Subscriptions.new
    subscription = subscriptions.subscribe(:before, callback)
    subscriptions.clear

    expect(subscription).not_to be_enabled
    expect(subscriptions).not_to be_active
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
