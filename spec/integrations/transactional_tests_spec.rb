# frozen_string_literal: true

require "spec_helper"

describe "Rails transactional tests" do
  context "Minitest" do
    specify "tests with exceptions" do
      output = run_minitest("transactional", name: "test_raise_with_transaction")

      expect(output).to include("2 runs, 0 assertions, 0 failures, 2 errors")
    end

    specify "tests with exceptions" do
      output = run_minitest("transactional", name: "test_no_transaction_no_raise")

      expect(output).to include("2 runs, 2 assertions, 0 failures, 0 errors")
    end

    specify "tests after a connection reset dropped a test's transaction", skip: !defined?(Isolator::ActiveSupportTransactionSubscriber) do
      output = run_minitest("transactional", name: "/test_reset_/")

      expect(output).to include("2 runs, 2 assertions, 0 failures, 0 errors")
    end

    specify "tests after a test's fixture setup failed" do
      output = run_minitest("transactional", name: "/test_setup_failure_/")

      expect(output).to include("2 runs, 2 assertions, 0 failures, 1 errors")
    end
  end

  context "RSpec" do
    specify "tests with exceptions" do
      output = run_rspec("transactional", tag: "offense")

      expect(output).to include("1 example, 1 failure")
    end

    specify "tests with exceptions" do
      output = run_rspec("transactional", tag: "no_transaction")

      expect(output).to include("1 example, 0 failures")
    end

    specify "tests with group-level transactions" do
      output = run_rspec("transactional", tag: "nested")

      expect(output).to include("2 examples, 1 failure")
    end

    specify "multiple databases" do
      output = run_rspec("transactional", tag: "multi")

      expect(output).to include("2 examples, 0 failures")
    end

    specify "tests after a test's fixture setup failed" do
      output = run_rspec("transactional", tag: "setup_failure")

      expect(output).to include("2 examples, 1 failure")
    end

    specify "multiple databases with concurrent transactions disallowed" do
      output = run_rspec("transactional", tag: "concurrent_multi")

      expect(output).to include("2 examples, 0 failures")
    end

    context "with ActiveRecord's transaction depth", skip: !defined?(Isolator::ActiveSupportTransactionSubscriber) do
      specify "tests after a connection reset dropped a test's transaction" do
        output = run_rspec("transactional", tag: "reset")

        expect(output).to include("4 examples, 0 failures")
      end

      specify "server threads sharing the test's connections, like in system tests" do
        output = run_rspec("transactional", tag: "server_thread")

        expect(output).to include("6 examples, 0 failures")
      end

      specify "tests after a connection is disconnected within a test's transaction" do
        output = run_rspec("transactional", tag: "remove")

        expect(output).to include("2 examples, 0 failures")
      end
    end
  end
end
