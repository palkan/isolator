# frozen_string_literal: true

ENV["RAILS_ENV"] = "test"

$LOAD_PATH.unshift File.expand_path("../../../../lib", __dir__)

require_relative "../../../support/rails_app"
require "rails/test_help"

class IsolatorTransactionalTest < ActiveSupport::TestCase
  self.use_transactional_tests = true if respond_to?(:use_transactional_tests)
  self.use_transactional_fixtures = true if respond_to?(:use_transactional_fixtures)

  def test_no_transaction_no_raise
    User.first
    ActiveJobWorker.perform_later
    assert true
  end

  def test_raise_with_transaction
    User.transaction do
      User.first
      ActiveJobWorker.perform_later
    end

    assert true
  end
end

class IsolatorNonTransactionalTest < ActiveSupport::TestCase
  self.use_transactional_tests = false if respond_to?(:use_transactional_tests)
  self.use_transactional_fixtures = false if respond_to?(:use_transactional_fixtures)

  def test_no_transaction_no_raise
    User.first
    ActiveJobWorker.perform_later
    assert true
  end

  def test_raise_with_transaction
    User.transaction do
      User.first
      ActiveJobWorker.perform_later
    end

    assert true
  end
end

class IsolatorConnectionResetTest < ActiveSupport::TestCase
  self.use_transactional_tests = true if respond_to?(:use_transactional_tests)
  self.use_transactional_fixtures = true if respond_to?(:use_transactional_fixtures)

  def self.test_order
    :alpha
  end

  def test_reset_a_resets_a_dirty_connection
    Post.first
    Post.connection.reconnect!(restore_transactions: true)
    assert true
  end

  def test_reset_b_doesnt_raise_in_the_next_test
    Post.first
    ActiveJobWorker.perform_later
    assert true
  end
end

class IsolatorFixtureSetupFailureTest < ActiveSupport::TestCase
  self.use_transactional_tests = true if respond_to?(:use_transactional_tests)
  self.use_transactional_fixtures = true if respond_to?(:use_transactional_fixtures)

  # The tests depend on each other's order
  def self.test_order
    :alpha
  end

  def load_fixtures(*)
    raise "Fixture setup failed" if name == "test_setup_failure_a_fails_in_setup"

    super
  end

  def test_setup_failure_a_fails_in_setup
    assert true
  end

  def test_setup_failure_b_keeps_the_threshold
    assert_equal 2, Isolator.default_threshold
    assert_raises(Isolator::BackgroundJobError) do
      User.transaction do
        User.first
        ActiveJobWorker.perform_later
      end
    end
  end
end
