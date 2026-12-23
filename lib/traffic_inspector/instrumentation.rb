# frozen_string_literal: true

module TrafficInspector
  class DispatchError < StandardError; end

  # The lifecycle of a single attempt. Its subscription snapshot
  # stays fixed even when callbacks change subscription state.
  class Instrumentation
    def initialize(request, callbacks, status:, retry_count: nil, deferred: false)
      @request = request
      @callbacks = callbacks
      @extract_status = status
      @extract_retry_count = retry_count
      @dispatched = false
      @status = nil
      @failure = nil
      @deferred = deferred
    end

    def call(&dispatch)
      @started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @completion = DeferredCompletion.new(@started_at, method(:notify_after)) if @deferred
      @callbacks.before.each { |callback| callback.call(@request) }

      invoke_around(0, dispatch)
      raise @failure if @failure
      @result
    rescue Exception => error # rubocop:disable Lint/RescueException
      @failure ||= error
      raise @failure
    ensure
      if @completion
        @completion.finish_dispatch(@failure, @dispatched)
      else
        notify_after(Outcome.new(
          status: @status,
          retry_count: @retry_count,
          exception_class: @failure&.class,
          duration: Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started_at,
          dispatched: @dispatched
        ))
      end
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
      @result = @completion ? dispatch.call(@completion.method(:complete)) : dispatch.call
      status = @extract_status&.call(@result)
      @status = Integer(status) unless status.nil?
      @result
    ensure
      @retry_count = @extract_retry_count&.call
    end

    def notify_after(outcome)
      callback_error = nil
      @callbacks.after.each do |callback|
        callback.call(@request, outcome)
      rescue Exception => error # rubocop:disable Lint/RescueException
        callback_error ||= error
      end

      raise callback_error if callback_error && !outcome.failed?
    end

    # An asynchronous client can complete an attempt during dispatch or later,
    # possibly on another thread. Report once, after the around callbacks exit.
    class DeferredCompletion
      def initialize(started_at, notify)
        @started_at = started_at
        @notify = notify
        @lock = Mutex.new
        @dispatch_finished = false
        @outcome = nil
      end

      def complete(status: nil, exception_class: nil)
        outcome = @lock.synchronize do
          return if @outcome

          @outcome = build_outcome(status, exception_class, true)
          @outcome if @dispatch_finished
        end
        report(outcome) if outcome
      end

      def finish_dispatch(failure, dispatched)
        outcome = @lock.synchronize do
          @dispatch_finished = true
          @outcome = build_outcome(nil, failure.class, dispatched) if failure
          @outcome
        end
        report(outcome) if outcome
      end

      private

      def report(outcome)
        @notify.call(outcome)
      ensure
        @notify = nil
      end

      def build_outcome(status, exception_class, dispatched)
        Outcome.new(
          status: status,
          exception_class: exception_class,
          duration: Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started_at,
          dispatched: dispatched
        )
      end
    end
  end
end
