# frozen_string_literal: true

module TrafficInspector
  # The observed outcome of a request, including attempts blocked before dispatch.
  # retry_count excludes the initial attempt and is nil when unobserved.
  Outcome = ::Data.define(:status, :exception_class, :duration, :dispatched, :retry_count) do
    def initialize(duration:, dispatched:, status: nil, exception_class: nil, retry_count: nil)
      if !exception_class.nil? && !(exception_class.is_a?(Class) && exception_class <= Exception)
        raise ArgumentError, "exception_class must be an exception class"
      end

      super(
        status: status.nil? ? nil : Integer(status),
        exception_class: exception_class,
        duration: Float(duration),
        dispatched: !!dispatched,
        retry_count: retry_count.nil? ? nil : Integer(retry_count)
      )
    end

    def dispatched? = dispatched

    def blocked? = !dispatched

    def failed? = !exception_class.nil?
  end
end
