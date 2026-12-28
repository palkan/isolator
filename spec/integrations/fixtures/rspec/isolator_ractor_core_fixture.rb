# frozen_string_literal: true

require "isolator/core"

describe "Isolator core without adapters" do
  it "tracks transactions with the default configuration" do
    worker = Ractor.new do
      Isolator.incr_transactions!
      result = [Isolator.config.backtrace_limit, Isolator.within_transaction?]
      Isolator.decr_transactions!
      result << Isolator.within_transaction?
    end

    expect(worker.value).to eq [5, true, false]
  end

  it "allows ordinary main Ractor callbacks and shares subsequent configuration" do
    reports = []
    Isolator.config.report = ->(error) { reports << error }
    Isolator.config.report.call(:example)
    expect(reports).to eq [:example]

    worker = Ractor.new do
      Ractor.receive
      wrapper = Isolator.incr_transactions!
      inner = Isolator.incr_transactions!
      [Isolator.config.backtrace_limit, wrapper.real?, inner.real?]
    end
    Isolator.configure do |config|
      config.report = nil
      config.backtrace_limit = 7
    end
    Isolator.default_threshold = 2
    worker.send(:ready)
    expect(worker.value).to eq [7, false, true]
  ensure
    Isolator.default_threshold = 1
    Isolator.config.backtrace_limit = 5
  end
end
