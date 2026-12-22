# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # HTTP.rb adapter
    module HTTPAdapter
      def perform(req, opts)
        inspect_traffic(req) { super }
      end

      private

      def inspect_traffic(req)
        return yield unless TrafficInspector.enabled?

        uri = req.uri
        data_item = TrafficInspector::DataItem.new(
          request: TrafficInspector::DataItem::Request.new(
            host: uri.host,
            method: req.verb,
            query: uri.request_uri,
            headers: req.headers.to_h,
            body: req.body.source,
            port: uri.port
          )
        )
        TrafficInspector.store(data_item)

        response = nil
        timing = Benchmark.realtime { response = Adapters.dispatch(data_item) { yield } }

        data_item.response = TrafficInspector::DataItem::Response.new(
          status: response.code,
          headers: response.headers.to_h,
          body: response.body,
          timing: timing
        )
        TrafficInspector.notify_response(data_item)
        response
      end
    end
  end
end

::HTTP::Client.prepend TrafficInspector::Adapters::HTTPAdapter if defined?(::HTTP::Client)
