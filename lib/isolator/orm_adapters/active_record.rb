# frozen_string_literal: true

require_relative "active_support_subscriber"

# We rely on this feature introduced in 7.1.0.beta1: https://github.com/rails/rails/pull/49192
if (ActiveRecord::VERSION::MAJOR >= 7 && ActiveRecord::VERSION::MINOR >= 1) ||
    ActiveRecord.version >= Gem::Version.new("7.1")
  require_relative "active_support_transaction_subscriber"
  Isolator::ActiveSupportTransactionSubscriber.subscribe!

  # Adds "!transaction_reset.isolator" event to track transaction state reset without events
  module Isolator::ActiveRecordAdapterTransactionResetEvent
    def reset_transaction(restore: false)
      dont_notify = @transaction_manager.nil? || (restore && @transaction_manager&.restorable?)
      ActiveSupport::Notifications.instrumenter.instrument("!transaction_reset.isolator", {connection: self}) unless dont_notify
      super
    end
  end

  ActiveRecord::ConnectionAdapters::DatabaseStatements.prepend(Isolator::ActiveRecordAdapterTransactionResetEvent)
else
  Isolator::ActiveSupportSubscriber.subscribe!("sql.active_record")
end
