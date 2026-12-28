# frozen_string_literal: true

module Isolator
  class Configuration
    option :max_subtransactions_depth
  end

  class MaxSubtransactionsExceededError < UnsafeOperationError
    MESSAGE = "Allowed subtransaction amount exceeded"
  end

  callback = proc do |event|
    next if Isolator.config.max_subtransactions_depth.nil?

    depth = event[:depth]
    next unless (depth - 1) > Isolator.config.max_subtransactions_depth

    backtrace = caller_locations(1, Isolator.config.backtrace_capture_limit)
    Isolator.notify(exception: MaxSubtransactionsExceededError.new, backtrace:)
  end
  Ractor.make_shareable(callback) if RACTOR_SUPPORT
  Isolator.on_transaction_begin(&callback)
end
