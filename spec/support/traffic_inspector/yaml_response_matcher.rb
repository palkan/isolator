# frozen_string_literal: true

require "yaml"

module ResponseFixtures
  def self.load(path)
    file = File.read(File.expand_path("../../traffic_inspector/fixtures/#{path}.yaml", __dir__))
    YAML.safe_load(
      file.gsub("{{port}}", FakeWeb.port.to_s).gsub("{{http_version}}") { HTTP::VERSION },
      permitted_classes: [Symbol]
    )
  end
end

RSpec::Matchers.define :match_yaml_file do |path|
  match do |actual|
    expected = ResponseFixtures.load(path)

    actual[:request][:headers] = actual[:request][:headers]&.transform_keys(&:downcase)
    actual[:response][:headers] = actual[:response][:headers]&.transform_keys(&:downcase)
    actual[:response][:headers]&.reject! { |key, _| %w[date server connection].include?(key) }
    expect(actual).to eq(expected)
  end
end
