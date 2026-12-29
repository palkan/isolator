# frozen_string_literal: true

require "spec_helper"

describe Isolator do
  describe ".within_transaction" do
    specify do
      expect(described_class).not_to be_within_transaction

      described_class.incr_transactions!
      expect(described_class).to be_within_transaction

      described_class.decr_transactions!
      expect(described_class).not_to be_within_transaction
    end
  end

  describe "execution context" do
    around do |ex|
      state = ActiveSupport::IsolatedExecutionState
      level = state.isolation_level
      # Switching isolation levels clears the current state, including Rails' tracked connection pools.
      original = state.context.active_support_execution_state
      state.context.active_support_execution_state = nil
      ex.run
    ensure
      described_class.clear_transactions!
      state.isolation_level = level
      state.context.active_support_execution_state = original
    end

    it "shares transactions only with fibers on the same thread at the :thread isolation level" do
      ActiveSupport::IsolatedExecutionState.isolation_level = :thread
      described_class.incr_transactions!(42)

      # JRuby can run the fiber on a different Ruby thread.
      thread, within_transaction = Fiber.new { [Thread.current, described_class.within_transaction?] }.resume
      expect(within_transaction).to eq(thread.equal?(Thread.current))
    end

    it "doesn't share transactions between fibers with the :fiber isolation level" do
      ActiveSupport::IsolatedExecutionState.isolation_level = :fiber
      described_class.incr_transactions!(42)

      expect(Fiber.new { described_class.within_transaction? }.resume).to eq(false)
    end
  end

  it "stops collecting debug frames after the requested number survive cleaning" do
    seen = []
    allow(Isolator).to receive(:debug_enabled).and_return(true)
    allow(Isolator).to receive(:backtrace_length).and_return(1)
    cleaner = lambda do |location|
      seen << location
      "visible frame" if seen.size == 2
    end
    allow(Isolator).to receive(:backtrace_cleaner).and_return(cleaner)

    expect { Isolator.set_connection_threshold(1, 42) }.to output(/visible frame/).to_stdout
    expect(seen.size).to eq 2
    expect(seen.first.base_label).to eq "set_connection_threshold"
  ensure
    Isolator.manager.thresholds.delete(42)
  end

  describe ".all_transactions" do
    it "drops a connection once its transactions are closed" do
      described_class.incr_transactions!
      described_class.decr_transactions!

      expect(described_class.all_transactions).to be_empty
    end
  end
end
