# frozen_string_literal: true

module TrafficInspector
  module Adapters
    module EthonAdapter
      def http_request(url, action_name, options = {})
        result = super
        @traffic_inspector_method = options[:customrequest] || action_name
        @traffic_inspector_port = options[:port]
        result
      end

      def perform
        return super unless TrafficInspector.active? && @traffic_inspector_method

        traffic_inspector_dispatch { super }
      end

      def reset
        @traffic_inspector_method = @traffic_inspector_port = @traffic_inspector_completion = nil
        super
      end

      def complete
        completion = @traffic_inspector_completion
        @traffic_inspector_completion = nil
        status = response_code.nonzero? if completion
        result = super
        completion&.call(status: status)
        result
      rescue Exception => error # rubocop:disable Lint/RescueException
        completion&.call(status: status, exception_class: error.class)
        raise
      end

      def traffic_inspector_dispatch
        return yield unless @traffic_inspector_method

        Adapters.instrument(traffic_inspector_request, deferred: true) do |complete|
          @traffic_inspector_completion = complete
          yield
        rescue Exception # rubocop:disable Lint/RescueException
          @traffic_inspector_completion = nil
          raise
        end
      end

      private

      def traffic_inspector_request
        uri = URI(url.include?("://") ? url : "http://#{url}")
        Request.new(
          method: @traffic_inspector_method, scheme: uri.scheme, host: uri.host,
          port: @traffic_inspector_port || uri.port, path: uri.request_uri, client: :ethon
        )
      end

      module Multi
        def add(easy)
          return super unless TrafficInspector.active? && !easy_handles.include?(easy)

          easy.traffic_inspector_dispatch { super }
        end
      end
    end
  end
end

::Ethon::Easy.prepend TrafficInspector::Adapters::EthonAdapter if defined?(::Ethon::Easy)
::Ethon::Multi.prepend TrafficInspector::Adapters::EthonAdapter::Multi if defined?(::Ethon::Multi)
