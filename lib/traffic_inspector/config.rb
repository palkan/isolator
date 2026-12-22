# frozen_string_literal: true

require_relative "middleware/chain"

module TrafficInspector
  class Config
    attr_accessor :store, :enabled, :url_whitelist, :url_blacklist

    def initialize(overrides = nil)
      values = (overrides || {}).transform_keys(&:to_sym)
      @store = values.fetch(:store, true)
      @enabled = values.fetch(:enabled, false)
      @url_whitelist = values[:url_whitelist]
      @url_blacklist = values[:url_blacklist]
    end

    def middleware
      @middleware ||= Middleware::Chain.new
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
