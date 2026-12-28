# frozen_string_literal: true

require "isolator/version"
require "isolator/configuration"
require "isolator/adapter"
require "isolator/notifier"
require "isolator/errors"
require "isolator/simple_hashie"
require "isolator/ignorer"

require "isolator/callbacks"
require "isolator/transaction_manager"

# Isolator detects unsafe operations performed within DB transactions.
module Isolator
  class << self
    attr_accessor :default_connection_id

    def manager
      if defined?(::Ractor)
        ::Ractor.store_if_absent(:isolator_manager) { TransactionManager.new(@initial_threshold || 1) }
      else
        @manager ||= TransactionManager.new
      end
    end

    def config
      return Configuration.snapshot if RACTOR_SUPPORT && !Ractor.main?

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
      @initial_threshold = val if RACTOR_SUPPORT && Ractor.main?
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

    # Registers a new transaction for the connection and returns its registration (see TransactionRegistration)
    def incr_transactions!(connection_id = default_connection_id.call)
      # Workaround to track threshold changes made before opening a connection
      pending_threshold = manager.thresholds.delete(0)
      if pending_threshold
        manager.thresholds[connection_id] = pending_threshold
      end

      reg = manager.register(connection_id)

      unless reg.real?
        debug!("Wrapper transaction opened for connection #{connection_id} (threshold: #{reg.threshold})")
        return reg
      end

      debug!("Transaction opened for connection #{connection_id} (depth: #{reg.depth}, full depth: #{reg.full_depth}, threshold: #{reg.threshold})")

      start! if reg.depth == 1
      notify!(:begin, {connection_id:, depth: reg.depth}.freeze)

      reg
    end

    # Unregisters the connection's last transaction (for adapters that don't keep registrations)
    def decr_transactions!(connection_id = default_connection_id.call, reg = nil)
      if manager.transactions[connection_id] <= 0
        warn "Trying to finalize an untracked transaction"
        return
      end

      reg ||= manager.last_registration(connection_id)

      depth = manager.unregister(reg)

      unless reg.real?
        debug!("Wrapper transaction closed for connection #{connection_id} (threshold: #{reg.threshold})")
        return
      end

      notify!(:end, {connection_id:, depth:}.freeze)
      finish! if depth.zero?

      debug!("Transaction closed for connection #{connection_id} (depth: #{depth}, threshold: #{reg.threshold})")
    end

    def clear_transactions!
      manager.transactions.clear
    end

    def within_transaction?
      manager.transactions.local.each do |connection_id, real_depth|
        next unless real_depth > 0

        debug!("Within transaction #{connection_id} (real: #{real_depth})")
        return true
      end
      false
    end

    def sandbox!
      @sandbox = true
    end

    def sandbox?
      @sandbox == true
    end

    def isolating?
      sandbox? || (enabled? && within_transaction?)
    end

    def enabled?
      !disabled?
    end

    def disabled?
      state[:disabled] == true
    end

    attr_reader :adapters

    def register_adapter(id, adapter, install: true)
      raise ArgumentError, "Adapter already registered: #{id}" if has_adapter?(id)

      adapter.install! if install
      @adapters = adapters.merge(id.to_s => adapter).freeze
      InlineIgnores.adapter_registered(id.to_s) if defined?(InlineIgnores)
      adapter
    end

    def has_adapter?(id)
      adapters.key?(id.to_s)
    end

    def load_ignore_config(path)
      warn "[DEPRECATION] `load_ignore_config` is deprecated. Please use `Isolator::Ignorer.prepare` instead."
      Isolator::Ignorer.prepare(path:)
    end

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
          source = []
          Thread.each_caller_location do |location|
            frame = backtrace_cleaner.call(location)
            next unless frame

            source << frame
            break if source.size == backtrace_length
          end

          msg = "#{msg}\n #{separator}#{source.join("\n")}" unless source.empty?
        end

        $stdout.puts(colorize_debug(msg))
      rescue Encoding::CompatibilityError
        should_retry = separator != " - "
        separator = " - "
        retry if should_retry
      end
    end

    def colorize_debug(msg)
      return msg unless $stdout.tty?

      "\u001b[31;1m#{msg}\u001b[0m"
    end
  end

  module DefaultConnection
    def self.call
      return 0 unless defined?(ActiveRecord::Base) && ActiveRecord::Base.connected?

      ActiveRecord::Base.connection.object_id
    end
  end

  Configuration.snapshot = config.dup.freeze if RACTOR_SUPPORT
  @adapters = SimpleHashie.new.freeze
  self.state = ThreadStateProxy.new.freeze
  self.default_threshold = 1
  self.default_connection_id = DefaultConnection
  self.debug_enabled = ENV["ISOLATOR_DEBUG"] == "true"
  self.backtrace_length = ENV.fetch("ISOLATOR_BACKTRACE_LENGTH", 1).to_i
end
