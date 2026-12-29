# frozen_string_literal: true

require_relative "lib/isolator/version"

Gem::Specification.new do |spec|
  spec.name = "isolator"
  spec.version = Isolator::VERSION
  spec.authors = ["Vladimir Dementyev"]
  spec.email = ["dementiev.vm@gmail.com"]

  spec.summary = "Detect non-atomic interactions within DB transactions"
  spec.description = "Detect non-atomic interactions within DB transactions"
  spec.homepage = "https://github.com/palkan/isolator"
  spec.license = "MIT"

  spec.required_ruby_version = ">= 3.4"

  spec.files = Dir.glob("lib/**/*") + Dir.glob("skills/**/*") +
    %w[README.md LICENSE.txt CHANGELOG.md UPGRADE_NOTES.md hyperdrive.yml]

  spec.metadata = {
    "bug_tracker_uri" => "http://github.com/palkan/isolator/issues",
    "changelog_uri" => "https://github.com/palkan/isolator/blob/master/CHANGELOG.md",
    "documentation_uri" => "http://github.com/palkan/isolator",
    "homepage_uri" => "http://github.com/palkan/isolator",
    "source_code_uri" => "http://github.com/palkan/isolator",
    "funding_uri" => "https://github.com/sponsors/palkan",
    "hyperdrive_targets" => "railties",
    "hyperdrive_artifacts" => "skill"
  }

  spec.require_paths = ["lib"]

  spec.add_development_dependency "bundler", ">= 1.16"
  spec.add_development_dependency "rake", "~> 13.0"
  spec.add_development_dependency "rspec", "~> 3.13"
  spec.add_development_dependency "rspec-rails", "~> 8.1"
  spec.add_development_dependency "require-hooks", "~> 0.5"
  spec.add_development_dependency "minitest", "~> 6.1"

  spec.add_development_dependency "sidekiq", "~> 8.1.1"
  spec.add_development_dependency "webmock", "~> 5.1"
  spec.add_development_dependency "ssrf_filter", "~> 1.6"
  spec.add_development_dependency "vcr"
  spec.add_development_dependency "faraday"
  spec.add_development_dependency "faraday-excon"
  spec.add_development_dependency "httparty"
  spec.add_development_dependency "rest-client"
  spec.add_development_dependency "resque"
  spec.add_development_dependency "fakeredis"
  spec.add_development_dependency "resque-scheduler"
  spec.add_development_dependency "sucker_punch"
  spec.add_development_dependency "database_cleaner"
  spec.add_development_dependency "database_cleaner-active_record"
  spec.add_development_dependency "after_commit_everywhere"
  spec.add_development_dependency "webrick"
  spec.add_development_dependency "net-smtp"

  spec.add_development_dependency "httpclient"
  spec.add_development_dependency "ethon"
  spec.add_development_dependency "typhoeus"
  spec.add_development_dependency "excon"
  spec.add_development_dependency "httpx"
  spec.add_development_dependency "net-http2"

  # HTTP.rb and Async::HTTP use native extensions unavailable on JRuby.
  unless defined?(JRUBY_VERSION)
    spec.add_development_dependency "http"
    spec.add_development_dependency "async-http"
  end
end
