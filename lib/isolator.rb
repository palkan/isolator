# frozen_string_literal: true

require "isolator/version"
require "isolator/configuration"
require "isolator/adapter_builder"
require "isolator/notifier"
require "isolator/errors"
require "isolator/simple_hashie"
require "isolator/ignorer"

require "isolator/callbacks"
require "isolator/isolate"
require "isolator/transaction_manager"

require "isolator/ext/thread_fetch"

# Isolator detects unsafe operations performed within DB transactions.
module Isolator
  using Isolator::ThreadFetch

  class << self
    attr_accessor :default_connection_id

    def manager
      @manager ||= TransactionManager.new
    end

    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end

    def notify(exception:, backtrace:)
      Notifier.new(exception, backtrace).call
    end

    def enable!
      state[:disabled] = false
    end

    def disable!
      state[:disabled] = true
    end

    # Accepts block and disable Isolator within
    def disable
      return yield if disabled?
      res = nil
      begin
        disable!
        res = yield
      ensure
        enable!
      end
      res
    end

    # Accepts block and enable Isolator within
    def enable
      return yield if enabled?
      res = nil
      begin
        enable!
        res = yield
      ensure
        disable!
      end
      res
    end

    def default_threshold
      manager.thresholds.default
    end

    def default_threshold=(val)
      manager.thresholds.default = val
    end

    def transactions_threshold=(val)
      set_connection_threshold(val)
    end

    def current_transactions
      manager.transactions.local.to_h
    end

    def all_transactions
      manager.transactions.to_h
    end

    def connection_threshold(connection_id = default_connection_id.call)
      manager.thresholds[connection_id]
    end

    alias_method :transactions_threshold, :connection_threshold

    def set_connection_threshold(val, connection_id = default_connection_id.call)
      manager.thresholds[connection_id] = val

      debug!("Threshold value was changed for connection #{connection_id}: #{val}")
    end

    def incr_thresholds!
      manager.thresholds.incr!(:default)
      manager.thresholds.incr!(:all)

      debug!("Thresholds were incremented: #{manager.thresholds}, default: #{manager.thresholds.default}")
    end

    def decr_thresholds!
      manager.thresholds.decr!(:default)
      manager.thresholds.decr!(:all)

      debug!("Thresholds were decremented: #{manager.thresholds}, default: #{manager.thresholds.default}")
    end

    def incr_transactions!(connection_id = default_connection_id.call)
      manager.transactions.incr!(connection_id)

      # Workaround to track threshold changes made before opening a connection
      pending_threshold = manager.thresholds.delete(0)
      if pending_threshold
        manager.thresholds[connection_id] = pending_threshold
      end

      current_depth = manager.transactions[connection_id]
      current_threshold = manager.thresholds[connection_id]

      debug!("Transaction opened for connection #{connection_id} (total: #{current_depth}, threshold: #{current_threshold})")

      start! if current_depth == current_threshold
      if current_depth >= current_threshold
        event = {connection_id: connection_id, depth: current_depth - current_threshold + 1}.freeze
        notify!(:begin, event)
      end
    end

    def decr_transactions!(connection_id = default_connection_id.call)
      current_depth = manager.transactions[connection_id]

      if current_depth <= 0
        warn "Trying to finalize an untracked transaction"
        return
      end

      manager.transactions.decr!(connection_id)

      current_depth = manager.transactions[connection_id]
      current_threshold = manager.thresholds[connection_id]

      if current_depth >= current_threshold - 1
        event = {connection_id: connection_id, depth: current_depth - current_threshold + 1}.freeze
        notify!(:end, event)
      end

      finish! if current_depth == (current_threshold - 1)

      debug!("Transaction closed for connection #{connection_id} (total: #{current_depth}, threshold: #{current_threshold})")
    end

    def clear_transactions!
      manager.transactions.clear
    end

    def drop_transaction!(connection_id)
      manager.transactions[connection_id].times do
        decr_transactions!(connection_id)
      end
    end

    def within_transaction?
      manager.transactions.local.each do |connection_id, transaction_count|
        threshold = manager.thresholds[connection_id]
        if transaction_count >= threshold
          debug!("Within transaction #{connection_id} (total: #{transaction_count}, threshold: #{threshold})")
          return true
        end
      end
      false
    end

    def enabled?
      !disabled?
    end

    def disabled?
      state[:disabled] == true
    end

    def adapters
      @adapters ||= Isolator::SimpleHashie.new
    end

    def has_adapter?(id)
      adapters.key?(id.to_s)
    end

    def load_ignore_config(path)
      warn "[DEPRECATION] `load_ignore_config` is deprecated. Please use `Isolator::Ignorer.prepare` instead."
      Isolator::Ignorer.prepare(path: path)
    end

    include Isolator::Isolate
    include Isolator::Callbacks

    attr_accessor :debug_enabled, :backtrace_cleaner, :backtrace_length

    private

    attr_accessor :state

    def debug!(msg)
      return unless debug_enabled

      separator = " ↳ "

      begin
        msg = "[ISOLATOR DEBUG] #{msg}"
        if backtrace_cleaner && backtrace_length.positive?
          source = extract_source_location(caller)

          msg = "#{msg}\n #{separator}#{source.join("\n")}" unless source.empty?
        end

        $stdout.puts(colorize_debug(msg))
      rescue Encoding::CompatibilityError
        should_retry = separator != " - "
        separator = " - "
        retry if should_retry
      end
    end

    def extract_source_location(locations)
      backtrace_cleaner.call(locations.lazy)
        .take(backtrace_length).to_a
    end

    def colorize_debug(msg)
      return msg unless $stdout.tty?

      "\u001b[31;1m#{msg}\u001b[0m"
    end
  end

  self.state = ThreadStateProxy.new
  self.default_threshold = 1
  self.default_connection_id = -> { ActiveRecord::Base.connected? ? ActiveRecord::Base.connection.object_id : 0 }
  self.debug_enabled = ENV["ISOLATOR_DEBUG"] == "true"
  self.backtrace_length = ENV.fetch("ISOLATOR_BACKTRACE_LENGTH", 1).to_i
end

require "isolator/orm_adapters"

require "isolator/adapters"
require "isolator/railtie" if defined?(Rails)
require "isolator/database_cleaner_support" if defined?(DatabaseCleaner)

# Built-in extensions
require "isolator/plugins/concurrent_database_transactions"
require "isolator/plugins/database_subtransactions"
