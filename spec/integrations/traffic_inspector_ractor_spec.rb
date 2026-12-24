# frozen_string_literal: true

require "spec_helper"

describe "TrafficInspector standalone Ractor integration" do
  specify do
    skip "Ractors are unavailable" unless defined?(Ractor)

    expect(run_rspec("traffic_inspector_ractor")).to include("7 examples, 0 failures")
  end
end
