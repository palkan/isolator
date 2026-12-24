# frozen_string_literal: true

module TrafficInspector
  module Adapters
    class << self
      def active_adapters
        ids = []
        ids << :net_http if defined?(NetHttpAdapter)
        ids << :httpclient if defined?(HTTPClientAdapter)
        ids << :http if defined?(HTTPAdapter)
        ids << :ethon if defined?(EthonAdapter)
        ids << :excon if defined?(ExconAdapter)
        ids << :httpx if defined?(HTTPXAdapter)
        ids << :async_http if defined?(AsyncHTTPAdapter)
        ids << :net_http2 if defined?(NetHttp2Adapter)
        ids << :webmock if defined?(WebMockAdapter)
        ids << :vcr if defined?(VCRAdapter)
        ids.freeze
      end

      def activate
        previous = active_adapters
        require_relative "adapters/net_http_adapter" unless defined?(NetHttpAdapter)
        require_relative "adapters/httpclient_adapter" if defined?(::HTTPClient) && !defined?(HTTPClientAdapter)
        require_relative "adapters/http_adapter" if defined?(::HTTP::Client) && !defined?(HTTPAdapter)
        require_relative "adapters/ethon_adapter" if defined?(::Ethon::Easy) && !defined?(EthonAdapter)
        require_relative "adapters/excon_adapter" if defined?(::Excon::Connection) && !defined?(ExconAdapter)
        require_relative "adapters/httpx_adapter" if defined?(::HTTPX::Session) && !defined?(HTTPXAdapter)
        require_relative "adapters/async_http_adapter" if defined?(::Async::HTTP::Client) && !defined?(AsyncHTTPAdapter)
        require_relative "adapters/net_http2_adapter" if defined?(::NetHttp2::Client) && !defined?(NetHttp2Adapter)
        require_relative "adapters/webmock_adapter" if defined?(::WebMock::StubRegistry) && !defined?(WebMockAdapter)
        require_relative "adapters/vcr_adapter" if defined?(::VCR) && !defined?(VCRAdapter)
        VCRAdapter.install if defined?(VCRAdapter)
        active_adapters - previous
      end

      def instrument(request, **)
        TrafficInspector.instrument(request, **) do |*args|
          # Simulated requests have no underlying transport to correlate.
          dispatch(%i[webmock vcr].include?(request.client) ? nil : request) { yield(*args) }
        end
      end

      # Recognize stubs and replays reached through an instrumented transport.
      def dispatch(request)
        previous = Thread.current[:traffic_inspector_dispatch]
        Thread.current[:traffic_inspector_dispatch] = request
        yield
      ensure
        Thread.current[:traffic_inspector_dispatch] = previous
      end

      def active_request?(method, uri)
        request = Thread.current[:traffic_inspector_dispatch]
        request &&
          request.method.to_s.upcase == method.to_s.upcase &&
          request.scheme == uri.scheme &&
          request.host == uri.host &&
          request.port == uri.port &&
          same_path?(request.request_uri, uri.request_uri)
      end

      private

      def same_path?(left, right)
        return true if left == right

        left_path, left_query = left.to_s.split("?", 2)
        right_path, right_query = right.to_s.split("?", 2)
        left_path = "/" if left_path.nil? || left_path.empty?
        right_path = "/" if right_path.nil? || right_path.empty?
        left_path == right_path &&
          URI.decode_www_form(left_query.to_s).sort == URI.decode_www_form(right_query.to_s).sort
      rescue ArgumentError
        false
      end
    end
  end
end
