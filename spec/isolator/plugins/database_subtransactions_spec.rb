# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Database subtransactions" do
  before do
    Isolator.config.max_subtransactions_depth = 1
  end

  it "allows transactions up to the limit" do
    expect {
      ActiveRecord::Base.transaction do
        User.create(name: "test")
        ActiveRecord::Base.transaction(requires_new: true) do
          User.create(name: "test")
        end
      end
    }.not_to raise_error
  end

  it "raises error when exceeding the limit" do
    expect {
      ActiveRecord::Base.transaction do
        User.create(name: "test")
        ActiveRecord::Base.transaction(requires_new: true) do
          User.create(name: "test")
          ActiveRecord::Base.transaction(requires_new: true) do
            User.create(name: "test")
          end
        end
      end
    }.to raise_error(Isolator::MaxSubtransactionsExceededError)
  end

  it "does not count a restarted transaction as a subtransaction", skip: !defined?(Isolator::ActiveSupportTransactionSubscriber) do
    Isolator.config.max_subtransactions_depth = 0
    record = Post.create!(title: "test")

    expect {
      Post.transaction do
        Post.transaction(requires_new: true) do
          record.update!(title: "rolled back")
          raise ActiveRecord::Rollback
        end

        record.update!(title: "committed")
      end
    }.not_to raise_error
  ensure
    # A violation during the restart can leave the connection in a transaction.
    Post.connection.reconnect!
  end
end
