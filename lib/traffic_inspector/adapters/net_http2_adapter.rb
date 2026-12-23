# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module NetHttp2Adapter
      def call(method, path, options = {})
        return super unless TrafficInspector.active?

        request = prepare_request(method, path, options)

        Adapters.instrument(traffic_inspector_request(request), status: ->(response) { response&.status }) do
          ensure_open
          new_stream.call_with(request)
        end
      end

      def call_async(request)
        return super unless TrafficInspector.active?

        Adapters.instrument(traffic_inspector_request(request), deferred: true) do |complete|
          status = nil
          request.on(:headers) { |headers| status = headers[":status"] if headers.key?(":status") }
          request.on(:close) do
            callback = complete
            complete = nil
            callback&.call(status: status)
          end

          super
        end
      end

      private

      def traffic_inspector_request(request)
        uri = request.uri
        Request.new(
          method: request.method, scheme: uri.scheme, host: uri.host,
          port: uri.port, path: request.full_path, client: :net_http2
        )
      end
    end
  end
end

::NetHttp2::Client.prepend TrafficInspector::Adapters::NetHttp2Adapter if defined?(::NetHttp2::Client)
