# frozen_string_literal: true

require "traffic_inspector"

adapter = Isolator.isolate :http, target: TrafficInspector.singleton_class,
  method_name: :store,
  exception_class: Isolator::HTTPError,
  details_message: ->(_obj, args) {
    req = args.first.request
    "#{req.method} #{req.host}:#{req.port}#{req.query}"
  }

# Preserve the separate WebMock adapter and its ignore rules for simulated requests.
adapter.ignore_if do |data_item, *|
  Isolator.has_adapter?(:webmock) &&
    defined?(TrafficInspector::Adapters::WebMockAdapter) &&
    data_item.is_a?(TrafficInspector::Adapters::WebMockAdapter::StubbedDataItem)
end

Isolator.before_isolate do
  next if Isolator.adapters.http.disabled?
  TrafficInspector.enable!
end

Isolator.after_isolate do
  next if Isolator.adapters.http.disabled?
  TrafficInspector.clear!
  TrafficInspector.disable!
end
