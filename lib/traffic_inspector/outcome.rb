# frozen_string_literal: true

module TrafficInspector
  # The observed outcome of a request, including attempts blocked before dispatch.
  Outcome = ::Data.define(:status, :exception_class, :duration, :dispatched) do
    def initialize(duration:, dispatched:, status: nil, exception_class: nil)
      if !exception_class.nil? && !(exception_class.is_a?(Class) && exception_class <= Exception)
        raise ArgumentError, "exception_class must be an exception class"
      end

      super(
        status: status.nil? ? nil : Integer(status),
        exception_class: exception_class,
        duration: Float(duration),
        dispatched: !!dispatched
      )
    end

    def dispatched? = dispatched

    def blocked? = !dispatched

    def failed? = !exception_class.nil?
  end
end
