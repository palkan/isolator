# frozen_string_literal: true

require "spec_helper"

describe "ActiveRecord integration" do
  let(:ar_class) { User }

  describe ".transaction" do
    it do
      expect(Isolator).to_not be_within_transaction
      ar_class.transaction do
        ar_class.all.to_a
        expect(Isolator).to be_within_transaction
      end
      expect(Isolator).to_not be_within_transaction
    end

    context "when exception is raised within a transaction" do
      it do
        expect(Isolator).to_not be_within_transaction
        expect do
          expect do
            ar_class.transaction do
              ar_class.create!(name: "test")
              expect(Isolator).to be_within_transaction
              raise
            end
          end.to raise_error(RuntimeError)
        end.to change(ar_class, :count).by(0)
        expect(Isolator).to_not be_within_transaction
      end
    end

    # Run this test only on PG, so we can terminate the connection from the outside
    context "when connection is terminated while being within a transaction", skip: DB_CONFIG[:adapter] != "postgresql" do
      it do
        expect(Isolator).to_not be_within_transaction

        expect do
          conn_id_q = Queue.new
          cont = Queue.new

          t = Thread.new do
            expect do
              User.transaction do
                User.create!(name: "test")
                conn_id_q << User.connection.raw_connection.backend_pid
                expect(Isolator).to be_within_transaction
                cont.pop
              end
            end.to raise_error(ActiveRecord::StatementInvalid)

            expect(Isolator).to_not be_within_transaction
          end

          conn_id = conn_id_q.pop

          User.connection.execute("select pg_terminate_backend(#{conn_id})")

          cont << true

          t.join
        end.not_to change(User, :count)

        expect(Isolator).to_not be_within_transaction
      end
    end

    context "when failed to commit", skip: !(ActiveRecord::VERSION::MAJOR >= 7 && ActiveRecord::VERSION::MINOR >= 1) do
      it do
        expect(Isolator).to_not be_within_transaction

        expect do
          # Uses the seconds database here with the persistent sqlite, so we do not lose schema
          Post.transaction do
            Post.create!(title: "test")
            expect(Isolator).to be_within_transaction
            allow(Post.connection).to receive(:commit_db_transaction).and_raise("Failed to commit")
            allow(Post.connection).to receive(:rollback_db_transaction) {
              raise "Failed to rollback"
            }
          end
        end.to raise_error(/failed to rollback/i)

        expect(Isolator).to_not be_within_transaction
      end
    end

    context "when rolling back a restarting savepoint transaction", skip: !(ActiveRecord::VERSION::MAJOR >= 7 && ActiveRecord::VERSION::MINOR >= 1) do
      specify do
        expect(Isolator).to_not be_within_transaction

        begin
          # RealTransaction (begin..rollback)
          ar_class.transaction do
            ar_class.first
            # Savepoint Transaction (savepoint..rollback)
            ar_class.transaction(requires_new: true) do
              # ResetParentTransaction (rollback to outer savepoint)
              ar_class.transaction(requires_new: true) do
                ar_class.first
                expect(Isolator).to be_within_transaction
                raise ActiveRecord::Rollback
              end

              ar_class.first
            end
            ar_class.first
          ensure
            expect(Isolator).to be_within_transaction
          end
        rescue
        end

        expect(Isolator).to_not be_within_transaction
      end
    end

    context "when rolling back a lazy nested transaction", skip: !(ActiveRecord::VERSION::MAJOR >= 7 && ActiveRecord::VERSION::MINOR >= 1) do
      specify do
        record = ar_class.create!(name: "test")

        expect(Isolator).not_to receive(:warn).with("Trying to finalize an untracked transaction")

        ar_class.connection.transaction do
          ar_class.connection.transaction(requires_new: true) do
            record.touch
            raise ActiveRecord::Rollback
          end

          expect(Isolator.current_transactions).to eq(ar_class.connection.object_id => 1)
          record.touch
        end

        expect(Isolator).to_not be_within_transaction
      end
    end

    context "when Active Record finishes a transaction after beginning its replacement", skip: !defined?(Isolator::ActiveSupportTransactionSubscriber) do
      specify do
        subscriber = Isolator::ActiveSupportTransactionSubscriber::Subscriber.new
        connection = ar_class.connection
        payload = {connection: connection}
        restarted_payload = payload.dup

        subscriber.finish("sql.active_record", "notification-id", {connection: connection, sql: "BEGIN"})
        subscriber.start("transaction.active_record", "notification-id", payload)
        subscriber.finish("sql.active_record", "notification-id", {connection: connection, sql: "ROLLBACK"})

        expect(Isolator).not_to be_within_transaction

        subscriber.finish("sql.active_record", "notification-id", {connection: connection, sql: "BEGIN"})
        subscriber.finish("transaction.active_record", "notification-id", payload.merge!(outcome: :restart))
        subscriber.start("transaction.active_record", "notification-id", restarted_payload)

        expect(Isolator.current_transactions).to eq(connection.object_id => 1)

        subscriber.finish("sql.active_record", "notification-id", {connection: connection, sql: "COMMIT"})
        subscriber.finish("transaction.active_record", "notification-id", restarted_payload.merge!(outcome: :commit))

        expect(Isolator).not_to be_within_transaction
      end
    end

    context "when a rollback does not end an Active Record transaction", skip: !defined?(Isolator::ActiveSupportTransactionSubscriber) do
      ["ROLLBACK AND CHAIN", "ROLLBACK TO SAVEPOINT active_record_1"].each do |sql|
        it "waits for the transaction finish after #{sql}" do
          subscriber = Isolator::ActiveSupportTransactionSubscriber::Subscriber.new
          payload = {connection: ar_class.connection}

          subscriber.start("transaction.active_record", "notification-id", payload)
          subscriber.finish("sql.active_record", "notification-id", payload.merge(sql: sql))

          expect(Isolator).to be_within_transaction

          subscriber.finish("transaction.active_record", "notification-id", payload)

          expect(Isolator).not_to be_within_transaction
        end
      end

      it "does not unregister a failed full rollback" do
        subscriber = Isolator::ActiveSupportTransactionSubscriber::Subscriber.new
        payload = {connection: ar_class.connection}

        subscriber.finish("sql.active_record", "notification-id", payload.merge(sql: "BEGIN"))
        subscriber.finish("sql.active_record", "notification-id", payload.merge(sql: "ROLLBACK", exception: ["ActiveRecord::StatementInvalid", "Rollback failed"]))

        expect(Isolator).to be_within_transaction

        subscriber.finish("sql.active_record", "notification-id", payload.merge(sql: "ROLLBACK"))

        expect(Isolator).not_to be_within_transaction
      end
    end

    context "when Active Record emits a transaction finish that was not tracked", skip: !(ActiveRecord::VERSION::MAJOR >= 7 && ActiveRecord::VERSION::MINOR >= 1) do
      specify do
        subscriber = Isolator::ActiveSupportTransactionSubscriber::Subscriber.new

        expect(Isolator).not_to receive(:warn).with("Trying to finalize an untracked transaction")

        subscriber.finish("transaction.active_record", "transaction-id", {connection: ar_class.connection})

        expect(Isolator).to_not be_within_transaction
      end

      it "keeps the other transaction registered" do
        subscriber = Isolator::ActiveSupportTransactionSubscriber::Subscriber.new
        payload = {connection: ar_class.connection}

        subscriber.start("transaction.active_record", "notification-id", payload)
        subscriber.finish("transaction.active_record", "notification-id", payload.dup)

        expect(Isolator).to be_within_transaction

        subscriber.finish("transaction.active_record", "notification-id", payload)

        expect(Isolator).not_to be_within_transaction
      end
    end

    context "with lazy and non-lazy nested transactions" do
      specify do
        expect(Isolator).to_not be_within_transaction

        begin
          ar_class.connection.begin_transaction(joinable: false)
          ar_class.connection.begin_transaction(joinable: false, _lazy: false)

          ar_class.transaction(requires_new: true) do
            ar_class.first
            expect(Isolator).to be_within_transaction
          end

          expect(Isolator).to be_within_transaction
        ensure
          ar_class.connection.rollback_transaction
          ar_class.connection.rollback_transaction
        end

        expect(Isolator).to_not be_within_transaction
      end
    end
  end

  context "other transaction methods" do
    let(:connection) { ar_class.connection }

    describe "#execute" do
      specify do
        connection.execute("begin")
        expect(Isolator).to be_within_transaction

        connection.execute("commit")
        expect(Isolator).to_not be_within_transaction
      end

      it "unregisters every savepoint on a full rollback", skip: !defined?(Isolator::ActiveSupportTransactionSubscriber) do
        connection.execute("BEGIN")
        connection.execute("SAVEPOINT first")
        connection.execute("SAVEPOINT second")
        expect(Isolator.current_transactions).to eq(connection.object_id => 3)

        connection.execute("ROLLBACK")

        expect(Isolator).not_to be_within_transaction
      end
    end

    describe "#begin_db_transaction" do
      specify do
        connection.begin_db_transaction
        expect(Isolator).to be_within_transaction

        connection.commit_db_transaction
        expect(Isolator).to_not be_within_transaction
      end
    end

    # SQLite raises on a nested BEGIN, which stands in for a BEGIN failing on a lost connection
    context "when BEGIN fails", skip: DB_CONFIG[:adapter] != "sqlite3" do
      # Start from a fresh connection: depending on the previous example, Rails may otherwise replace
      # the connection when BEGIN fails, taking this example's own raw transaction with it
      before { Post.connection.reconnect! }

      after do
        Post.connection.execute("ROLLBACK") if Post.connection.raw_connection.transaction_active?
      end

      it "doesn't count the failed raw BEGIN" do
        Post.connection.execute("BEGIN")
        expect { Post.connection.execute("BEGIN") }.to raise_error(ActiveRecord::StatementInvalid)
        Post.connection.execute("ROLLBACK")

        expect(Isolator).to_not be_within_transaction
      end

      it "doesn't count a transaction ActiveRecord failed to open" do
        Post.connection.execute("BEGIN")
        expect { Post.transaction { Post.first } }.to raise_error(ActiveRecord::StatementInvalid)
        Post.connection.execute("ROLLBACK") if Post.connection.raw_connection.transaction_active?

        expect(Isolator).to_not be_within_transaction
      end
    end
  end

  context "with multiple connections" do
    specify do
      Post.connection.begin_db_transaction
      expect(Isolator).to be_within_transaction

      User.connection.begin_db_transaction
      expect(Isolator).to be_within_transaction

      User.connection.commit_db_transaction
      expect(Isolator).to be_within_transaction

      Post.connection.commit_db_transaction
      expect(Isolator).to_not be_within_transaction
    end
  end
end
