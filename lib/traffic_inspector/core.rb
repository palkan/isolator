# frozen_string_literal: true

require_relative "version"
require_relative "request"
require_relative "outcome"
require_relative "subscription"
require_relative "subscriptions"
require_relative "instrumentation"
require_relative "adapters"

# TrafficInspector inspects HTTP requests.
module TrafficInspector
  @subscriptions = Subscriptions.new unless defined?(::Ractor)

  class << self
    def subscribe(...)
      subscriptions.subscribe(...)
    end

    def before_request(...)
      subscribe(:before, ...)
    end

    def around_request(...)
      subscribe(:around, ...)
    end

    def after_request(...)
      subscribe(:after, ...)
    end

    def active?
      subscriptions.active?
    end

    # Deferred dispatch receives a completion callback, which the adapter calls
    # when the client reports the final outcome.
    def instrument(request, status: nil, retry_count: nil, deferred: false, &)
      callbacks = subscriptions.snapshot
      return deferred ? yield(->(**) {}) : yield if callbacks.empty?

      Instrumentation.new(request, callbacks, status: status, retry_count: retry_count, deferred: deferred).call(&)
    end

    def activate
      Adapters.activate
    end

    def active_adapters
      Adapters.active_adapters
    end

    def reset!
      subscriptions.clear
      Subscriptions::Shared.clear if Subscriptions::Shared.writable?
    end

    private

    def subscriptions
      if defined?(::Ractor)
        ::Ractor.store_if_absent(:traffic_inspector_subscriptions) { Subscriptions.new }
      else
        @subscriptions
      end
    end
  end
end
