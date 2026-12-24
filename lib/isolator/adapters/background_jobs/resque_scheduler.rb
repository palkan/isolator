# frozen_string_literal: true

class Isolator::Adapters::ResqueScheduler < Isolator::Adapter
  module Extension
    def enqueue_at(...)
      Isolator::Adapters::ResqueScheduler.check(...)
      super
    end
  end

  def self.install
    ::Resque.singleton_class.prepend(Extension)
  end

  attr_reader :timestamp, :arguments

  def initialize(timestamp, *arguments)
    @timestamp = timestamp
    @arguments = arguments
  end

  def exception_class = Isolator::BackgroundJobError

  def details = "#{arguments.join(", ")} (at #{timestamp})"
end

Isolator.register_adapter(:resque_scheduler, Isolator::Adapters::ResqueScheduler)
