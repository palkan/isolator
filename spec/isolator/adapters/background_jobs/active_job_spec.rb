# frozen_string_literal: true

require "spec_helper"

describe "ActiveJob adapter" do
  before do
    allow(Isolator).to receive(:within_transaction?) { true }
  end

  it "exposes the job and enqueue options to ignore predicates" do
    adapter = Isolator.adapters.active_job
    predicate = adapter.ignore_if { |op| op.job.is_a?(ActiveJobWorker) && op.options[:queue] == :low }.last

    expect { ActiveJobWorker.new.enqueue(queue: :low) }.not_to raise_error
    expect { ActiveJobWorker.new.enqueue(queue: :high) }.to raise_error(Isolator::BackgroundJobError)
  ensure
    adapter.remove_ignore(predicate)
  end

  describe "#perform_now" do
    specify do
      expect { ActiveJobWorker.perform_now }.to_not raise_error
    end
  end

  describe "#perform_later" do
    specify do
      expect { ActiveJobWorker.perform_later("test") }.to raise_error(Isolator::BackgroundJobError, /ActiveJobWorker.+test/)
    end

    context "with enqueue_after_transaction_commit" do
      after { ActiveJobWorker.enqueue_after_transaction_commit = false }

      context "configured to true" do
        before { ActiveJobWorker.enqueue_after_transaction_commit = true }

        specify do
          expect { ActiveJobWorker.perform_later("test") }.not_to raise_error
        end
      end

      context "configured to false" do
        before { ActiveJobWorker.enqueue_after_transaction_commit = false }

        specify do
          expect { ActiveJobWorker.perform_later("test") }.to raise_error(Isolator::BackgroundJobError, /ActiveJobWorker.+test/)
        end
      end
    end
  end
end

describe "ActiveJob.perform_all_later" do
  let(:queue) { ActiveJob::QueueAdapters::TestAdapter.new }
  let(:immediate) { BulkJob.new("now") }
  let(:deferred) { DeferredJob.new("later") }
  let(:reports) { [] }

  before do
    stub_const("BulkJob", Class.new(ActiveJobWorker))
    BulkJob.queue_adapter = queue
    stub_const("DeferredJob", Class.new(BulkJob))
    DeferredJob.enqueue_after_transaction_commit = true
    Isolator.config.report = reports.method(:push)
  end

  it "enqueues outside a transaction" do
    ActiveJob.perform_all_later(immediate, deferred)
    expect(queue.enqueued_jobs.size).to eq(2)
  end

  it "blocks deferred jobs in the sandbox, individually and in bulk" do
    allow(Isolator).to receive(:sandbox?).and_return(true)
    Isolator.config.raise_exceptions = false

    expect { deferred.enqueue }.to raise_error(Isolator::BackgroundJobError, /sandbox/)
    expect { ActiveJob.perform_all_later(deferred) }.to raise_error(Isolator::BackgroundJobError, /sandbox/)
    expect(queue.enqueued_jobs).to be_empty
  end

  it "blocks the entire batch before dispatch" do
    expect do
      User.transaction do
        User.first
        ActiveJob.perform_all_later([immediate, BulkJob.new("second")])
      end
    end.to raise_error(Isolator::BackgroundJobError, /BulkJob \(now\).*BulkJob \(second\)/m)
    expect(queue.enqueued_jobs).to be_empty
  end

  if defined?(ActiveJob::EnqueueAfterTransactionCommit::ActiveJobMethods)
    it "allows deferred jobs on commit" do
      User.transaction do
        User.first
        ActiveJob.perform_all_later(deferred)
        expect(queue.enqueued_jobs).to be_empty
      end
      expect(queue.enqueued_jobs.pluck(:job)).to eq([DeferredJob])
    end

    it "reports only the immediate jobs in a mixed batch and drops deferred jobs on rollback" do
      Isolator.config.raise_exceptions = false
      User.transaction do
        User.first
        ActiveJob.perform_all_later(deferred, immediate)
        raise ActiveRecord::Rollback
      end
      expect(queue.enqueued_jobs.pluck(:job)).to eq([BulkJob])
      expect(reports.map(&:message)).to contain_exactly(include("BulkJob (now)"))
      expect(reports.first.message).not_to include("DeferredJob")
    end
  else
    it "checks jobs even with deferral enabled when Rails dispatches them immediately" do
      expect do
        User.transaction do
          User.first
          ActiveJob.perform_all_later(deferred)
        end
      end.to raise_error(Isolator::BackgroundJobError, /DeferredJob/)
    end
  end
end
