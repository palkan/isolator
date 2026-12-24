# frozen_string_literal: true

class Isolator::Adapters::Sidekiq < Isolator::Adapter
  module Extension
    private

    def raw_push(payloads)
      Isolator::Adapters::Sidekiq.check(payloads)
      super
    end
  end

  def self.install
    ::Sidekiq::Client.prepend(Extension)
  end

  attr_reader :payloads

  def initialize(payloads)
    @payloads = payloads
  end

  def exception_class = Isolator::BackgroundJobError

  def details
    payloads.map { |job| "#{job["class"]} (#{job["args"]})" }.join("\n")
  end
end

Isolator.register_adapter(:sidekiq, Isolator::Adapters::Sidekiq)
