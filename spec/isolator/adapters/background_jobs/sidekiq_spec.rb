# frozen_string_literal: true

require "spec_helper"

describe "Sidekiq adapter" do
  let(:worker) { SidekiqWorker }

  after { worker.clear }

  it "enqueues outside a transaction" do
    expect { worker.perform_async }.to change(worker.jobs, :size).by(1)
  end

  context "within a transaction" do
    before { allow(Isolator).to receive(:within_transaction?).and_return(true) }

    it "detects immediate jobs" do
      expect { worker.perform_async }.to raise_error(Isolator::BackgroundJobError)
    end

    it "detects scheduled jobs" do
      expect { worker.perform_at(3.days.from_now) }.to raise_error(Isolator::BackgroundJobError, /SidekiqWorker/)
    end

    it "detects bulk enqueues" do
      expect { worker.perform_bulk([[], []]) }.to raise_error(Isolator::BackgroundJobError, /SidekiqWorker/)
    end
  end
end
