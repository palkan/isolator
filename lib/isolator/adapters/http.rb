# frozen_string_literal: true

require "traffic_inspector/core"

class Isolator::Adapters::HTTP < Isolator::Adapter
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
    "#{request.method} #{request.host}:#{request.port}#{request.request_uri}"
  end
end

Isolator.register_adapter(:http, Isolator::Adapters::HTTP)
