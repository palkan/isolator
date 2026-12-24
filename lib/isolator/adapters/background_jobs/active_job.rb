# frozen_string_literal: true

class Isolator::Adapters::ActiveJob < Isolator::Adapter
  module Extension
    def enqueue(...)
      Isolator::Adapters::ActiveJob.check(self, ...) unless self.class.enqueue_after_transaction_commit == true
      super
    end
  end

  def self.install
    ::ActiveJob::Base.prepend(Extension)
  end

  # Ignore predicates receive the original enqueue arguments.
  def self.ignored?(_job, ...) = super(...)
  private_class_method :ignored?

  attr_reader :job

  def initialize(job, *)
    @job = job
  end

  def exception_class = Isolator::BackgroundJobError

  def details
    name = job.class.name
    job.arguments.any? ? "#{name} (#{job.arguments.join(", ")})" : name
  end
end

Isolator.register_adapter(:active_job, Isolator::Adapters::ActiveJob)
