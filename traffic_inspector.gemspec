# frozen_string_literal: true

require_relative "lib/traffic_inspector/version"

Gem::Specification.new do |spec|
  spec.name = "traffic_inspector"
  spec.version = TrafficInspector::VERSION
  spec.authors = ["Andrey Deryabin", "Vladimir Dementyev"]
  spec.email = ["aderyabin@evilmartians.com", "dementiev.vm@gmail.com"]

  spec.summary = "Inspect outbound HTTP requests (ex-Sniffer). Note: the gem is distributed as a part of isolator gem."
  spec.homepage = "https://github.com/palkan/isolator"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.4"

  spec.files = %w[lib/traffic_inspector/LICENSE.txt]
end
