# frozen_string_literal: true

require "benchmark"

require_relative "traffic_inspector/version"
require_relative "traffic_inspector/config"
require_relative "traffic_inspector/data_item"
require_relative "traffic_inspector/data"

# TrafficInspector inspects HTTP requests.
module TrafficInspector
  class << self
    def config
      @config ||= Config.new
      yield @config if block_given?
      @config
    end

    def enable!
      Adapters.activate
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
      @config = Config.new
      Thread.current[:traffic_inspector] = config.enabled
      clear!
    end

    def data
      @data ||= TrafficInspector::Data.new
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
  end
end

require_relative "traffic_inspector/adapters"

TrafficInspector::Adapters.activate
