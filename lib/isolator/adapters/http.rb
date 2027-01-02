# frozen_string_literal: true

require "traffic_inspector/core"
require "isolator/adapters/http/ignore_rule"

class Isolator::Adapters::HTTP < Isolator::Adapter
  IgnoreRule = Isolator::Adapters::HTTPIgnoreRule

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
    address = [request.host, request.port].compact.join(":")
    "[#{request.client}] #{request.method} #{address}#{request.request_uri}"
  end
end

Isolator.register_adapter(:http, Isolator::Adapters::HTTP)
