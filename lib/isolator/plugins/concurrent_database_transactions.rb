# frozen_string_literal: true

module Isolator
  class Configuration
    option :disallow_per_thread_concurrent_transactions

    alias_method :disallow_per_thread_concurrent_transactions?, :disallow_per_thread_concurrent_transactions
  end

  class ConcurrentTransactionError < UnsafeOperationError
    MESSAGE = "You are trying to open a transaction while there is an open transation to another database."
  end

  callback = proc do
    next unless Isolator.config.disallow_per_thread_concurrent_transactions?

    isolated_connections = Isolator.current_transactions.count { |_conn_id, depth| depth > 0 }

    next unless isolated_connections > 1

    backtrace = caller_locations(1, Isolator.config.backtrace_capture_limit)
    Isolator.notify(exception: ConcurrentTransactionError.new, backtrace:)
  end
  Ractor.make_shareable(callback) if RACTOR_SUPPORT
  Isolator.before_isolate(&callback)
end
