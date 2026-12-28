# frozen_string_literal: true

module Isolator
  # ActiveSupport notifications subscriber for "transaction.active_record" event (new in Rails 7.1)
  module ActiveSupportTransactionSubscriber
    FULL_ROLLBACK_PATTERN = /\AROLLBACK(?:\s+(?:TRANSACTION|WORK))?(?:\s+AND\s+NO\s+CHAIN)?\s*;?\s*\z/i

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
          # Stack items are [event_id, registration] pairs. Raw BEGIN/SAVEPOINT
          # entries use :raw. Active Record uses the same payload object for
          # the start and finish of a transaction.active_record event.
          if stack.last&.first == :raw
            stack.last[0] = payload.object_id
          else
            stack << [payload.object_id, Isolator.incr_transactions!(connection_id)]
          end
        end

        if event == "!transaction_reset.isolator"
          reset_transactions(extract_transaction_connection_id(payload))
        end
      end

      def finish(event, id, payload)
        if event.start_with?("sql.")
          if start_event?(payload[:sql]) && !payload[:exception]
            connection_id = extract_connection_id(payload)

            stacks[connection_id] << [:raw, Isolator.incr_transactions!(connection_id)]
          end

          if finish_event?(payload[:sql])
            connection_id = extract_connection_id(payload)

            if FULL_ROLLBACK_PATTERN.match?(sanitize_query(payload[:sql]))
              # A restart may send the next BEGIN before the old transaction's
              # finish event. A successful full rollback ends all registrations.
              reset_transactions(connection_id) unless payload[:exception]
            else
              # Wait for Active Record's finish event for tracked transactions.
              pop_transaction(connection_id, :raw)
            end
          end
        end

        if event.start_with?("transaction.")
          pop_transaction(extract_transaction_connection_id(payload), payload.object_id)
        end
      end

      private

      def reset_transactions(connection_id)
        stack = stacks.delete(connection_id)

        stack&.reverse_each do |_event_id, reg|
          Isolator.decr_transactions!(connection_id, reg)
        end
      end

      def pop_transaction(connection_id, event_id)
        stack = stacks.fetch(connection_id, nil)
        return unless stack

        index = if event_id == :raw
          -1 if stack.last&.first == :raw
        else
          # A restart can send BEGIN before finishing the previous transaction.
          stack.rindex { |id, _reg| id == event_id }
        end
        return unless index

        _event_id, reg = stack.delete_at(index)
        stacks.delete(connection_id) if stack.empty?

        Isolator.decr_transactions!(connection_id, reg)
      end

      def extract_transaction_connection_id(payload)
        payload[:connection]&.object_id || 0
      end
    end

    def self.subscribe!(event = "transaction.active_record", sql_event = "sql.active_record")
      subscriber = Subscriber.new
      ::ActiveSupport::Notifications.subscribe(event, subscriber)
      ::ActiveSupport::Notifications.subscribe(sql_event, subscriber)
      ::ActiveSupport::Notifications.subscribe("!transaction_reset.isolator", subscriber)
    end
  end
end
