# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module HTTPAdapter
      if ::HTTP::Client.private_method_defined?(:perform_once)
        def perform_once(req, options)
          inspect_traffic(req) { super }
        end

        private :perform_once
      else
        def perform(req, options)
          inspect_traffic(req) { super }
        end
      end

      private

      def inspect_traffic(req)
        return yield unless TrafficInspector.active?

        uri = req.uri
        attempt = Request.new(
          method: req.verb, scheme: uri.scheme, host: uri.host,
          port: uri.port, path: uri.request_uri, client: :http
        )

        Adapters.instrument(attempt, status: ->(response) { response.code }) { yield }
      end
    end
  end
end

::HTTP::Client.prepend TrafficInspector::Adapters::HTTPAdapter if defined?(::HTTP::Client)
