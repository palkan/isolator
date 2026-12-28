# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

$LOAD_PATH.unshift File.expand_path("../../../../lib", __dir__)

require_relative "../../../support/rails_app"
require "rspec/rails"

RSpec.configure do |config|
  config.use_transactional_fixtures = true
end

# Emulates a Puma thread in system tests: a long-lived thread sharing the test's (pinned) connections
class ServerThread
  def initialize
    @queue = Queue.new
    @thread = Thread.new do
      loop do
        block, result = @queue.pop
        break unless block

        result << begin
          [:ok, block.call]
        rescue Exception => e # rubocop:disable Lint/RescueException
          [:error, e]
        end
      end
    end
  end

  def run(&block)
    result = Queue.new
    @queue << [block, result]
    status, value = result.pop
    raise value if status == :error

    value
  end

  def stop
    @queue << nil
    @thread.join
  end
end

class LateRecord < ActiveRecord::Base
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

    it "raises on real transactions to two databases" do
      expect do
        User.transaction do
          User.first

          Post.transaction { Post.first }
        end
      end.to raise_error(Isolator::ConcurrentTransactionError)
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
        expect(Isolator).not_to be_within_transaction
        expect do
          User.transaction do
            User.first
            ActiveJobWorker.perform_later
          end
        end.to raise_error(Isolator::BackgroundJobError)
      end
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

  # The examples run in the order they're defined, and share the server thread (like Puma reuses its threads)
  context "with a server thread sharing the test's connections, like in system tests", :server_thread do
    before(:context) { @server = ServerThread.new }
    after(:context) { @server.stop }

    it "raises within a transaction on the server thread" do
      expect do
        @server.run do
          User.transaction do
            User.first
            ActiveJobWorker.perform_later
          end
        end
      end.to raise_error(Isolator::BackgroundJobError)
    end

    it "doesn't raise outside of a transaction on the server thread" do
      expect do
        @server.run do
          User.first
          ActiveJobWorker.perform_later
        end
      end.not_to raise_error
    end

    # https://github.com/palkan/isolator/issues/78
    it "establishes a connection on the server thread" do
      @server.run do
        LateRecord.establish_connection(adapter: "sqlite3", database: ":memory:")
        LateRecord.lease_connection.execute("SELECT 1")
      end
    end

    it "resets a dirty connection on the server thread" do
      Post.first
      @server.run { Post.connection.reconnect!(restore_transactions: true) }
    end

    context "without transactional tests" do
      self.use_transactional_tests = false

      it "doesn't raise on the server thread" do
        expect { @server.run { ActiveJobWorker.perform_later } }.not_to raise_error
      end

      it "doesn't raise on the test thread" do
        expect { ActiveJobWorker.perform_later }.not_to raise_error
      end
    end
  end
end
