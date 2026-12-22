# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"

require "active_support"
require "uniform_notifier"

require "sidekiq"

Sidekiq.testing!(:fake)

require "resque"
require "resque-scheduler"
require "sucker_punch"

require "net/http"
require "uri"
require "json"
require "base64"
require "httpclient"
require "jsonclient"
require "typhoeus"
require "ethon"
require "excon"
require "httpx"
require "net-http2"
unless defined?(JRUBY_VERSION)
  require "http"
  require "async/http/internet"
end

begin
  require "debug" unless ENV["CI"] == "true"
rescue LoadError
end

require "isolator"

Dir["#{File.dirname(__FILE__)}/support/**/*.rb"].sort.each { |f| require f }

RSpec.configure do |config|
  config.example_status_persistence_file_path = ".rspec_status"
  config.filter_run focus: true
  config.run_all_when_everything_filtered = true

  config.order = :random

  config.define_derived_metadata(file_path: %r{/spec/integrations/}) do |metadata|
    metadata[:type] = :integration
  end

  config.include IntegrationHelpers, type: :integration

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.before(enabled: true) do
    TrafficInspector.enable!
    allow_any_instance_of(TrafficInspector::DataItem::Response).to receive(:timing).and_return(0.0006)
  end

  config.after do
    Isolator.remove_instance_variable(:@config) if
     Isolator.instance_variable_defined?(:@config)

    Isolator.clear_transactions!
    TrafficInspector.reset!
  end
end
