# frozen_string_literal: true

module Isolator
  # Wrapper over different notifications methods (exceptions, logging, uniform notifier)
  class Notifier
    attr_reader :exception, :backtrace

    def initialize(exception, backtrace = nil)
      @exception = exception
      @backtrace = backtrace
    end

    def call
      config = Isolator.config
      if config.logger || config.raise_exceptions?
        limit = config.backtrace_limit
        filter = config.backtrace_filter
        @backtrace ||= caller_locations(1, config.backtrace_capture_limit)
        frames = filter ? filter.call(backtrace) : backtrace
        frames = frames.take(limit) if limit && frames.size > limit
        log_exception(frames) if config.logger
      end

      send_notifications if config.send_notifications?
      raise(exception.class, exception.message, frames) if config.raise_exceptions?
    end

    private

    def log_exception(frames)
      separator = " ↳ "

      begin
        msg = "[ISOLATOR EXCEPTION]\n" \
              "#{exception.message}"

        frames.each do |offense_line|
          msg += "\n #{separator}#{offense_line}"
        end

        Isolator.config.logger.warn(msg)
      rescue Encoding::CompatibilityError
        should_retry = separator != " - "
        separator = " - "
        retry if should_retry
      end
    end

    def send_notifications
      return unless uniform_notifier_loaded?

      ::UniformNotifier.active_notifiers.each do |notifier|
        notifier.out_of_channel_notify exception.message
      end
    end

    def uniform_notifier_loaded?
      return true if defined?(::UniformNotifier)

      begin
        require "uniform_notifier"
      rescue LoadError
        warn(
          "Please, install and configure 'uniform_notifier' to send notifications:\n" \
          "# Gemfile\n" \
          "gem 'uniform_notifer', '~> 1.11', require: false"
        )
      end
    end
  end
end
