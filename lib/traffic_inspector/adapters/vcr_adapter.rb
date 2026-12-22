# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module VCRAdapter
      def self.install
        ::VCR::RequestHandler.prepend(self) if defined?(::VCR::RequestHandler)
      end

      private

      def set_typed_request_for_after_hook(request_type)
        result = super
        return result unless request_type == :stubbed_by_vcr && TrafficInspector.enabled?
        return result if library_name == :webmock && defined?(WebMockAdapter)

        request = vcr_request
        uri = URI.parse(request.uri)
        return result if Adapters.active_request?(request.method, uri)

        data_item = DataItem.new(request: DataItem::Request.new(
          host: uri.host,
          port: uri.port,
          method: request.method.to_s.upcase,
          query: uri.request_uri,
          headers: request.headers,
          body: request.body
        ))
        TrafficInspector.store(data_item)
        response = stubbed_response
        data_item.response = DataItem::Response.new(
          status: response.status.code.to_i,
          headers: response.headers,
          body: response.body,
          timing: 0.0
        )
        TrafficInspector.notify_response(data_item)
        result
      end
    end
  end
end

TrafficInspector::Adapters::VCRAdapter.install
::VCR.configuration.after_library_hooks_loaded do
  TrafficInspector::Adapters.activate
  TrafficInspector::Adapters::VCRAdapter.install
end
