# frozen_string_literal: true

# Load after your HTTP clients in development or test.
require "uri"
require "traffic_inspector"

module IsolateSSRF
  class Config
    attr_reader :allowed_origins

    def initialize
      @allowed_origins = []
    end

    def allow_origin(url)
      uri = URI(url)
      allowed_origins << [uri.scheme, uri.host.downcase, uri.port]
    end
  end

  class UnfilteredRequestError < StandardError; end

  class << self
    def config = @config ||= Config.new

    def filtered
      previous = Thread.current[:isolate_ssrf_filtered]
      Thread.current[:isolate_ssrf_filtered] = true
      yield
    ensure
      Thread.current[:isolate_ssrf_filtered] = previous
    end

    def allowed?(request)
      Thread.current[:isolate_ssrf_filtered] ||
        config.allowed_origins.include?([request.scheme, request.host.downcase, request.port])
    end
  end

  TrafficInspector.before_request do |request|
    next if IsolateSSRF.allowed?(request)

    raise UnfilteredRequestError, "Unfiltered request: #{request.method} #{request.host}"
  end
end

# Allow fixed API origins for all callers.
IsolateSSRF.config.allow_origin("https://api.stripe.com")

# Optional integration. Require "ssrf_filter" before loading this example.
if defined?(SsrfFilter)
  module SsrfFilterMarker
    SsrfFilter::VERB_MAP.each_key do |verb|
      define_method(verb) do |*args, **options, &block|
        IsolateSSRF.filtered { super(*args, **options, &block) }
      end
    end
  end

  SsrfFilter.singleton_class.prepend(SsrfFilterMarker)
end
