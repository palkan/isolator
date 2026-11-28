# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

$LOAD_PATH.unshift File.expand_path("../../../../lib", __dir__)

require_relative "../../../support/rails_app"
require "rspec/rails"

RSpec.configure do |config|
  config.use_transactional_fixtures = true
end

class RemovableRecord < ActiveRecord::Base
  self.abstract_class = true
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

  context "with multiple databases and concurrent transactions disallowed", :concurrent_multi do
    before(:context) { Isolator.config.disallow_per_thread_concurrent_transactions = true }
    after(:context) { Isolator.config.disallow_per_thread_concurrent_transactions = false }

    it "doesn't treat the tests' transactions as concurrent" do
      User.first
      Post.first

      expect(Isolator).not_to be_within_transaction
      expect { ActiveJobWorker.perform_later }.not_to raise_error
    end
  end

  # The groups run in the order they're defined
  context "when a test's fixture setup fails", :setup_failure do
    context "with a failing setup" do
      def load_fixtures(*)
        raise "Fixture setup failed"
      end

      it "fails in the fixture setup" do
        expect(true).to eq true
      end
    end

    context "afterwards" do
      it "keeps the transactional tests' threshold" do
        expect(Isolator.default_threshold).to eq(2)
        expect do
          User.transaction do
            User.first
            ActiveJobWorker.perform_later
          end
        end.to raise_error(Isolator::BackgroundJobError)
      end
    end
  end

  # The groups run in the order they're defined
  context "when a test removes a connection with an open transaction", :removed_connection do
    before(:context) { Isolator.config.disallow_per_thread_concurrent_transactions = true }
    after(:context) { Isolator.config.disallow_per_thread_concurrent_transactions = false }

    # Transactional tests open a transaction on a pool established mid-test,
    # and removing that connection drops the transaction without a finish event
    context "with a second database" do
      it "connects and removes it" do
        RemovableRecord.establish_connection(adapter: "sqlite3", database: ":memory:")
        expect(Isolator.current_transactions(RemovableRecord.connection.object_id)).to eq(1)

        RemovableRecord.remove_connection
      end
    end

    context "without transactional tests" do
      self.use_transactional_tests = false

      it "is outside a transaction" do
        expect(Isolator.all_transactions).to be_empty
        expect(Isolator).not_to be_within_transaction
        expect { ActiveJobWorker.perform_later }.not_to raise_error
        expect { User.transaction { User.first } }.not_to raise_error
      end
    end

    context "with transactional tests" do
      it "opens the test's transaction on one database" do
        User.first

        expect { ActiveJobWorker.perform_later }.not_to raise_error
      end
    end
  end
end
