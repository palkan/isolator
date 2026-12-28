# frozen_string_literal: true

module Isolator
  RACTOR_SUPPORT = defined?(Ractor) && Ractor.respond_to?(:shareable_proc)

  # Isolator configuration:
  #
  # - `raise_exceptions` - whether to raise an exception in case of offense;
  #   defaults to true in test env and false otherwise.
  #   NOTE: env is inferred from RACK_ENV and RAILS_ENV.
  #
  # - `logger` - logger instance (nil by default)
  #
  # - `report` - optional callable that receives the exception with its filtered backtrace
  #
  # - `backtrace_filter` - callable receiving the full array of Thread::Backtrace::Location objects
  # - `backtrace_limit` - maximum frames after filtering (nil keeps all frames)
  #
  # - `ignorer` - define a custom ignorer (must implement .prepare)
  # - `runner_sandbox` - block external operations in Rails runner by default
  #
  class Configuration
    class << self
      # Workers read a shallow, immutable copy. Application callables are left untouched.
      attr_accessor :snapshot

      def option(*names)
        return attr_accessor(*names) unless RACTOR_SUPPORT

        attr_reader(*names)
        names.each do |name|
          define_method(:"#{name}=") do |value|
            instance_variable_set(:"@#{name}", value)
            publish
            value
          end
        end
      end
    end

    attr_reader :inline_ignores
    option :raise_exceptions, :logger, :report, :backtrace_filter, :backtrace_limit, :ignorer, :runner_sandbox

    def initialize
      @inline_ignores = false
      @runner_sandbox = true
      @logger = nil
      @raise_exceptions = test_env?
      @backtrace_limit = 5
      @ignorer = Isolator::Ignorer
    end

    alias_method :raise_exceptions?, :raise_exceptions

    def inline_ignores=(value)
      return if value == @inline_ignores

      require "isolator/inline_ignores"
      @inline_ignores = InlineIgnores.configure(value)
      @inline_ignores = Ractor.make_shareable(@inline_ignores, copy: true) if RACTOR_SUPPORT
      publish
    end

    def notify?
      logger || report || raise_exceptions?
    end

    def backtrace_capture_limit
      return 0 unless notify?

      backtrace_limit unless backtrace_filter
    end

    def test_env?
      ENV["RACK_ENV"] == "test" || ENV["RAILS_ENV"] == "test"
    end

    private

    def publish
      self.class.snapshot = dup.freeze if RACTOR_SUPPORT && equal?(Isolator.config)
    end
  end
end
