# frozen_string_literal: true

require "spec_helper"

describe "TrafficInspector core entry point" do
  specify do
    expect(run_rspec("traffic_inspector_core")).to include("1 example, 0 failures")
  end
end
