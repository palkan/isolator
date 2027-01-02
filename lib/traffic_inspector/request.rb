# frozen_string_literal: true

module TrafficInspector
  # A normalized HTTP request attempt. Keep the query separate from the path
  # so consumers can use the path without disclosing query parameters.
  Request = ::Data.define(:method, :scheme, :host, :port, :path, :client, :query) do
    def initialize(method:, scheme:, host:, port:, path:, client:, query: nil)
      path, embedded_query = path.to_s.split("?", 2)
      path = "/" if path.nil? || path.empty?
      query = embedded_query if query.nil?

      super(
        method: method.to_s.upcase.freeze,
        scheme: scheme.to_s.downcase.freeze,
        host: host.to_s.dup.freeze,
        port: port && Integer(port),
        path: path.freeze,
        client: client.to_sym,
        query: query&.to_s&.dup&.freeze
      )
    end

    def request_uri
      query ? "#{path}?#{query}" : path
    end
  end
end
