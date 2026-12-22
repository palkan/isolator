# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector::Config do
  subject(:config) { TrafficInspector.config }

  it "loads default values", :aggregate_failures do
    expect(config.store).to be_truthy
    expect(config.enabled).to be_falsey
    expect(config.url_whitelist).to be(nil)
    expect(config.url_blacklist).to be(nil)
  end

  it "overrides a value" do
    expect {
      config.store = false
    }.to change { config.store }.from(true).to(false)
  end

  it "accepts explicit configuration values" do
    config = described_class.new(enabled: true, store: {capacity: 3})
    expect(config.enabled).to be_truthy
    expect(config.capacity).to eq 3
  end

  describe "#store" do
    it "allows store to be a hash" do
      config.store = {}
      expect(config.store).to be_truthy
      expect(config.capacity?).to be_falsey
      expect(config.rotate?).to be_falsey
      expect { config.capacity }.to raise_error KeyError
    end

    it "allows capacity to be set" do
      config.store = {capacity: 50}
      expect(config.store).to be_truthy
      expect(config.capacity?).to be_truthy
      expect(config.rotate?).to be_truthy
      expect(config.capacity).to eq 50
    end

    it "allows rotate to be set with capacity" do
      config.store = {capacity: 50, rotate: false}
      expect(config.rotate?).to be_falsey

      config.store = {capacity: 50, rotate: true}
      expect(config.rotate?).to be_truthy
    end
  end
end
