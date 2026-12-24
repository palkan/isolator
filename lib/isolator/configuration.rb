# frozen_string_literal: true

module Isolator
  # Isolator configuration:
  #
  # - `raise_exceptions` - whether to raise an exception in case of offense;
  #   defaults to true in test env and false otherwise.
  #   NOTE: env is inferred from RACK_ENV and RAILS_ENV.
  #
  # - `logger` - logger instance (nil by default)
  #
  # - `send_notifications` - whether to send notifications (through uniform_notifier);
  #   defaults to false
  #
  # - `backtrace_filter` - callable receiving the full array of Thread::Backtrace::Location objects
  # - `backtrace_limit` - maximum frames after filtering (nil keeps all frames)
  #
  # - `ignorer` - define a custom ignorer (must implement .prepare)
  #
  class Configuration
    attr_accessor :raise_exceptions, :logger, :send_notifications,
      :backtrace_filter, :backtrace_limit, :ignorer

    def initialize
      @logger = nil
      @raise_exceptions = test_env?
      @send_notifications = false
      @backtrace_limit = 5
      @ignorer = Isolator::Ignorer
    end

    alias_method :raise_exceptions?, :raise_exceptions
    alias_method :send_notifications?, :send_notifications

    def backtrace_capture_limit
      return 0 unless logger || raise_exceptions?

      backtrace_limit unless backtrace_filter
    end

    def test_env?
      ENV["RACK_ENV"] == "test" || ENV["RAILS_ENV"] == "test"
    end
  end
end
