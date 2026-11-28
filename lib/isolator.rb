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

require "isolator/ext/thread_fetch"

# Isolator detects unsafe operations performed within DB transactions.
module Isolator
  using Isolator::ThreadFetch

  class ThreadStateProxy
    attr_reader :prefix

    def initialize(prefix = "isolator_")
      @prefix = prefix
    end

    def [](key)
      Thread.current[:"#{prefix}#{key}"]
    end

    def []=(key, value)
      Thread.current[:"#{prefix}#{key}"] = value
    end
  end

  class << self
    attr_accessor :default_threshold, :default_connection_id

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

    def transactions_threshold=(val)
      set_connection_threshold(val)
    end

    def transactions_threshold(connection_id = default_connection_id.call)
      connection_threshold(connection_id)
    end

    def current_transactions(connection_id = default_connection_id.call)
      state[:transactions]&.[](connection_id) || 0
    end

    def all_transactions
      prune_removed_connections!
      state[:transactions] || {}
    end

    def connection_threshold(connection_id)
      state[:thresholds]&.[](connection_id) || default_threshold
    end

    def set_connection_threshold(val, connection_id = default_connection_id.call)
      state[:thresholds] ||= Hash.new { |h, k| h[k] = Isolator.default_threshold }
      state[:thresholds][connection_id] = val

      debug!("Threshold value was changed for connection #{connection_id}: #{val}")
    end

    def incr_thresholds!
      self.default_threshold += 1
      debug!("Thresholds were incremented")

      return unless state[:thresholds]

      state[:thresholds].transform_values!(&:succ)
    end

    def decr_thresholds!
      self.default_threshold -= 1
      debug!("Thresholds were decremented")

      return unless state[:thresholds]

      state[:thresholds].transform_values!(&:pred)
    end

    def incr_transactions!(connection_id = default_connection_id.call)
      state[:transactions] ||= Hash.new { |h, k| h[k] = 0 }
      state[:transactions][connection_id] += 1

      # Workaround to track threshold changes made before opening a connection
      pending_threshold = state[:thresholds]&.delete(0)
      if pending_threshold
        state[:thresholds][connection_id] = pending_threshold
      end

      debug!("Transaction opened for connection #{connection_id} (total: #{state[:transactions][connection_id]}, threshold: #{state[:thresholds]&.fetch(connection_id, default_threshold)})")

      current_depth = current_transactions(connection_id)
      threshold = connection_threshold(connection_id)

      start! if current_depth == threshold
      if current_depth >= threshold
        event = {connection_id: connection_id, depth: current_depth - threshold + 1}.freeze
        notify!(:begin, event)
      end
    end

    def decr_transactions!(connection_id = default_connection_id.call)
      current = state[:transactions]&.[](connection_id) || 0

      if current <= 0
        warn "Trying to finalize an untracked transaction"
        return
      end

      state[:transactions][connection_id] -= 1

      current_depth = current_transactions(connection_id)
      threshold = connection_threshold(connection_id)

      if current_depth >= threshold - 1
        event = {connection_id: connection_id, depth: current_depth - threshold + 1}.freeze
        notify!(:end, event)
      end

      finish! if current_depth == (threshold - 1)

      if state[:transactions][connection_id].zero?
        state[:transactions].delete(connection_id)
        state[:active_record_connection_ids]&.delete(connection_id)
      end

      debug!("Transaction closed for connection #{connection_id} (total: #{state[:transactions].fetch(connection_id, 0)}, threshold: #{state[:thresholds]&.[](connection_id) || default_threshold})")
    end

    # Marks a connection as owned by ActiveRecord, so its count is dropped once no pool holds it
    def track_active_record_connection!(connection_id)
      return if connection_id.nil? || connection_id == 0

      (state[:active_record_connection_ids] ||= {})[connection_id] = true
    end

    def clear_transactions!
      state[:transactions]&.clear
      state[:active_record_connection_ids]&.clear
    end

    def within_transaction?
      prune_removed_connections!

      state[:transactions]&.each do |connection_id, transaction_count|
        return true if transaction_count >= connection_threshold(connection_id)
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

    # ActiveRecord drops the open transactions of a removed connection (e.g., `remove_connection`)
    # without emitting their finish events, so their counts would never go down.
    # A connection no pool holds can't have an open transaction, so its count is dropped silently.
    def prune_removed_connections!
      transactions = state[:transactions]
      return if transactions.nil? || transactions.empty?

      tracked = state[:active_record_connection_ids]
      return if tracked.nil? || tracked.empty?

      live = live_active_record_connection_ids

      tracked.keys.each do |connection_id|
        next if live.include?(connection_id)

        tracked.delete(connection_id)
        next unless transactions.delete(connection_id)

        ::Isolator::ActiveSupportTransactionSubscriber.forget_connection(connection_id) if defined?(::Isolator::ActiveSupportTransactionSubscriber)

        debug!("Transaction count dropped for removed connection #{connection_id}")
      end
    end

    def live_active_record_connection_ids
      ::ActiveRecord::Base.connection_handler.connection_pool_list(:all).each_with_object({}) do |pool, ids|
        pool.connections.each { |connection| ids[connection.object_id] = true }
      end
    end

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
