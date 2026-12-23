# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module ExconAdapter
      def request(params = {}, &)
        return super unless TrafficInspector.active?

        datum = data.merge(params)
        attempt = Request.new(
          method: datum[:method], scheme: datum[:scheme], host: datum[:host],
          port: datum[:port], path: datum[:path].to_s + ::Excon::Utils.query_string(datum),
          client: :excon
        )

        Adapters.instrument(attempt, status: ->(response) { response.status }) { super }
      end
    end
  end
end

::Excon::Connection.prepend TrafficInspector::Adapters::ExconAdapter if defined?(::Excon::Connection)
