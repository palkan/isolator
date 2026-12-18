# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector::DataItem do
  it "empty by default" do
    expect(described_class.new.to_h).to eq(request: nil, response: nil)
  end

  context "#to_log" do
    it "returns {} if logger disabled" do
      TrafficInspector.config.logger = false
      expect(subject.to_log).to eq({})
    end

    it "returns {} if logger is nil" do
      TrafficInspector.config.logger = nil
      expect(subject.to_log).to eq({})
    end
  end

  context "#allowed_to_inspect?" do
    it "returns true with empty data" do
      expect(described_class.new.allowed_to_inspect?).to eq(true)
    end
  end
end
