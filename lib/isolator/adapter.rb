# frozen_string_literal: true

require "isolator/adapter/ignore_rule"

module Isolator
  module Adapters
  end

  # An adapter installs its own interception hook. Each instance describes
  # one operation that needs checking.
  class Adapter
    class << self
      def install!
        return if installed?

        (@install_lock ||= Mutex.new).synchronize do
          return if installed?

          install
          @installed = true
        end
      end

      def installed? = @installed == true

      def install
        raise NotImplementedError
      end

      def enable!
        @disabled = false
      end

      def disable!
        @disabled = true
      end

      def enabled? = !disabled?

      def disabled? = @disabled == true

      def ignore_if(predicate = nil, &block)
        @ignores = (ignores + [predicate || block]).freeze
      end

      def remove_ignore(predicate)
        @ignores = (ignores - [predicate]).freeze
      end

      def ignores = @ignores || [].freeze

      def check(...)
        return unless enabled? && Isolator.isolating?

        new(...).check
      end
    end

    def check
      raise exception_class.new("Operation blocked by Isolator sandbox", details:) if Isolator.sandbox?
      return if ignored?

      notify
    end

    def exception_class = Isolator::UnsafeOperationError

    def details = nil

    def ignore_locations
      @ignore_locations ||= caller_locations(1)
    end

    private

    def notify
      backtrace = caller_locations(3, Isolator.config.backtrace_capture_limit)
      Isolator.notify(exception: exception_class.new(details:), backtrace:)
    end

    def ignored?
      self.class.ignores.any? { |predicate| predicate.call(self) }
    end
  end
end
