# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module VCRAdapter
      def self.install
        return unless defined?(::VCR::RequestHandler)

        ::VCR::RequestHandler.subclasses.each { |handler| handler.prepend(self) }
      end

      private

      def on_stubbed_by_vcr_request
        return super unless TrafficInspector.active?
        return super if library_name == :webmock && defined?(WebMockAdapter)

        request = vcr_request
        uri = URI.parse(request.uri)
        if Adapters.active_request?(request.method, uri)
          return Adapters.dispatch(nil) { super }
        end

        attempt = Request.new(
          method: request.method, scheme: uri.scheme, host: uri.host,
          port: uri.port, path: uri.request_uri, client: :vcr
        )

        Adapters.instrument(attempt, status: ->(_) { stubbed_response.status.code }) { super }
      end
    end
  end
end

::VCR.configuration.after_library_hooks_loaded do
  TrafficInspector::Adapters.activate
end
