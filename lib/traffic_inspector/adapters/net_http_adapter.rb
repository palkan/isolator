# frozen_string_literal: true

require "net/http"

module TrafficInspector
  module Adapters
    # Net::HTTP adapter
    module NetHttpAdapter
      def request(req, body = nil, &)
        data_item = request_traffic_inspector_before(req)

        bm = Benchmark.realtime do
          @response = Adapters.dispatch(data_item) { super(req, body, &) }
        end

        request_traffic_inspector_after(data_item, bm)

        @response
      end

      private

      def request_traffic_inspector_before(req)
        return unless started? && TrafficInspector.enabled?

        data_item = TrafficInspector::DataItem.new
        data_item.request = TrafficInspector::DataItem::Request.new(host: @address,
          method: req.method,
          query: req.path,
          port: @port,
          headers: req.each_header.collect.to_h,
          body: req.body.to_s)

        TrafficInspector.store(data_item)

        data_item
      end

      def request_traffic_inspector_after(data_item, benchmark)
        return unless started? && TrafficInspector.enabled?

        data_item.response = TrafficInspector::DataItem::Response.new(status: @response.code.to_i,
          headers: @response.each_header.collect.to_h,
          body: @response.body.to_s,
          timing: benchmark)

        TrafficInspector.notify_response(data_item)
      end
    end
  end
end

::Net::HTTP.prepend TrafficInspector::Adapters::NetHttpAdapter if defined?(::Net::HTTP)
