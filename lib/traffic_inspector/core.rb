# frozen_string_literal: true

require "benchmark"

require_relative "version"
require_relative "config"
require_relative "data_item"
require_relative "data"
require_relative "request"
require_relative "outcome"
require_relative "subscription"
require_relative "subscriptions"
require_relative "state"
require_relative "instrumentation"
require_relative "legacy"
require_relative "adapters"

# TrafficInspector inspects HTTP requests.
module TrafficInspector
  @state = State.new unless defined?(::Ractor)

  class << self
    def config
      current_config = state.config
      yield current_config if block_given?
      current_config
    end

    def subscribe(...)
      state.subscriptions.subscribe(...)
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
      state.subscriptions.active?
    end

    # Deferred dispatch receives a completion callback, which the adapter calls
    # when the client reports the final outcome.
    def instrument(request, status: nil, deferred: false, &)
      callbacks = state.subscriptions.snapshot
      callbacks = Legacy.callbacks(request, callbacks) if enabled?
      return deferred ? yield(->(**) {}) : yield if callbacks.empty?

      Instrumentation.new(request, callbacks, status: status, deferred: deferred).call(&)
    end

    def activate
      Adapters.activate
    end

    def enable!
      activate
      Thread.current[:traffic_inspector] = true
    end

    def disable!
      Thread.current[:traffic_inspector] = false
    end

    def enabled?
      Thread.current[:traffic_inspector] = config.enabled if Thread.current[:traffic_inspector].nil?
      !!Thread.current[:traffic_inspector]
    end

    def configure
      yield(config) if block_given?
    end

    def clear!
      data.clear
    end

    def reset!
      state.reset!
      Thread.current[:traffic_inspector] = config.enabled
    end

    def data
      state.data
    end

    def store(data_item)
      return unless config.store
      return unless data_item.allowed_to_inspect?

      config.middleware.invoke_request(data_item) do
        data.store(data_item)
      end
    end

    def notify_response(data_item)
      return unless config.store
      return unless data_item.allowed_to_inspect?

      config.middleware.invoke_response(data_item) do
      end
    end

    private

    def state
      if defined?(::Ractor)
        ::Ractor.store_if_absent(:traffic_inspector_state) { State.new }
      else
        @state
      end
    end
  end
end
