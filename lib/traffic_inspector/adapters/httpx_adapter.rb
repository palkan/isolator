# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module HTTPXAdapter
      private

      def send_request(request, *)
        return super unless TrafficInspector.active?

        uri = request.uri
        attempt = Request.new(
          method: request.verb, scheme: uri.scheme, host: uri.host,
          port: uri.port, path: request.path, client: :httpx
        )

        Adapters.instrument(attempt, deferred: true) do |complete|
          request.once(:response) do |response|
            if response.is_a?(::HTTPX::ErrorResponse)
              complete.call(exception_class: response.error.class)
            else
              complete.call(status: response.status)
            end
          end

          super
        end
      end
    end
  end
end

::HTTPX::Session.prepend TrafficInspector::Adapters::HTTPXAdapter if defined?(::HTTPX::Session)
