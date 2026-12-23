# frozen_string_literal: true

module TrafficInspector
  class Subscriptions
    Snapshot = ::Data.define(:before, :around, :after) do
      def empty?
        before.empty? && around.empty? && after.empty?
      end
    end

    def initialize
      @callbacks = {before: [], around: [], after: []}
      @lock = Mutex.new
    end

    def subscribe(kind, callback = nil, &block)
      chain = @callbacks.fetch(kind) { raise ArgumentError, "Unknown callback type: #{kind.inspect}" }
      raise ArgumentError, "Pass a callback or a block" if !callback.nil? && block

      subscription = Subscription.new(self, callback || block)
      @lock.synchronize { chain << subscription }
      subscription
    end

    def remove(subscription)
      @lock.synchronize do
        @callbacks.each_value.any? { |chain| chain.delete(subscription) }
      end
    end

    def active?
      @lock.synchronize do
        @callbacks.each_value.any? { |chain| chain.any?(&:enabled?) }
      end
    end

    def snapshot
      @lock.synchronize do
        Snapshot.new(
          before: @callbacks[:before].select(&:enabled?).freeze,
          around: @callbacks[:around].select(&:enabled?).freeze,
          after: @callbacks[:after].select(&:enabled?).freeze
        )
      end
    end

    def clear
      subscriptions = @lock.synchronize do
        previous = @callbacks.values.flatten(1)
        @callbacks.each_value(&:clear)
        previous
      end
      subscriptions.each(&:unsubscribe)
    end
  end
end
