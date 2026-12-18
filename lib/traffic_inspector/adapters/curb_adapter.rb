# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # Curl adapter
    module CurlAdapter
      def http(verb)
        traffic_inspector_request(verb)

        bm = Benchmark.realtime do
          @res = super(verb)
        end

        traffic_inspector_response(bm)

        @res
      end

      def http_post(*)
        traffic_inspector_request(:POST, *)

        bm = Benchmark.realtime do
          @res = super(*)
        end

        traffic_inspector_response(bm)

        @res
      end

      private

      def data_item
        @data_item ||= TrafficInspector::DataItem.new if TrafficInspector.enabled?
      end

      def traffic_inspector_request(verb, *args)
        return unless data_item

        uri = URI(url)
        query = uri.path
        query += "?#{uri.query}" if uri.query

        data_item.request = TrafficInspector::DataItem::Request.new(host: uri.host,
          method: verb,
          query: query,
          headers: headers.collect.to_h,
          body: args.join("&"),
          port: uri.port)

        TrafficInspector.store(data_item)
      end

      def traffic_inspector_response(timing)
        return unless data_item

        _, *http_headers = header_str.split(/[\r\n]+/).map(&:strip)
        http_headers = http_headers.flat_map { |s| s.scan(/^(\S+): (.+)/) }.to_h

        data_item.response = TrafficInspector::DataItem::Response.new(status: status.to_i,
          headers: http_headers,
          body: body_str,
          timing: timing)

        TrafficInspector.notify_response(data_item)
      end
    end
  end
end

::Curl::Easy.prepend TrafficInspector::Adapters::CurlAdapter if defined?(::Curl::Easy)
