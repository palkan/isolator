# frozen_string_literal: true

require "spec_helper"

describe "Isolator standalone Ractor integration" do
  before { skip "Requires Ruby 4 Ractors" unless defined?(Ractor) && Ractor.respond_to?(:shareable_proc) }

  it "shares settings with workers" do
    expect(run_rspec("isolator_ractor")).to include("4 examples, 0 failures")
  end

  it "supports default settings and main Ractor configuration changes" do
    expect(run_rspec("isolator_ractor_core")).to include("2 examples, 0 failures")
  end
end
