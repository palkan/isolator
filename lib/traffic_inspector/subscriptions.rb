# frozen_string_literal: true

module TrafficInspector
  class Subscriptions
    Snapshot = ::Data.define(:before, :around, :after) do
      def empty?
        before.empty? && around.empty? && after.empty?
      end
    end

    EMPTY = {before: [].freeze, around: [].freeze, after: [].freeze}.freeze

    # Publish immutable lists on each change. Readers can take a consistent
    # snapshot without accessing another Ractor's mutex.
    module Registry
      attr_reader :callbacks

      def add(kind, callback)
        subscription = Subscription.new(self, callback).freeze
        update do |chains|
          chains.merge(kind => (chains.fetch(kind) + [subscription]).freeze)
        end
        subscription
      end

      def include?(subscription)
        @callbacks.each_value.any? { |chain| chain.include?(subscription) }
      end

      def remove(subscription)
        update do |chains|
          kind = chains.find { |_, chain| chain.include?(subscription) }&.first
          return false unless kind
          chains.merge(kind => (chains.fetch(kind) - [subscription]).freeze)
        end
        true
      end

      def clear
        update { EMPTY }
      end

      private

      def update
        @lock.synchronize { @callbacks = yield(@callbacks).freeze }
      end
    end

    module Shared
      extend Registry

      @callbacks = EMPTY
      @lock = Mutex.new

      def self.writable?
        !defined?(::Ractor) || ::Ractor.current == ::Ractor.main
      end

      def self.update(&)
        raise ArgumentError, "Only the main Ractor can modify shared subscriptions" unless writable?
        super
      end
      private_class_method :update
    end

    include Registry

    def initialize
      @callbacks = EMPTY
      @lock = Mutex.new
    end

    def subscribe(kind, callback = nil, shared: false, &block)
      raise ArgumentError, "Unknown callback type: #{kind.inspect}" unless @callbacks.key?(kind)
      raise ArgumentError, "Pass a callback or a block" if !callback.nil? && block

      callback ||= block
      return add(kind, callback) unless shared

      if defined?(::Ractor) && !::Ractor.shareable?(callback)
        raise ArgumentError, "Shared subscriptions require a shareable callback"
      end
      Shared.add(kind, callback)
    end

    def active?
      active_callbacks?(Shared.callbacks) || active_callbacks?(@callbacks)
    end

    def snapshot
      shared = Shared.callbacks
      local = @callbacks
      Snapshot.new(
        before: enabled_callbacks(shared[:before], local[:before]),
        around: enabled_callbacks(shared[:around], local[:around]),
        after: enabled_callbacks(shared[:after], local[:after])
      )
    end

    private

    def active_callbacks?(chains)
      chains.each_value.any? { |chain| chain.any?(&:active_in_fiber?) }
    end

    def enabled_callbacks(shared, local)
      chain = shared.empty? ? local : shared + local
      chain.select(&:active_in_fiber?).freeze
    end
  end
end
