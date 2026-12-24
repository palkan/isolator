# frozen_string_literal: true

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

      def ignore_if(&block)
        ignores << block
      end

      def ignores
        @ignores ||= []
      end

      def check(...)
        return unless enabled? && Isolator.isolating?
        return if @ignores && ignored?(...)

        new(...).check
      end

      private

      def ignored?(...)
        @ignores.any? { |predicate| predicate.call(...) }
      end
    end

    def check
      backtrace = caller_locations(2, Isolator.config.backtrace_capture_limit)
      Isolator.notify(exception: exception_class.new(details:), backtrace:)
    end

    def exception_class = Isolator::UnsafeOperationError

    def details = nil
  end
end
