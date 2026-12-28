# frozen_string_literal: true

class Isolator::Adapters::ActiveJob < Isolator::Adapter
  class IgnoreRule < Isolator::Adapter::IgnoreRule
    def initialize(job: nil, **location)
      super(**location)
      @job = job
    end

    def match?(operation)
      return false if @job && !Array(operation.job).all? { |job| @job == job.class.name }

      super
    end
  end

  module Extension
    def enqueue(...)
      if Isolator.sandbox? || self.class.enqueue_after_transaction_commit != true
        Isolator::Adapters::ActiveJob.check(self, ...)
      end
      super
    end
  end

  module BulkExtension
    def perform_all_later(*jobs)
      return super unless Isolator.isolating?

      immediate = jobs.flatten
      # Rails 8.0 always enqueues bulk jobs immediately.
      if !Isolator.sandbox? && defined?(::ActiveJob::EnqueueAfterTransactionCommit::ActiveJobMethods) &&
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

  attr_reader :job, :options

  def initialize(job, options = {})
    @job = job
    @options = options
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
