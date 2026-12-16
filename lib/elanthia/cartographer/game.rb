# frozen_string_literal: true

module Elanthia
  module Cartographer
    # The two games a map database exists for, and what differs between them.
    module Game
      GS = :gs
      DR = :dr
      ALL = [GS, DR].freeze

      # Where `cartographer download` fetches each game's current map from: the
      # Elanthia Online backup repos, which mirror the database Lich downloads.
      DOWNLOAD_URLS = {
        GS => "https://raw.githubusercontent.com/elanthia-online/mapdb-backup-gs/main/map_files/mapdb.json",
        DR => "https://raw.githubusercontent.com/elanthia-online/mapdb-backup-dr/main/map_files/mapdb.json"
      }.freeze

      # Fields only one game's rooms carry (Lich's Map#json_extra_fields).
      EXTRA_KEYS = {
        GS => [].freeze,
        DR => %w[genie_id genie_zone genie_pos].freeze
      }.freeze

      # @param name [String, Symbol, nil]
      # @return [Symbol] :gs or :dr
      # @raise [ArgumentError] for any other name
      def self.fetch(name)
        game = (name || GS).to_s.downcase.to_sym
        return game if ALL.include?(game)

        raise ArgumentError, "unknown game #{name.inspect} (expected gs or dr)"
      end
    end
  end
end
