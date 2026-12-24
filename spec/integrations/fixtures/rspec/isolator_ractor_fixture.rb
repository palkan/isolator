# frozen_string_literal: true

require "isolator"

describe Isolator::TransactionManager do
  it "checks shared HTTP subscriptions in a worker with no transaction" do
    worker = Ractor.new do
      request = TrafficInspector::Request.new(method: :get, scheme: :https, host: "example.org",
        port: 443, path: "/", client: :net_http)
      [TrafficInspector.active?, TrafficInspector.instrument(request) { :sent }]
    end

    expect(worker.respond_to?(:value) ? worker.value : worker.take).to eq [true, :sent]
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

    results = workers.map { |worker| worker.respond_to?(:value) ? worker.value : worker.take }
    expect(results).to eq [
      [[1, 2, 1, 0], [0, 0], 0],
      [[0, 1, 0, 0], [0, 0], 0]
    ]
  end
end
