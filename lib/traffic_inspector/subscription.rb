# frozen_string_literal: true

module TrafficInspector
  # Subscriptions are shared within a Ractor. Overrides apply to the current fiber.
  class Subscription
    def initialize(subscriptions, callback)
      raise ArgumentError, "Request callback must be callable" unless callback.respond_to?(:call)

      @subscriptions = subscriptions
      @callback = callback
      @subscribed = true
    end

    def call(...)
      @callback.call(...)
    end

    def enabled?
      return false unless @subscribed

      !Thread.current[:traffic_inspector_disabled_subscriptions]&.[](self)
    end

    def enable!
      return false unless @subscribed

      reset_activation!
      true
    end

    def disable!
      return false unless @subscribed
      disabled = Thread.current[:traffic_inspector_disabled_subscriptions] ||= ObjectSpace::WeakMap.new
      disabled[self] = true
      false
    end

    def reset_activation!
      Thread.current[:traffic_inspector_disabled_subscriptions]&.delete(self)
    end

    def unsubscribe
      @subscribed = false
      removed = @subscriptions.remove(self)
      reset_activation!
      removed
    end
  end
end
