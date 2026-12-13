# frozen_string_literal: true

require "json"

module Elanthia
  module Cartographer
    # A whole map database file, in the format Lich loads and saves
    # (DATA_DIR/<game>/map-<epoch>.json).
    module Mapdb
      # Raised for a file that isn't a JSON array of rooms with integer ids.
      class FormatError < Error; end

      # @param json [String]
      # @return [Array<Hash>] rooms, in file order
      # @raise [FormatError]
      def self.parse(json)
        rooms = JSON.parse(json)
        raise FormatError, "expected a JSON array of rooms, got #{rooms.class}" unless rooms.is_a?(Array)

        rooms.each_with_index do |room, i|
          raise FormatError, "entry #{i} is not an object" unless room.is_a?(Hash)
          raise FormatError, "entry #{i}: id must be a non-negative integer, got #{room["id"].inspect}" unless room["id"].is_a?(Integer) && room["id"] >= 0
        end
        ids = rooms.map { |room| room["id"] }
        dupes = ids.tally.select { |_id, n| n > 1 }.keys
        raise FormatError, "duplicate room ids: #{dupes.first(10).join(", ")}" unless dupes.empty?

        rooms
      rescue JSON::ParserError => e
        raise FormatError, "not valid JSON: #{e.message}"
      end

      # @param path [String]
      # @return [Array<Hash>]
      def self.read(path)
        parse(File.read(path, mode: "r:UTF-8"))
      end

      # Serialize rooms the way Lich's Map.to_json does: canonical rooms in id
      # order, joined into one array with no whitespace between them.
      # @param rooms [Array<Hash>]
      # @return [String]
      def self.dump(rooms)
        "[#{rooms.sort_by { |room| room["id"] }.map { |room| Room.dump(room) }.join(",")}]"
      end
    end
  end
end
