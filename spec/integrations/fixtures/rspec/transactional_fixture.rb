# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

$LOAD_PATH.unshift File.expand_path("../../../../lib", __dir__)

require_relative "../../../support/rails_app"
require "rspec/rails"

RSpec.configure do |config|
  config.use_transactional_fixtures = true
end

describe "use_transactional_tests=true" do
  context "nested transactions", :nested do
    it "doesn't raise when no transaction within example" do
      expect do
        User.first
        ActiveJobWorker.perform_later
      end.not_to raise_error
    end

    it "raises with transaction" do
      User.transaction do
        User.first
        ActiveJobWorker.perform_later
      end
      expect(true).to eq true
    end
  end

  it "doesn't raise when no transaction", :no_transaction do
    expect do
      User.first
      ActiveJobWorker.perform_later
    end.not_to raise_error
  end

  it "raises with transaction", :offense do
    User.transaction do
      User.first
      ActiveJobWorker.perform_later
    end
    expect(true).to eq true
  end

  context "with multiple connections", :multi do
    before { @conn = ActiveRecord::Base.establish_connection adapter: "sqlite3", database: ":memory:" }

    it "doesn't raise when new connection is initialized" do
      ActiveJobWorker.perform_later
      expect(true).to eq true
    end

    context "with before(:all)" do
      before(:all) do
        Isolator.transactions_threshold += 1
        ::ActiveRecord::Base.connection.begin_transaction(joinable: false)
      end

      after(:all) do
        Isolator.transactions_threshold -= 1
        ::ActiveRecord::Base.connection.rollback_transaction unless ::ActiveRecord::Base.connection.open_transactions.zero?
      end

      it "doesn't raise when new connection is initialized" do
        expect { ActiveJobWorker.perform_later }.not_to raise_error
      end
    end
  end

  context "when a threshold changes before the connection is established", :pending_threshold do
    self.use_transactional_tests = false

    before(:all) do
      # We test pending thhreshold: no connection id is known at the before_all call
      ActiveRecord::Base.connection_pool.disconnect!
      raise "ActiveRecord::Base must not be connected" if ActiveRecord::Base.connected?

      Isolator.transactions_threshold += 1
      ActiveRecord::Base.connection.begin_transaction(joinable: false, _lazy: false)
    end

    after(:all) do
      ActiveRecord::Base.connection.rollback_transaction
      Isolator.transactions_threshold -= 1
    end

    it "applies the threshold to the new connection" do
      expect(Isolator).not_to be_within_transaction
      expect { ActiveJobWorker.perform_later }.not_to raise_error
    end
  end

  context "when a connection reset drops a test's transaction", :reset do
    it "resets a non-dirty connection" do
      Post.connection.reconnect!(restore_transactions: true)
    end

    it "doesn't raise in the next test" do
      Post.first

      expect { ActiveJobWorker.perform_later }.not_to raise_error
    end

    it "resets a dirty connection" do
      Post.first
      Post.connection.reconnect!(restore_transactions: true)
    end

    it "doesn't raise in the next test too" do
      Post.first

      expect { ActiveJobWorker.perform_later }.not_to raise_error
    end
  end

  context "when a connection is disconnected within a test's transaction", :remove do
    it "disconnects the connection within a transaction" do
      Post.transaction do
        Post.first
        Post.connection.disconnect!
      end
    rescue ActiveRecord::StatementInvalid
    end

    it "doesn't raise in the next test" do
      Post.first

      expect { ActiveJobWorker.perform_later }.not_to raise_error
    end
  end
end
