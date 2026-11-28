# frozen_string_literal: true

module Isolator
  # ActiveSupport notifications subscriber for "transaction.active_record" event (new in Rails 7.1)
  module ActiveSupportTransactionSubscriber
    class Subscriber < ActiveSupportSubscriber::Subscriber
      attr_reader :stacks

      def initialize
        @stacks = Hash.new { |h, k| h[k] = [] }
      end

      def start(event, id, payload)
        if event.start_with?("transaction.")
          connection_id = extract_transaction_connection_id(payload)
          stack = stacks[connection_id]

          # transaction.active_record can be issued without a query (when we restart the transaction),
          # so we should add a new one on the stack.
          # Example: https://github.com/rails/rails/blob/ce49fa9b31cd4a21d43db39d0cea364bce28b51d/activerecord/lib/active_record/connection_adapters/abstract/transaction.rb#L337
          if stack.last == :raw
            # Update the type of the last transaction event
            stack.pop
            stack << :transaction
          else
            stack << :transaction
            Isolator.track_active_record_connection!(connection_id)
            Isolator.incr_transactions!(connection_id)
          end
        end
      end

      def finish(event, id, payload)
        if event.start_with?("sql.")
          if start_event?(payload[:sql]) && !payload[:exception]
            connection_id = extract_connection_id(payload)
            stack = stacks[connection_id]

            stack << :raw

            Isolator.track_active_record_connection!(connection_id)
            Isolator.incr_transactions!(connection_id)
          end

          if finish_event?(payload[:sql])
            connection_id = extract_connection_id(payload)
            # Don't add an empty stack for a transaction we didn't track
            stack = stacks.fetch(connection_id, nil)

            # Decrement only if the transaction was started in the raw mode,
            # otherwise we should wait for the "transaction" event
            if stack&.last == :raw
              stack.pop
              stacks.delete(connection_id) if stack.empty?

              Isolator.decr_transactions!(connection_id)
            end
          end
        end

        if event.start_with?("transaction.")
          connection_id = extract_transaction_connection_id(payload)
          stack = stacks.fetch(connection_id, nil)

          if stack&.last == :transaction
            stack.pop
            stacks.delete(connection_id) if stack.empty?

            Isolator.decr_transactions!(connection_id)
          end
        end
      end

      private

      def extract_transaction_connection_id(payload)
        payload[:connection]&.object_id || 0
      end
    end

    class << self
      attr_reader :subscriber

      def subscribe!(event = "transaction.active_record", sql_event = "sql.active_record")
        @subscriber = Subscriber.new
        ::ActiveSupport::Notifications.subscribe(event, subscriber)
        ::ActiveSupport::Notifications.subscribe(sql_event, subscriber)
      end

      # Drops the transaction stack of a connection that was removed with its transactions open
      def forget_connection(connection_id)
        subscriber&.stacks&.delete(connection_id)
      end
    end
  end
end
