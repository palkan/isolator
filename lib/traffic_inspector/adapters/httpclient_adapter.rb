# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # HttpClient adapter
    module HTTPClientAdapter
      def do_get_block(req, proxy, conn, &)
        data_item = do_get_block_traffic_inspector_before(req)

        retryable_response = nil

        bm = Benchmark.realtime do
          Adapters.dispatch(data_item) { super(req, proxy, conn, &) }
        rescue HTTPClient::RetryableResponse => e
          retryable_response = e
        end

        do_get_block_traffic_inspector_after(data_item, conn, bm)

        raise retryable_response unless retryable_response.nil?
      end

      private

      def do_get_block_traffic_inspector_before(req)
        return unless TrafficInspector.enabled?

        data_item = TrafficInspector::DataItem.new
        data_item.request = TrafficInspector::DataItem::Request.new(host: req.header.request_uri.host,
          query: req.header.create_query_uri,
          method: req.header.request_method,
          headers: req.headers,
          body: req.body,
          port: req.header.request_uri.port)

        TrafficInspector.store(data_item)

        data_item
      end

      def do_get_block_traffic_inspector_after(data_item, conn, benchmark)
        return unless TrafficInspector.enabled?

        res = conn.pop
        data_item.response = TrafficInspector::DataItem::Response.new(status: res.status_code.to_i,
          headers: res.headers,
          body: res.body,
          timing: benchmark)

        conn.push(res)

        TrafficInspector.notify_response(data_item)
      end
    end
  end
end

::HTTPClient.prepend TrafficInspector::Adapters::HTTPClientAdapter if defined?(::HTTPClient)
