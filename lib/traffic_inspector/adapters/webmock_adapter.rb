# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module WebMockAdapter
      # Distinguish simulated requests handled by Isolator's legacy WebMock adapter.
      class StubbedDataItem < DataItem
      end

      def response_for_request(request, ...)
        return super unless TrafficInspector.enabled?

        response = nil
        timing = Benchmark.realtime { response = super }
        return response unless response
        return response if Adapters.active_request?(request.method, request.uri)

        uri = request.uri
        data_item = StubbedDataItem.new(request: DataItem::Request.new(
          host: uri.host,
          port: uri.port,
          method: request.method.to_s.upcase,
          query: uri.request_uri,
          headers: request.headers,
          body: request.body
        ))
        TrafficInspector.store(data_item)
        return response if response.exception || response.should_timeout

        data_item.response = DataItem::Response.new(
          status: response.status.first.to_i,
          headers: response.headers,
          body: response.body,
          timing: timing
        )
        TrafficInspector.notify_response(data_item)

        response
      end
    end
  end
end

::WebMock::StubRegistry.prepend TrafficInspector::Adapters::WebMockAdapter
