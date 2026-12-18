# frozen_string_literal: true

module TrafficInspector
  module Adapters
    # Ethon adapter
    module EthonAdapter
      def http_request(url, action_name, options = {})
        make_traffic_inspector_request(url, action_name, options)

        super(url, action_name, options)
      end

      def perform
        bm = Benchmark.realtime do
          @return_code = Ethon::Curl.easy_perform(handle)
        end

        if TrafficInspector.enabled?
          uri = URI("http://#{@url}")
          query = uri.path
          query += "?#{uri.query}" if uri.query
          @data_item.request.query = query

          status = @response_headers.scan(%r{HTTP/... (\d{3})}).flatten[0].to_i
          hash_headers = @response_headers
            .split(/\r?\n/)[1..]
            .each_with_object({}) do |item, res|
            k, v = item.split(": ")
            res[k] = v
          end

          @data_item.response = TrafficInspector::DataItem::Response.new(status: status,
            headers: hash_headers,
            body: @response_body,
            timing: bm)
          TrafficInspector.notify_response(@data_item)

        end

        Ethon.logger.debug { "ETHON: performed #{log_inspect}" } if Ethon.logger.debug?
        complete

        @return_code
      end

      private

      def make_traffic_inspector_request(url, action_name, options)
        return unless TrafficInspector.enabled?

        @data_item = TrafficInspector::DataItem.new
        uri = URI("http://#{url}")

        @data_item.request = TrafficInspector::DataItem::Request.new(host: uri.host,
          method: action_name.upcase,
          port: options[:port] || uri.port,
          headers: options[:headers].to_h,
          body: options[:body].to_s)

        TrafficInspector.store(@data_item)
      end
    end
  end
end

::Ethon::Easy.prepend TrafficInspector::Adapters::EthonAdapter if defined?(::Ethon::Easy)
