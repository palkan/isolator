# frozen_string_literal: true

require "traffic_inspector/core"

# Rediscover clients after Rails boots, but register the subscription only once.
TrafficInspector.activate
return if Isolator.has_adapter?(:http)

adapter = Isolator.isolate :http,
  exception_class: Isolator::HTTPError,
  details_message: ->(request) { "#{request.method} #{request.host}:#{request.port}#{request.request_uri}" }

subscription = TrafficInspector.before_request do |request|
  adapter.notify(caller, request, request) if adapter.notify?(request)
end

adapter.define_singleton_method(:restore) { subscription.unsubscribe }
