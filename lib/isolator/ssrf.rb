# frozen_string_literal: true

require "isolator/core"

module Isolator
  class UnfilteredRequestError < UnsafeOperationError
    MESSAGE = "Outbound HTTP request without SSRF filtering"
  end

  module SSRF
    class << self
      # Keep the scope narrow. All requests in the block are treated as filtered.
      def filtered
        previous = Thread.current[:isolator_ssrf_filtered]
        Thread.current[:isolator_ssrf_filtered] = true
        yield
      ensure
        Thread.current[:isolator_ssrf_filtered] = previous
      end

      def filtered? = Thread.current[:isolator_ssrf_filtered] == true
    end
  end
end

require "isolator/ssrf/ssrf_filter" if defined?(::SsrfFilter)
require "isolator/ssrf/adapter"

if defined?(::Rails::Railtie)
  ActiveSupport.on_load(:after_initialize, yield: true) do
    TrafficInspector.activate unless Isolator.has_adapter?(:http)
    require "isolator/ssrf/ssrf_filter" if defined?(::SsrfFilter)
  end
end
