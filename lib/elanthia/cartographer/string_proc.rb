# frozen_string_literal: true

require "prism"

module Elanthia
  module Cartographer
    # A StringProc is Ruby stored in a room's wayto or timeto as ";e <code>".
    # Lich turns it into a StringProc and runs it on the player's machine.
    #
    # In a split map each one lives in its own file. The file holds the code
    # exactly, plus one newline at the end so editors and `git diff` behave;
    # nothing else is changed. In particular the code is never reformatted:
    # what a reviewer reads is what players run.
    module StringProc
      PREFIX = ";e "
      KINDS = %w[wayto timeto].freeze
      # A wayto/timeto key that may become part of a file name: a room id, or
      # empty (DR has a few "" keys). Anything else could escape the map's
      # directory ("../../x"), so no file is ever made for it.
      SAFE_KEY = /\A\d*\z/
      ROOM_ID = /\A(?:0|[1-9]\d*)\z/

      # Raised for a StringProc whose room id or key can't safely name a file.
      class UnsafeKeyError < Error; end

      # Lich's rule (Map.parse_map_json): a String starting with ";e ".
      # @return [Boolean]
      def self.proc?(value)
        value.is_a?(String) && value.start_with?(PREFIX)
      end

      # The reference a split room.json stores in place of the code.
      # @return [String] e.g. "/rooms/123/wayto/stringproc-456.rb"
      def self.ref(kind, from, to)
        "/#{path(kind, from, to)}"
      end

      # Path of the code file, relative to the split map's root.
      # @return [String] e.g. "rooms/123/wayto/stringproc-456.rb"
      def self.path(kind, from, to)
        check_key!(from, to)
        "rooms/#{from}/#{kind}/stringproc-#{to}.rb"
      end

      # @raise [UnsafeKeyError] unless from is a room id and to is SAFE_KEY
      # @return [void]
      def self.check_key!(from, to)
        return if ROOM_ID.match?(from.to_s) && SAFE_KEY.match?(to.to_s)

        raise UnsafeKeyError, "room #{from.inspect}: StringProc key #{to.inspect} is not a room id; refusing to make a file for it"
      end

      # @param value [String] ";e <code>"
      # @return [String] file contents
      def self.encode(value)
        "#{value.delete_prefix(PREFIX)}\n"
      end

      # Inverse of encode. CRLF and CR become LF, as Lich's StringProc does.
      # @param contents [String] file contents
      # @return [String] ";e <code>"
      def self.decode(contents)
        "#{PREFIX}#{contents.gsub(/\r\n?/, "\n").delete_suffix("\n")}"
      end

      # Parse (never run) the code.
      # @param value [String] ";e <code>" or bare code
      # @return [Array<String>] syntax errors, empty when it parses
      def self.syntax_errors(value)
        code = value.delete_prefix(PREFIX)
        Prism.parse(code).errors.map do |err|
          "line #{err.location.start_line}: #{err.message}"
        end
      end
    end
  end
end
