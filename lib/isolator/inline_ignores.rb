# frozen_string_literal: true

module Isolator
  module InlineIgnores
    DIRECTIVE = /\A#\s*isolator:disable(-next-line)?\s+([\w-]+)(?:\s+--.*)?\s*\z/
    DEFAULT_PATHS = %w[app lib].freeze
    Source = Data.define(:entries, :predicates)

    @registrations = {}
    @installed = {}

    class << self
      def configure(value)
        @registrations.keys.each { |path| clear(path) }
        @patterns = nil
        return false unless value && available?

        paths = (value == true) ? DEFAULT_PATHS : Array(value)
        @patterns = paths.flat_map do |path|
          dir = File.expand_path(path)
          patterns = [File.join(dir, "*.rb")]
          if path.to_s != dir
            patterns << File.join(path, "*.rb") << File.join(".", path, "*.rb")
          end
          patterns
        end
        install(@patterns) unless @installed[@patterns]
        value
      end

      def adapter_registered(id)
        @registrations.each do |path, source|
          next unless source.entries.key?(id)

          source.predicates.merge!(Ignorer.register(source.entries.slice(id), path:))
        end
      end

      private

      def available?
        require "require-hooks/setup"
        require "prism"
        true
      rescue LoadError => e
        raise unless e.path == "require-hooks/setup"

        warn "[Isolator] Inline ignores require the require-hooks gem. Add it to your Gemfile."
        false
      end

      def install(patterns)
        RequireHooks.around_load(patterns:) do |path, &load|
          refresh(File.realpath(path)) if @patterns == patterns
          load.call
        end
        @installed[patterns] = true
      end

      def clear(path)
        source = @registrations.delete(path)
        return unless source

        source.predicates.each { |adapter, predicate| adapter.ignores.delete(predicate) }
      end

      def refresh(path)
        clear(path)
        source = File.binread(path)
        return unless source.include?("isolator:disable")

        config = {}
        Prism.parse_comments(source).each do |comment|
          match = DIRECTIVE.match(comment.slice)
          next unless match

          next_line, id = match.captures
          line = comment.location.start_line
          if next_line
            next if comment.trailing?
            line += 1
          else
            next unless comment.trailing?
          end

          (config[id] ||= []) << {"file" => path, "line" => line}
        end
        return if config.empty?

        @registrations[path] = Source.new(config, Ignorer.register(config, path:))
      end
    end
  end
end
