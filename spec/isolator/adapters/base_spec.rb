# frozen_string_literal: true

require "spec_helper"

describe Isolator::Adapter do
  let(:adapter) do
    Class.new(described_class) do
      attr_reader :value, :role

      def initialize(value, role: :write)
        @value = value
        @role = role
      end

      def check
        super unless @role == :read
      end

      def details = "value=#{@value}"
    end
  end

  it "skips construction outside isolation and when disabled" do
    expect(adapter).not_to receive(:new)
    adapter.check(1)
    allow(Isolator).to receive(:within_transaction?).and_return(true)
    adapter.disable!
    adapter.check(1)
  end

  it "allows operation-specific checks and details" do
    allow(Isolator).to receive(:within_transaction?).and_return(true)
    expect { adapter.check(1, role: :read) }.not_to raise_error
    expect { adapter.check(2) }.to raise_error(Isolator::UnsafeOperationError, /value=2/)
  end

  it "passes the operation to each predicate once and stops at the first match" do
    allow(Isolator).to receive(:within_transaction?).and_return(true)
    calls = []
    adapter.ignore_if do |operation|
      calls << [operation.value, operation.role]
      operation.value == 1
    end
    adapter.ignore_if do |operation|
      calls << operation.value
      false
    end
    expect { adapter.check(1, role: :write) }.not_to raise_error
    expect { adapter.check(2, role: :write) }.to raise_error(Isolator::UnsafeOperationError)
    expect(calls).to eq [[1, :write], [2, :write], 2]
  end
end
