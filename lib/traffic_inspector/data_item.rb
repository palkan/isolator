# frozen_string_literal: true

require_relative "request_policy"

module TrafficInspector
  class DataItem
    attr_accessor :request, :response

    def initialize(request: nil, response: nil)
      @request = request
      @response = response
    end

    def to_h
      {
        request: request&.to_h,
        response: response&.to_h
      }
    end

    def allowed_to_inspect?
      return true unless request

      RequestPolicy.call(request)
    end

    class Request
      attr_accessor :host, :port, :query, :method, :headers, :body

      def initialize(host: nil, port: nil, query: nil, method: nil, headers: nil, body: nil)
        @host = host
        @port = port
        @query = query
        @method = method
        @headers = headers
        @body = body
      end

      def to_h
        {
          host: host,
          query: query,
          port: port,
          headers: headers,
          body: body&.to_s,
          method: method
        }
      end
    end

    class Response
      attr_accessor :status, :headers, :body, :timing

      def initialize(status: nil, headers: nil, body: nil, timing: nil)
        @status = status
        @headers = headers
        @body = body
        @timing = timing
      end

      def to_h
        {
          status: status,
          headers: headers,
          body: body&.to_s,
          timing: timing
        }
      end
    end
  end
end
