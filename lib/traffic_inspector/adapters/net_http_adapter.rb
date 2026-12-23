# frozen_string_literal: true

require "net/http"

module TrafficInspector
  module Adapters
    module NetHttpAdapter
      def request(req, body = nil, &)
        return super unless started? && TrafficInspector.active?

        attempt = Request.new(
          method: req.method, scheme: use_ssl? ? :https : :http,
          host: address, port: port, path: req.path, client: :net_http
        )

        previous = @traffic_inspector_retries
        @traffic_inspector_retries = 0
        begin
          Adapters.instrument(attempt, status: ->(response) { response.code },
            retry_count: -> { @traffic_inspector_retries }) { super }
        ensure
          @traffic_inspector_retries = previous
        end
      end

      private

      # Each transport_request starts a new retry loop, including after authentication.
      # Only subsequent calls to begin_transport in the same loop are retries.
      def transport_request(...)
        @traffic_inspector_retries -= 1 if @traffic_inspector_retries
        super
      end

      def begin_transport(...)
        @traffic_inspector_retries += 1 if @traffic_inspector_retries
        super
      end
    end
  end
end

::Net::HTTP.prepend TrafficInspector::Adapters::NetHttpAdapter if defined?(::Net::HTTP)
