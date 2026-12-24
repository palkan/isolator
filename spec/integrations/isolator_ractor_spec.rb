# frozen_string_literal: true

require "spec_helper"

describe "Isolator standalone Ractor integration" do
  specify do
    skip "Ractors are unavailable" unless defined?(Ractor)

    expect(run_rspec("isolator_ractor")).to include("2 examples, 0 failures")
  end
end
