# frozen_string_literal: true

require "anyway_config"
require_relative "middleware/chain"
require_relative "middleware/logger"

module TrafficInspector
  # TrafficInspector configuration
  class Config < Anyway::Config
    config_name :traffic_inspector

    # Only load configuration from static sources; prevent from trying to load
    # from network sources, such as Doppler, to avoid recursion errors
    self.configuration_sources = %i[env yml] if respond_to?(:configuration_sources)

    attr_config logger: Logger.new($stdout),
      severity: Logger::Severity::DEBUG,
      log: {
        request_url: true,
        request_headers: true,
        request_body: true,
        request_method: true,
        response_status: true,
        response_headers: true,
        response_body: true,
        timing: true
      },
      store: true,
      enabled: false,
      url_whitelist: nil,
      url_blacklist: nil

    def middleware
      @middleware ||= Middleware::Chain.new.tap do |chain|
        chain.add(TrafficInspector::Middleware::Logger, logger, severity)
      end

      yield @middleware if block_given?
      @middleware
    end

    def capacity?
      store.is_a?(Hash) && store.key?(:capacity)
    end

    def capacity
      store.fetch(:capacity).to_i
    end

    def rotate?
      return false unless capacity?

      store.fetch(:rotate, true)
    end
  end
end
