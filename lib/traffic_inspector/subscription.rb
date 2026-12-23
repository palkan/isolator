# frozen_string_literal: true

module TrafficInspector
  # A consumer owns its own subscription. Its default applies across the Ractor,
  # while explicit activation overrides apply only to the current fiber.
  class Subscription
    attr_accessor :default_enabled

    def initialize(subscriptions, callback)
      raise ArgumentError, "Request callback must be callable" unless callback.respond_to?(:call)

      @subscriptions = subscriptions
      @callback = callback
      @default_enabled = true
      @subscribed = true
    end

    def call(...)
      @callback.call(...)
    end

    def enabled?
      return false unless @subscribed

      override = Thread.current[:traffic_inspector_subscription_overrides]&.[](self)
      override.nil? ? !!default_enabled : override
    end

    def enable!
      return false unless @subscribed
      overrides[self] = true
    end

    def disable!
      return false unless @subscribed
      overrides[self] = false
    end

    def reset_activation!
      Thread.current[:traffic_inspector_subscription_overrides]&.delete(self)
    end

    def unsubscribe
      @subscribed = false
      removed = @subscriptions.remove(self)
      reset_activation!
      removed
    end

    private

    def overrides
      Thread.current[:traffic_inspector_subscription_overrides] ||= ObjectSpace::WeakMap.new
    end
  end
end
