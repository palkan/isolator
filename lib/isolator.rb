# frozen_string_literal: true

require "isolator/core"
require "isolator/orm_adapters"
require "isolator/adapters"
require "isolator/railtie" if defined?(Rails)
require "isolator/database_cleaner_support" if defined?(DatabaseCleaner)

# Built-in extensions
require "isolator/plugins/concurrent_database_transactions"
require "isolator/plugins/database_subtransactions"
