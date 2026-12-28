# frozen_string_literal: true

require "traffic_inspector/core"

class Isolator::Adapters::HTTP < Isolator::Adapter
  class IgnoreRule < Isolator::Adapter::IgnoreRule
    def initialize(method: nil, host: nil, path: nil, client: nil, **location)
      super(**location)
      @method = method&.upcase
      @host = host
      @path = path
      @client = client&.to_sym
    end

    def match?(operation)
      request = operation.request
      return false if @client && @client != request.client
      return false if @method && @method != request.method
      return false if @host && !@host.casecmp?(request.host)
      return false if @path && @path != request.path

      super
    end
  end

  class << self
    def install
      TrafficInspector.activate
      TrafficInspector.before_request(self, shared: true)
    end

    alias_method :call, :check
  end

  attr_reader :request

  def initialize(request)
    @request = request
  end

  def exception_class = Isolator::HTTPError

  def details
    "[#{request.client}] #{request.method} #{request.host}:#{request.port}#{request.request_uri}"
  end
end

Isolator.register_adapter(:http, Isolator::Adapters::HTTP)
