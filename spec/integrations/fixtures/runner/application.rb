# frozen_string_literal: true

require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "net/http"
require "isolator"

class RunnerApp < Rails::Application
  config.root = __dir__
  config.load_defaults 8.0
  config.eager_load = false
  config.secret_key_base = "secret_key_base"
  config.logger = Logger.new(File::NULL)
  config.isolator.backtrace_limit = 12
  config.isolator.raise_exceptions = false
  config.isolator.runner_sandbox = false if ENV["DISABLE_BY_DEFAULT"]
end

RunnerApp.initialize!
