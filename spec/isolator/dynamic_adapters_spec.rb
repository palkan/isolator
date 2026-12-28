# frozen_string_literal: true

require "spec_helper"

describe Isolator, ".register_adapter" do
  let(:adapter) do
    Class.new(Isolator::Adapter) do
      def self.install
        ExampleTarget.prepend(ExampleExtension)
      end
    end
  end

  after { Isolator.instance_variable_set(:@adapters, @original_adapters) }

  before do
    stub_const("ExampleAdapter", adapter)
    stub_const("ExampleTarget", Class.new do
      def call(number, precision: 0)
        yield number.round(precision)
      end
    end)
    stub_const("ExampleExtension", Module.new do
      def call(...)
        ExampleAdapter.check
        super
      end
    end)
    @original_adapters = Isolator.adapters
  end

  it "installs the extension once and forwards arguments, keywords and blocks" do
    expect(adapter).to receive(:install).once.and_call_original
    Isolator.register_adapter(:example, adapter)
    adapter.install!
    expect(Isolator.adapters.example).to equal(adapter)
    expect(Isolator.has_adapter?("example")).to be true
    expect(adapter).to be_installed

    target = ExampleTarget.new
    expect(target.call(1.23, precision: 1) { |n| n * 2 }).to eq 2.4
    allow(Isolator).to receive(:within_transaction?).and_return(true)
    expect { target.call(1) { raise "unexpected dispatch" } }.to raise_error(Isolator::UnsafeOperationError)
  end

  it "allows registration without installation" do
    Isolator.register_adapter(:example, adapter, install: false)
    expect(adapter).not_to be_installed
    expect(ExampleTarget.ancestors).not_to include(ExampleExtension)
    Isolator.adapters.example.install!
    expect(ExampleTarget.ancestors).to include(ExampleExtension)
  end

  it "rejects duplicate IDs before installing a replacement" do
    Isolator.register_adapter(:example, adapter)
    replacement = Class.new(Isolator::Adapter)
    expect { Isolator.register_adapter("example", replacement) }.to raise_error(/already registered/)
    expect(Isolator.adapters.example).to equal(adapter)
  end

  it "allows retrying a failed installation" do
    allow(adapter).to receive(:install).and_raise("installation failed")
    expect { Isolator.register_adapter(:example, adapter) }.to raise_error("installation failed")
    expect(Isolator.has_adapter?(:example)).to be false
    expect(adapter).not_to be_installed
    allow(adapter).to receive(:install).and_call_original
    Isolator.register_adapter(:example, adapter)
    expect(adapter).to be_installed
  end
end
