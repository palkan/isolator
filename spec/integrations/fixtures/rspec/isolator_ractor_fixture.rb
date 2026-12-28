# frozen_string_literal: true

require "isolator"

describe Isolator::TransactionManager do
  it "checks shared HTTP subscriptions in a worker with no transaction" do
    worker = Ractor.new do
      request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.org",
        port: 443, path: "/", client: :net_http)
      [TrafficInspector.active?, TrafficInspector.instrument(request) { :sent }]
    end

    expect(worker.value).to eq [true, :sent]
  end

  it "tracks the same connection ID independently in each Ractor" do
    workers = [1, 2].map do |threshold|
      Ractor.new(threshold) do |limit|
        manager = Isolator::TransactionManager.new
        manager.thresholds[42] = limit
        outer = manager.register(42)
        inner = manager.register(42)
        depths = [outer.depth, inner.depth]
        other_contexts = [
          Thread.new { manager.transactions.local[42] }.value,
          Fiber.new { manager.transactions.local[42] }.resume
        ]
        manager.unregister(inner)
        depths << manager.transactions.local[42]
        manager.unregister(outer)
        depths << manager.transactions.local[42]
        [depths, other_contexts, manager.transactions[42]]
      end
    end

    results = workers.map(&:value)
    expect(results).to eq [
      [[1, 2, 1, 0], [0, 0], 0],
      [[0, 1, 0, 0], [0, 0], 0]
    ]
  end
end

class WorkerGateway
  def send_message(value) = value
end

class WorkerAdapter < Isolator::Adapter
  module Extension
    def send_message(value)
      WorkerAdapter.check(value)
      super
    end
  end

  def self.install
    WorkerGateway.prepend(Extension)
  end

  attr_reader :value

  def initialize(value)
    @value = value
  end
end

describe "Standalone Isolator" do
  before(:context) do
    Isolator.register_adapter(:gateway, WorkerAdapter)
    WorkerAdapter.ignore_if(&Ractor.shareable_proc { |operation| operation.value == :ignored })
    Isolator::Ignorer.register({"http" => [{"host" => "allowed.test"}]}, path: "rules.yml")
    Isolator.default_connection_id = Ractor.shareable_lambda { 42 }
    Isolator.on_transaction_begin(&Ractor.shareable_proc { |event| Thread.current[:depth] = event[:depth] })
    Isolator.config.raise_exceptions = true
    Isolator.config.max_subtransactions_depth = 0
    Isolator.config.disallow_per_thread_concurrent_transactions = true
    Isolator.config.report = Ractor.shareable_lambda { |error| Thread.current[:last_report] = error.class }
  end

  it "checks custom operations and HTTP requests in two workers without worker setup" do
    workers = 2.times.map do
      Ractor.new do
        gateway = WorkerGateway.new
        request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.org",
          port: 443, path: "/", client: :net_http)
        results = [gateway.send_message(:before), Isolator.adapters.gateway]
        registration = Isolator.incr_transactions!
        begin
          results << Thread.current[:depth] << Isolator.all_transactions.dup
          results << Isolator.disable { gateway.send_message(:disabled) }
          results << gateway.send_message(:ignored)
          results << TrafficInspector.instrument(request.with(host: "allowed.test")) { :allowed }
          begin
            gateway.send_message(:blocked)
          rescue Isolator::UnsafeOperationError => e
            results << e.class << Thread.current[:last_report]
          end
          begin
            TrafficInspector.instrument(request) { :unexpected }
          rescue Isolator::HTTPError => e
            results << e.class << Thread.current[:last_report]
          end
        ensure
          Isolator.decr_transactions!(42, registration)
        end
        results << gateway.send_message(:after) << Isolator.all_transactions
      end
    end
    results = workers.map(&:value)
    expect(results).to all(eq([:before, WorkerAdapter, 1, {42 => 1}, :disabled, :ignored, :allowed,
      Isolator::UnsafeOperationError, Isolator::UnsafeOperationError, Isolator::HTTPError, Isolator::HTTPError, :after, {}]))
    expect(Isolator.all_transactions).to be_empty
  end

  it "applies both transaction plugins with the settings from the main Ractor" do
    workers = [42, 43].map do |connection_id|
      Ractor.new(connection_id) do |id|
        Isolator.incr_transactions!(42)
        Isolator.incr_transactions!(id)
      rescue Isolator::UnsafeOperationError => e
        e.class
      ensure
        Isolator.clear_transactions!
      end
    end

    expect(workers.map(&:value))
      .to eq([Isolator::MaxSubtransactionsExceededError, Isolator::ConcurrentTransactionError])
  end
end
