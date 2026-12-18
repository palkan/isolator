# frozen_string_literal: true

require "traffic_inspector"

# Disable TrafficInspector logger
TrafficInspector::Config.defaults["logger"] = nil

Isolator.isolate :http, target: TrafficInspector.singleton_class,
  method_name: :store,
  exception_class: Isolator::HTTPError,
  details_message: ->(_obj, args) {
    req = args.first.request
    "#{req.method} #{req.host}:#{req.port}#{req.query}"
  }

Isolator.before_isolate do
  next if Isolator.adapters.http.disabled?
  TrafficInspector.enable!
end

Isolator.after_isolate do
  next if Isolator.adapters.http.disabled?
  TrafficInspector.clear!
  TrafficInspector.disable!
end
