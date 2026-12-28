# frozen_string_literal: true

module Isolator
  class Adapter
    class IgnoreRule
      def initialize(file: nil, line: nil, caller: nil)
        raise ArgumentError, "line and caller require a file" if !file && (line || caller)

        if file
          if (match = file.match(/:(\d+)\z/))
            raise ArgumentError, "invalid line number" if line || match[1].to_i.zero?
            line = match[1].to_i
            file = match.pre_match
          end
          @file = File.expand_path(file)
        end
        @line = line
        @caller = caller
      end

      def match?(operation)
        return true unless @file

        operation.ignore_locations.any? do |frame|
          next if @line && @line != frame.lineno
          next if @caller && @caller != frame.base_label

          # Ruby resolves symlinks in absolute_path but keeps the loaded path in path.
          matches_file?(frame.absolute_path) || (frame.path != frame.absolute_path && matches_file?(frame.path))
        end
      end

      private

      def matches_file?(path)
        path && File.fnmatch?(@file, path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
      end
    end
  end
end
