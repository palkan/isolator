# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # Excon adapter
    module ExconAdapter
      def request(params = {}, &)
        data_item = request_traffic_inspector_before(params)

        bm = Benchmark.realtime do
          @response = Adapters.dispatch(data_item) { super(params, &) }
        end

        request_traffic_inspector_after(params, bm, data_item)
        @response
      end

      private

      def request_traffic_inspector_before(params)
        return unless TrafficInspector.enabled?

        datum = data.merge(params)
        data_item = TrafficInspector::DataItem.new
        data_item.request = TrafficInspector::DataItem::Request.new(host: datum[:host],
          method: datum[:method],
          query: datum[:path] + ::Excon::Utils.query_string(datum),
          headers: datum[:headers] || {},
          body: datum[:body].to_s,
          port: datum[:port])

        TrafficInspector.store(data_item)

        data_item
      end

      def request_traffic_inspector_after(_params, benchmark, data_item)
        return unless TrafficInspector.enabled?

        data_item.response = TrafficInspector::DataItem::Response.new(status: @response.status,
          headers: @response.headers,
          body: @response.body,
          timing: benchmark)

        TrafficInspector.notify_response(data_item)
      end
    end
  end
end

::Excon::Connection.prepend TrafficInspector::Adapters::ExconAdapter if defined?(::Excon::Connection)
