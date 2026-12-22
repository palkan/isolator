# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module NetHttp2Adapter
      def call(method, path, options = {})
        return super unless TrafficInspector.enabled?

        request = prepare_request(method, path, options)
        data_item = inspect_request(request)
        response = nil
        timing = Benchmark.realtime do
          ensure_open
          response = new_stream.call_with(request)
        end

        if response
          data_item.response = DataItem::Response.new(status: response.status.to_i,
            headers: response.headers,
            body: response.body,
            timing: timing)
          TrafficInspector.notify_response(data_item)
        end

        response
      end

      def call_async(request)
        return super unless TrafficInspector.enabled?

        data_item = inspect_request(request)
        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response = DataItem::Response.new(headers: {}, body: +"")
        completed = false

        request.on(:headers) do |headers|
          unless completed
            response.headers.merge!(headers)
            response.status = headers[":status"].to_i if headers.key?(":status")
          end
        end
        request.on(:body_chunk) do |chunk|
          response.body << chunk unless completed
        end
        request.on(:close) do
          unless completed
            completed = true
            response.timing = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
            data_item.response = response
            TrafficInspector.notify_response(data_item)
          end
        end

        super
      end

      private

      def inspect_request(request)
        data_item = DataItem.new(request: DataItem::Request.new(
          host: request.uri.host,
          port: request.uri.port,
          method: request.method.to_s.upcase,
          query: request.full_path,
          headers: request.headers,
          body: request.body
        ))
        TrafficInspector.store(data_item)
        data_item
      end
    end
  end
end

::NetHttp2::Client.prepend TrafficInspector::Adapters::NetHttp2Adapter if defined?(::NetHttp2::Client)
