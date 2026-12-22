# frozen_string_literal: true

module TrafficInspector
  module Adapters
    class << self
      def activate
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
      end

      # Recognize stubs and replays reached through an instrumented transport.
      def dispatch(data_item)
        return yield unless data_item

        previous = Thread.current[:traffic_inspector_dispatch]
        Thread.current[:traffic_inspector_dispatch] = data_item
        yield
      ensure
        Thread.current[:traffic_inspector_dispatch] = previous if data_item
      end

      def active_request?(method, uri)
        request = Thread.current[:traffic_inspector_dispatch]&.request
        request &&
          request.method.to_s.upcase == method.to_s.upcase &&
          request.host == uri.host &&
          request.port == uri.port &&
          same_path?(request.query, uri.request_uri)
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
