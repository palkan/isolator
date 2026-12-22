# frozen_string_literal: true

require_relative "entry"

module TrafficInspector
  # Middleware is code configured to run before/after
  # storing inspected request/response
  # To add middleware
  #
  # TrafficInspector.config.middleware do |chain|
  #   chain.add MyHook
  # end
  #
  # class MyHook
  #   def request(data_item)
  #     puts "Before request work"
  #     yield
  #     puts "After request work"
  #   end
  #
  #   def response(data_item)
  #     puts "Before response work"
  #     yield
  #     puts "After response work"
  #   end
  # end
  module Middleware
    # Stores all the middleware configs
    class Chain
      include Enumerable

      def entries
        @entries ||= []
      end

      def each(&)
        entries.each(&)
      end

      def add(klass, *)
        entries.push(Entry.new(klass, *))
      end

      def remove(klass)
        entries.delete_if { |entry| entry.klass == klass }
      end

      def invoke_request(*)
        chain = map(&:make_new).dup
        traverse_chain = lambda do
          if chain.empty?
            yield
          else
            chain.shift.request(*, &traverse_chain)
          end
        end
        traverse_chain.call
      end

      def invoke_response(*)
        chain = map(&:make_new).dup
        traverse_chain = lambda do
          if chain.empty?
            yield
          else
            chain.shift.response(*, &traverse_chain)
          end
        end
        traverse_chain.call
      end
    end
  end
end
