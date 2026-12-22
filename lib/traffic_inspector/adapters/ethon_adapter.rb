# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module EthonAdapter
      def http_request(url, action_name, options = {})
        @traffic_inspector_data_item = nil
        make_traffic_inspector_request(url, action_name, options)
        result = super
        if @traffic_inspector_data_item
          @traffic_inspector_data_item.request.query = request_uri(@url).request_uri
        end
        result
      end

      def perform
        if @traffic_inspector_data_item
          @traffic_inspector_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end

        super
      end

      def complete
        if (data_item = @traffic_inspector_data_item)
          @traffic_inspector_data_item = nil

          status = @response_headers.scan(%r{HTTP/... (\d{3})}).flatten[0].to_i
          headers = @response_headers.split(/\r?\n/).drop(1).each_with_object({}) do |item, result|
            key, value = item.split(": ", 2)
            result[key] = value
          end

          data_item.response = DataItem::Response.new(
            status: status,
            headers: headers,
            body: @response_body,
            timing: Process.clock_gettime(Process::CLOCK_MONOTONIC) - @traffic_inspector_started_at
          )
          TrafficInspector.notify_response(data_item)
        end

        super
      end

      private

      def make_traffic_inspector_request(url, action_name, options)
        return unless TrafficInspector.enabled?

        uri = request_uri(url)
        data_item = DataItem.new(request: DataItem::Request.new(
          host: uri.host,
          method: action_name.upcase,
          port: options[:port] || uri.port,
          query: uri.request_uri,
          headers: options[:headers].to_h,
          body: options[:body].to_s
        ))
        TrafficInspector.store(data_item)
        @traffic_inspector_data_item = data_item
        @traffic_inspector_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def request_uri(url)
        url = url.to_s
        URI(url.include?("://") ? url : "http://#{url}")
      end
    end
  end
end

::Ethon::Easy.prepend TrafficInspector::Adapters::EthonAdapter if defined?(::Ethon::Easy)
