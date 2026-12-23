# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module HTTPClientAdapter
      private

      def do_get_block(req, proxy, conn, &)
        return super unless TrafficInspector.active?

        uri = req.header.request_uri
        attempt = Request.new(
          method: req.header.request_method, scheme: uri.scheme, host: uri.host,
          port: uri.port, path: req.header.create_query_uri, client: :httpclient
        )

        Adapters.instrument(attempt, status: ->(response) { response.status_code }) { super }
      end
    end
  end
end

::HTTPClient.prepend TrafficInspector::Adapters::HTTPClientAdapter if defined?(::HTTPClient)
