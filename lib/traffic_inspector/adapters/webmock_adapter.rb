# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module WebMockAdapter
      private

      def evaluate_response_for_request(response, request)
        return super unless TrafficInspector.active?
        if Adapters.active_request?(request.method, request.uri)
          return Adapters.dispatch(nil) { super }
        end

        uri = request.uri
        attempt = Request.new(
          method: request.method, scheme: uri.scheme, host: uri.host,
          port: uri.port, path: uri.request_uri, client: :webmock
        )

        Adapters.instrument(attempt, deferred: true) do |complete|
          result = super
          if result.exception || result.should_timeout
            complete.call(exception_class: result.exception&.class || Timeout::Error)
          else
            complete.call(status: result.status.first)
          end
          result
        end
      end
    end
  end
end

::WebMock::StubRegistry.prepend TrafficInspector::Adapters::WebMockAdapter
