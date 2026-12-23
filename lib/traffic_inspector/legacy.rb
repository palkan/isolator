# frozen_string_literal: true

module TrafficInspector
  # Preserve the store hook until Isolator subscribes to normalized requests.
  module Legacy
    class StubbedDataItem < DataItem
    end

    def self.callbacks(request, callbacks)
      item_class = (request.client == :webmock) ? StubbedDataItem : DataItem
      item = item_class.new(request: DataItem::Request.new(
        host: request.host, port: request.port, method: request.method, query: request.request_uri
      ))

      before = ->(_) { TrafficInspector.store(item) }
      after = ->(_, outcome) do
        if outcome.status
          item.response = DataItem::Response.new(status: outcome.status, timing: outcome.duration)
          TrafficInspector.notify_response(item)
        end
      end

      Subscriptions::Snapshot.new(
        before: [before, *callbacks.before].freeze,
        around: callbacks.around,
        after: [after, *callbacks.after].freeze
      )
    end
  end
end
