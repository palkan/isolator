# frozen_string_literal: true

module TrafficInspector
  # Activation overrides always apply to the current fiber.
  class Subscription
    def initialize(subscriptions, callback)
      raise ArgumentError, "Request callback must be callable" unless callback.respond_to?(:call)

      @subscriptions = subscriptions
      @callback = callback
    end

    def call(...)
      @callback.call(...)
    end

    def enabled?
      subscribed? && active_in_fiber?
    end

    def active_in_fiber?
      !Thread.current[:traffic_inspector_disabled_subscriptions]&.[](self)
    end

    def enable!
      return false unless subscribed?

      reset_activation!
      true
    end

    def disable!
      return false unless subscribed?
      disabled = Thread.current[:traffic_inspector_disabled_subscriptions] ||= ObjectSpace::WeakMap.new
      disabled[self] = true
      false
    end

    def reset_activation!
      Thread.current[:traffic_inspector_disabled_subscriptions]&.delete(self)
    end

    def unsubscribe
      removed = @subscriptions.remove(self)
      reset_activation!
      removed
    end

    private

    def subscribed?
      @subscriptions.include?(self)
    end
  end
end
