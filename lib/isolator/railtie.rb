# frozen_string_literal: true

module Isolator
  class Railtie < ::Rails::Railtie # :nodoc:
    module TestFixtures
      # Raise the thresholds before the fixture transactions open (and lower them after they close),
      # so the wrapper transactions never reach them: with several databases, they would otherwise
      # trigger the isolation callbacks, e.g., the concurrent transactions check
      def setup_fixtures(*)
        if run_in_transaction?
          Isolator.incr_thresholds!
          @isolator_thresholds_raised = true
        end

        super
      rescue Exception # rubocop:disable Lint/RescueException
        # rspec-rails doesn't call teardown_fixtures when the setup fails
        lower_isolator_thresholds!
        raise
      end

      def teardown_fixtures(*)
        super
      ensure
        lower_isolator_thresholds!
      end

      private

      def lower_isolator_thresholds!
        return unless @isolator_thresholds_raised

        @isolator_thresholds_raised = false
        Isolator.decr_thresholds!
      end
    end

    initializer "isolator.backtrace_cleaner" do
      ActiveSupport.on_load(:active_record) do
        Isolator.backtrace_cleaner = lambda do |locations|
          ::Rails.backtrace_cleaner.clean(locations)
        end
      end
    end

    config.after_initialize do
      # Forec load adapters after application initialization
      # (when all deps are likely to be loaded).
      load File.join(__dir__, "adapters.rb")

      # Try to load Rails base classes to trigger their load hooks
      begin
        ::ActionMailer::Base
      rescue NameError
      end

      begin
        ::ActiveJob::Base
      rescue NameError
      end

      Isolator.config.ignorer&.prepare(path: ".isolator_todo.yml")
      Isolator.config.ignorer&.prepare(path: ".isolator_ignore.yml")

      next unless Rails.env.test?

      ActiveSupport.on_load(:active_record_fixtures) do
        ::ActiveRecord::TestFixtures.prepend(TestFixtures)
      end

      # Rails <7.1 doesn't support this load hook, so we we fallback to the prev behaviour
      if (ActiveRecord::VERSION::MAJOR < 7 || ActiveRecord::VERSION::MINOR < 1) && defined?(::ActiveRecord::TestFixtures)
        ::ActiveRecord::TestFixtures.prepend(TestFixtures)
      end
    end
  end
end
