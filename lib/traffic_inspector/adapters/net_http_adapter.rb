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

        Adapters.instrument(attempt, status: ->(response) { response.code }) { super }
      end
    end
  end
end

::Net::HTTP.prepend TrafficInspector::Adapters::NetHttpAdapter if defined?(::Net::HTTP)
