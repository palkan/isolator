# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module HTTPXAdapter
      private

      def send_request(request, *)
        return super unless TrafficInspector.enabled?

        body = request.body
        data_item = DataItem.new(request: DataItem::Request.new(
          host: request.uri.host,
          port: request.uri.port,
          method: request.verb,
          query: request.path,
          headers: request.headers.to_h,
          body: (body.to_s unless body.respond_to?(:read) || body.unbounded_body?)
        ))
        TrafficInspector.store(data_item)

        started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        request.once(:response) do |response|
          if response.is_a?(::HTTPX::Response)
            data_item.response = DataItem::Response.new(
              status: response.status,
              headers: response.headers.to_h,
              body: response.body.to_s,
              timing: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
            )
            TrafficInspector.notify_response(data_item)
          end
        end

        Adapters.dispatch(data_item) { super }
      end
    end
  end
end

::HTTPX::Session.prepend TrafficInspector::Adapters::HTTPXAdapter if defined?(::HTTPX::Session)
