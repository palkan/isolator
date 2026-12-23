# frozen_string_literal: true

if defined?(::Async::HTTP::Client)
  module TrafficInspector
    module Adapters
      module AsyncHTTPAdapter
        def call(request)
          return super unless TrafficInspector.active?

          uri = URI.parse("#{request.scheme || scheme}://#{request.authority || authority}")
          attempt = Request.new(
            method: request.method, scheme: uri.scheme, host: uri.host,
            port: uri.port, path: request.path, client: :async_http
          )

          Adapters.instrument(attempt, status: ->(response) { response.status }) { super }
        end
      end
    end
  end

  ::Async::HTTP::Client.prepend TrafficInspector::Adapters::AsyncHTTPAdapter
end
