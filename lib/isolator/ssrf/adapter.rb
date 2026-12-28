# frozen_string_literal: true

require "traffic_inspector/core"
require "isolator/adapters/http/ignore_rule"

class Isolator::Adapters::SSRF < Isolator::Adapter
  IgnoreRule = Isolator::Adapters::HTTPIgnoreRule

  class << self
    def install
      TrafficInspector.activate
      TrafficInspector.before_request(self, shared: true)
    end

    def check(...)
      return unless enabled? && Isolator.enabled?
      return if Isolator::SSRF.filtered?

      new(...).check
    end

    alias_method :call, :check
  end

  attr_reader :request

  def initialize(request)
    @request = request
  end

  def check
    notify unless ignored?
  end

  def exception_class = Isolator::UnfilteredRequestError

  def details = "#{request.method} #{request.host}"
end

Isolator.register_adapter(:ssrf, Isolator::Adapters::SSRF)
