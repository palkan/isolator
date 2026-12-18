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
      was = ActiveSupport::IsolatedExecutionState.isolation_level
      ex.run
    ensure
      described_class.clear_transactions!
      ActiveSupport::IsolatedExecutionState.isolation_level = was
    end

    it "shares transactions only with fibers on the same thread at the :thread isolation level" do
      ActiveSupport::IsolatedExecutionState.isolation_level = :thread
      described_class.incr_transactions!

      # JRuby can run the fiber on a different Ruby thread.
      thread, within_transaction = Fiber.new { [Thread.current, described_class.within_transaction?] }.resume
      expect(within_transaction).to eq(thread.equal?(Thread.current))
    end

    it "doesn't share transactions between fibers with the :fiber isolation level" do
      ActiveSupport::IsolatedExecutionState.isolation_level = :fiber
      described_class.incr_transactions!

      expect(Fiber.new { described_class.within_transaction? }.resume).to eq(false)
    end
  end

  describe ".all_transactions" do
    it "drops a connection once its transactions are closed" do
      described_class.incr_transactions!
      described_class.decr_transactions!

      expect(described_class.all_transactions).to be_empty
    end
  end
end
