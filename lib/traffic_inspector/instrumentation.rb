# frozen_string_literal: true

module TrafficInspector
  class DispatchError < StandardError; end

  # The synchronous lifecycle of a single attempt. Its subscription snapshot
  # stays fixed even when callbacks change subscription state.
  class Instrumentation
    def initialize(request, callbacks, status:)
      @request = request
      @callbacks = callbacks
      @extract_status = status
      @dispatched = false
      @status = nil
      @failure = nil
    end

    def call(&dispatch)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @callbacks.before.each { |callback| callback.call(@request) }

      invoke_around(0, dispatch)
      raise @failure if @failure
      @result
    rescue Exception => error # rubocop:disable Lint/RescueException
      @failure ||= error
      raise @failure
    ensure
      notify_after(started_at)
    end

    private

    def invoke_around(index, dispatch)
      callback = @callbacks.around[index]
      return perform(dispatch) unless callback

      called = false
      active = true
      owner = Fiber.current

      callback.call(@request) do
        fail_dispatch!("The dispatch block is no longer active") unless active
        fail_dispatch!("The dispatch block must be called in the current fiber") unless Fiber.current.equal?(owner)
        fail_dispatch!("The dispatch block can only be called once") if called

        called = true
        begin
          invoke_around(index + 1, dispatch)
        rescue Exception => error # rubocop:disable Lint/RescueException
          @failure ||= error
          raise
        end
      end

      fail_dispatch!("The around_request callback must call the dispatch block") unless called
      @result
    ensure
      active = false
    end

    def fail_dispatch!(message)
      error = DispatchError.new(message)
      @failure ||= error
      raise error
    end

    def perform(dispatch)
      @dispatched = true
      @result = dispatch.call
      status = @extract_status&.call(@result)
      @status = Integer(status) unless status.nil?
      @result
    end

    def notify_after(started_at)
      outcome = Outcome.new(
        status: @status,
        exception_class: @failure&.class,
        duration: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at,
        dispatched: @dispatched
      )

      callback_error = nil
      @callbacks.after.each do |callback|
        callback.call(@request, outcome)
      rescue Exception => error # rubocop:disable Lint/RescueException
        callback_error ||= error
      end

      raise callback_error if callback_error && !@failure
    end
  end
end
