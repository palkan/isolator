# frozen_string_literal: true

require "spec_helper"

describe "SSRF guard" do
  it "is opt-in" do
    expect(Isolator.has_adapter?(:ssrf)).to be(false)
    expect(defined?(Isolator::UnfilteredRequestError)).to be_nil
  end

  it "checks requests independently of transaction isolation" do
    expect(run_rspec("ssrf")).to include("10 examples, 0 failures")
  end

  it "works without the HTTP adapter or ssrf_filter" do
    expect(run_rspec("ssrf_standalone")).to include("3 examples, 0 failures")
  end
end
