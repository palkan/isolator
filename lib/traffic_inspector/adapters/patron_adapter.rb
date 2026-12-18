# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # HTTP adapter
    module PatronAdapter
      def request(action_name, url, headers, options = {})
        data_item = request_traffic_inspector_before(action_name, url, headers, options)

        bm = Benchmark.realtime do
          @res = super(action_name, url, headers, options)
        end

        request_traffic_inspector_after(data_item, bm)

        @res
      end

      private

      def request_traffic_inspector_before(action_name, url, headers, options)
        return unless TrafficInspector.enabled?

        data_item = TrafficInspector::DataItem.new
        uri = URI(base_url)
        data_item.request = TrafficInspector::DataItem::Request.new(host: uri.host,
          method: action_name,
          query: url,
          headers: headers.dup,
          body: options[:data].to_s,
          port: uri.port)

        TrafficInspector.store(data_item)

        data_item
      end

      def request_traffic_inspector_after(data_item, benchmark)
        return unless TrafficInspector.enabled?

        data_item.response = TrafficInspector::DataItem::Response.new(status: @res.status,
          headers: @res.headers,
          body: @res.body.to_s,
          timing: benchmark)

        TrafficInspector.notify_response(data_item)
      end
    end
  end
end

::Patron::Session.prepend TrafficInspector::Adapters::PatronAdapter if defined?(::Patron::Session)
