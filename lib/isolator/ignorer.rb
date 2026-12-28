# frozen_string_literal: true

module Isolator
  class Ignorer
    class ParseError < StandardError; end

    # Optional integrations may be absent in the current environment.
    BUILT_IN_ADAPTERS = %w[http ssrf active_job sidekiq resque resque_scheduler sucker_punch mailer action_cable].freeze

    def self.prepare(path:)
      return unless File.exist?(path)

      require "yaml"
      config = YAML.load_file(path, aliases: true)
      unless config.is_a?(Hash)
        raise ParseError, "Unable to parse ignore config file #{path}. Expected Hash, got #{config.class}."
      end

      register(config, path:)
    end

    # Return the installed predicates so a source can replace just its own rules.
    def self.register(config, path:)
      warn_unknown_adapters(config, path)
      rules = Isolator.adapters.filter_map do |id, adapter|
        next unless config.key?(id)

        entries = config[id]
        raise ParseError, "#{path}: expected a list of rules for #{id}" unless entries.is_a?(Array)

        [adapter, new(adapter, entries)] unless entries.empty?
      rescue ArgumentError => e
        raise ParseError, "#{path}: invalid #{id} rule: #{e.message}"
      end

      rules.to_h do |adapter, ignorer|
        ignorer = Ractor.make_shareable(ignorer, copy: true) if RACTOR_SUPPORT
        adapter.ignore_if(ignorer)
        [adapter, ignorer]
      end
    end

    def self.warn_unknown_adapters(config, path)
      unknown = config.keys - Isolator.adapters.keys - BUILT_IN_ADAPTERS
      return if unknown.empty?

      # YAML aliases share the same list. Its first key can just name the anchor.
      config.keys.group_by { |id| config[id].object_id }.each_value do |ids|
        unknown.delete(ids.first) if ids.size > 1 && config[ids.first].is_a?(Array)
      end
      return if unknown.empty?

      warn "[Isolator] #{path}: unknown adapter keys: #{unknown.join(", ")}. Check spelling and adapter registration."
    end
    private_class_method :warn_unknown_adapters

    def initialize(adapter, entries)
      @rules = entries.map do |entry|
        fields = entry.is_a?(String) ? {"file" => entry} : entry
        raise ArgumentError, "expected a file or a non-empty mapping" unless fields.is_a?(Hash) && !fields.empty?

        fields.each { |key, value| validate_field!(key, value) }
        adapter::IgnoreRule.new(**fields.transform_keys(&:to_sym))
      end
    end

    def match?(operation)
      @rules.any? { |rule| rule.match?(operation) }
    end
    alias_method :call, :match?

    private

    def validate_field!(key, value)
      raise ArgumentError, "invalid field #{key.inspect}" unless key.is_a?(String)

      if key == "line"
        return if value.is_a?(Integer) && value.positive?
      elsif value.is_a?(String) && !value.strip.empty?
        return
      end

      raise ArgumentError, "invalid #{key}: #{value.inspect}"
    end
  end
end
