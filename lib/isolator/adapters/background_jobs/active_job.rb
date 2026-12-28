# frozen_string_literal: true

class Isolator::Adapters::ActiveJob < Isolator::Adapter
  module Extension
    def enqueue(...)
      Isolator::Adapters::ActiveJob.check(self, ...) unless self.class.enqueue_after_transaction_commit == true
      super
    end
  end

  module BulkExtension
    def perform_all_later(*jobs)
      return super unless Isolator.isolating?

      immediate = jobs.flatten
      # Rails 8.0 always enqueues bulk jobs immediately.
      if defined?(::ActiveJob::EnqueueAfterTransactionCommit::ActiveJobMethods) &&
          is_a?(::ActiveJob::EnqueueAfterTransactionCommit::ActiveJobMethods)
        immediate.reject! { |job| job.class.enqueue_after_transaction_commit }
      end
      Isolator::Adapters::ActiveJob.check(immediate) unless immediate.empty?
      super
    end
  end

  def self.install
    ::ActiveJob::Base.prepend(Extension)
    ::ActiveJob.singleton_class.prepend(BulkExtension)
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
    Array(job).map do |item|
      name = item.class.name
      item.arguments.any? ? "#{name} (#{item.arguments.join(", ")})" : name
    end.join("\n")
  end
end

Isolator.register_adapter(:active_job, Isolator::Adapters::ActiveJob)
