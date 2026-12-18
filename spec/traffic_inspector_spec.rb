# frozen_string_literal: true

require "spec_helper"

describe TrafficInspector do
  it "has a version number" do
    expect(TrafficInspector::VERSION).not_to be nil
  end

  describe ".disable!" do
    it "disables traffic_inspector" do
      TrafficInspector.enable!
      expect {
        TrafficInspector.disable!
      }.to change { TrafficInspector.enabled? }.to(false)
    end
  end

  describe ".enable!" do
    it "enables traffic_inspector" do
      expect {
        TrafficInspector.enable!
      }.to change { TrafficInspector.enabled? }.to(true)
    end
  end

  describe ".data" do
    it "is empty by default" do
      expect(TrafficInspector.data).to be_empty
    end
  end

  describe ".store" do
    it "stores data items" do
      data_item = TrafficInspector::DataItem.new
      expect {
        TrafficInspector.store(data_item)
      }.to change { TrafficInspector.data.include?(data_item) }.to(true)
    end

    it "stores no more than capacity if set (and rotate by default)" do
      TrafficInspector.config.store = {capacity: 1}

      first = TrafficInspector::DataItem.new
      TrafficInspector.store(first)
      expect(TrafficInspector.data.include?(first)).to be_truthy

      second = TrafficInspector::DataItem.new
      TrafficInspector.store(second)
      expect(TrafficInspector.data.include?(first)).to be_falsey
      expect(TrafficInspector.data.include?(second)).to be_truthy
    end

    it "do not stores data without rotation" do
      TrafficInspector.config.store = {capacity: 1, rotate: false}

      first = TrafficInspector::DataItem.new
      TrafficInspector.store(first)
      second = TrafficInspector::DataItem.new
      TrafficInspector.store(second)

      expect(TrafficInspector.data.include?(first)).to be_truthy
      expect(TrafficInspector.data.include?(second)).to be_falsey
    end
  end

  context ".clear!" do
    it "clears data" do
      TrafficInspector.store(TrafficInspector::DataItem.new)

      expect {
        TrafficInspector.clear!
      }.to change { TrafficInspector.data.empty? }.to(true)
    end
  end

  context "config" do
    it "is configurable" do
      expect {
        TrafficInspector.config.enabled = true
      }.to change { TrafficInspector.config.enabled }.from(false).to(true)
    end

    it "is configurable with block" do
      expect {
        TrafficInspector.config do |c|
          c.enabled = true
        end
      }.to change { TrafficInspector.config.enabled }.from(false).to(true)
    end
  end

  it "theadsafe" do
    expect do
      Thread.new do
        TrafficInspector.enable!
        expect(TrafficInspector.enabled?).to be_truthy
      end.join
    end.not_to change { TrafficInspector.enabled? }
  end
end
