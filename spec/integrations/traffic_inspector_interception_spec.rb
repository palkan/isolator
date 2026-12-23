# frozen_string_literal: true

require "spec_helper"

describe "TrafficInspector stub and cassette adapters" do
  specify do
    expect(run_rspec("traffic_inspector_interception")).to include("10 examples, 0 failures")
  end
end
