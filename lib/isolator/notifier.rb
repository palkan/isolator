# frozen_string_literal: true

module Isolator
  # Logs, reports and optionally raises a violation.
  class Notifier
    attr_reader :exception, :backtrace

    def initialize(exception, backtrace = nil)
      @exception = exception
      @backtrace = backtrace
    end

    def call
      config = Isolator.config
      return unless config.notify?

      limit = config.backtrace_limit
      filter = config.backtrace_filter
      @backtrace ||= caller_locations(1, config.backtrace_capture_limit)
      frames = filter ? filter.call(backtrace) : backtrace
      frames = frames.take(limit) if limit && frames.size > limit

      exception.set_backtrace(frames)
      log_exception(frames) if config.logger
      Isolator.disable { config.report.call(exception) } if config.report
      raise exception if config.raise_exceptions?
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
  end
end
