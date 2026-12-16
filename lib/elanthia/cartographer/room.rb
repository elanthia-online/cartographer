# frozen_string_literal: true

require "json"

module Elanthia
  module Cartographer
    # The canonical form of one room: exactly what Lich's own Map#to_json writes.
    #
    # Lich defines the format, so cartographer copies its rules rather than
    # inventing its own:
    # - keys in Lich's order, with game-specific keys (DR's genie_*) after uid
    # - wayto and timeto sorted by integer room id
    # - tags sorted case-insensitively, ties broken case-sensitively
    # - nil values and empty arrays dropped; empty hashes and false are kept
    # - rendered with JSON.pretty_generate
    #
    # The databases Lich downloads are byte for byte this output joined into one
    # array (see Mapdb.dump), which is what makes a lossless split and build possible.
    module Room
      KEYS = %w[
        id title description paths location climate terrain wayto timeto
        image image_coords tags check_location unique_loot uid
      ].freeze

      ALL_KEYS = (KEYS + Game::EXTRA_KEYS.values.flatten).uniq.freeze

      # Raised when a room has keys Lich doesn't know. Lich would silently drop
      # them on its next save, so cartographer refuses rather than guess.
      class UnknownKeyError < Error; end

      # @param room [Hash] a room as parsed from JSON (string keys)
      # @return [Hash] a new hash in canonical order with canonical sorting
      # @raise [UnknownKeyError]
      def self.canonical(room)
        unknown = room.keys - ALL_KEYS
        raise UnknownKeyError, "room #{room["id"].inspect}: unknown keys #{unknown.join(", ")}" unless unknown.empty?

        out = {}
        ALL_KEYS.each do |key|
          next unless room.key?(key)

          value = room[key]
          value = sort_by_room_id(value) if %w[wayto timeto].include?(key) && value.is_a?(Hash)
          value = value.sort_by { |tag| [tag.to_s.downcase, tag.to_s] } if key == "tags" && value.is_a?(Array)
          next if value.nil? || (value.is_a?(Array) && value.empty?)

          out[key] = value
        end
        out
      end

      # @param room [Hash]
      # @return [String] the room as Lich writes it (no trailing newline)
      def self.dump(room)
        JSON.pretty_generate(canonical(room))
      end

      # Lich sorts with `k.to_i`; sort_by is not stable, so ties (which only
      # non-numeric keys could produce) fall back to the key itself.
      def self.sort_by_room_id(hash)
        hash.sort_by { |k, _v| [k.to_i, k] }.to_h
      end
      private_class_method :sort_by_room_id
    end
  end
end
