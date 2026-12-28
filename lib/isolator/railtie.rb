# frozen_string_literal: true

module Isolator
  class Railtie < ::Rails::Railtie # :nodoc:
    config.isolator = Isolator.config

    runner do
      default = Isolator.config.runner_sandbox
      case ENV.delete("ISOLATOR_SANDBOX")
      when nil
        Isolator.sandbox! if default
      when "on"
        Isolator.sandbox!
      when "off"
        if default
          warn "[Isolator] WARNING — Runner sandbox DISABLED by ISOLATOR_SANDBOX=off. " \
            "This command can send real HTTP requests, enqueue jobs, and deliver mail."
        end
      else
        raise ArgumentError, "ISOLATOR_SANDBOX must be 'on' or 'off'"
      end
    end

    module TestFixtures
      # Raise the thresholds before the test's transactions open and rollback them after they close,
      # so the transactions don't reach the thresholds (and don't trigger the isolation callbacks)
      def setup_fixtures(*)
        if run_in_transaction?
          Isolator.incr_thresholds!
          @isolator_thresholds_raised = true
        end

        super
      rescue Exception # rubocop:disable Lint/RescueException
        # rspec-rails doesn't call teardown_fixtures when the setup fails (Minitest does)
        isolator_rollback_thresholds!
        raise
      end

      def teardown_fixtures(*)
        super
      ensure
        isolator_rollback_thresholds!
      end

      private

      def isolator_rollback_thresholds!
        return unless @isolator_thresholds_raised

        @isolator_thresholds_raised = false
        Isolator.decr_thresholds!
      end
    end

    initializer "isolator.backtrace_cleaner" do
      ActiveSupport.on_load(:active_record) do
        Isolator.backtrace_cleaner = lambda do |location|
          ::Rails.backtrace_cleaner.clean_frame(location)
        end
      end
    end

    config.after_initialize do
      # Try to load Rails base classes to trigger their load hooks
      begin
        ::ActionMailer::Base
      rescue NameError
      end

      begin
        ::ActiveJob::Base
      rescue NameError
      end

      # Discover HTTP clients loaded during application initialization.
      ::TrafficInspector.activate if Isolator.has_adapter?(:http)

      Isolator.config.ignorer&.prepare(path: ".isolator_todo.yml")
      Isolator.config.ignorer&.prepare(path: ".isolator_ignore.yml")

      next unless Rails.env.test?

      ActiveSupport.on_load(:active_record_fixtures) do
        # Rails 8.2 do not instrument fixture transactions
        next if ::ActiveRecord::TestFixtures.private_method_defined?(:begin_fixture_transaction)

        ::ActiveRecord::TestFixtures.prepend(TestFixtures)
      end
    end
  end
end
