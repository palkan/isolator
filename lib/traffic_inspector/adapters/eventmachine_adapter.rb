# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # Em-Http-Connection Adapter
    module EventMachineAdapter
      def send_request(head, body)
        send_request_traffic_inspector(head, body)
        super(head, body)
      end

      def parse_response_header(header, version, status)
        parse_response_header_traffic_inspector(header, version, status)
        super(header, version, status)
      end

      def on_body_data(data)
        on_body_data_traffic_inspector(data)
        super(data)
      end

      private

      def send_request_traffic_inspector(_head, _body)
        return unless TrafficInspector.enabled?

        @data_item = TrafficInspector::DataItem.new
        @data_item.response = TrafficInspector::DataItem::Response.new
        @data_item.request = TrafficInspector::DataItem::Request.new(host: @req.host,
          method: @req.method.to_sym,
          query: encode_query(@req.uri, @req.query),
          headers: @req.headers,
          body: @req.body.to_s,
          port: @req.port)
        TrafficInspector.store(@data_item)

        @start_time = Time.now
      end

      def parse_response_header_traffic_inspector(header, _version, status)
        return unless TrafficInspector.enabled?

        @data_item.response.timing = Time.now - @start_time
        @data_item.response.status = status
        @data_item.response.headers = header
      end

      def on_body_data_traffic_inspector(data)
        return unless TrafficInspector.enabled?

        @data_item.response.body = data
        TrafficInspector.notify_response(@data_item)
      end
    end
  end
end

::EventMachine::HttpClient.prepend TrafficInspector::Adapters::EventMachineAdapter if defined?(::EventMachine::HttpClient)
