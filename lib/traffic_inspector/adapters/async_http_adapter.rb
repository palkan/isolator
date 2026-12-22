# frozen_string_literal: true

if defined?(::Async::HTTP::Client)
  module TrafficInspector
    module Adapters
      module AsyncHTTPAdapter
        # Capture streaming bodies as the client reads them.
        class CapturedBody < ::Protocol::HTTP::Body::Wrapper
          def initialize(body, data)
            super(body)
            @captured_body = +""
            data.body = @captured_body
          end

          def read
            chunk = super
            @captured_body << chunk if chunk
            chunk
          end

          def rewind
            super.tap { |rewound| @captured_body.clear if rewound }
          end
        end

        def call(request)
          return super unless TrafficInspector.enabled?

          uri = URI.parse("#{request.scheme || scheme}://#{request.authority || authority}")
          data_item = DataItem.new(request: DataItem::Request.new(
            host: uri.host,
            port: uri.port,
            method: request.method,
            query: request.path,
            headers: request.headers.each.to_h,
            body: buffered_body(request.body)
          ))
          TrafficInspector.store(data_item)

          response = nil
          timing = Benchmark.realtime { response = Adapters.dispatch(data_item) { super } }

          data_item.response = DataItem::Response.new(
            status: response.status,
            headers: response.headers.each.to_h,
            body: buffered_body(response.body),
            timing: timing
          )
          capture_stream(response, data_item.response)
          TrafficInspector.notify_response(data_item)
          response
        end

        private

        def buffered_body(body)
          body.chunks.join if body.is_a?(::Protocol::HTTP::Body::Buffered)
        end

        def capture_stream(message, data)
          body = message.body
          return if !body || body.is_a?(::Protocol::HTTP::Body::Buffered) || body.stream?

          message.body = CapturedBody.new(body, data)
        end
      end
    end
  end

  ::Async::HTTP::Client.prepend TrafficInspector::Adapters::AsyncHTTPAdapter
end
