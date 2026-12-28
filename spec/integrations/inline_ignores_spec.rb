# frozen_string_literal: true

require "spec_helper"

describe "Inline ignores" do
  specify do
    expect(run_rspec("inline_ignores")).to include("6 examples, 0 failures")
  end
end
