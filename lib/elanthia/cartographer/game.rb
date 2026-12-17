# frozen_string_literal: true

module Elanthia
  module Cartographer
    # The two games a map database exists for, and what differs between them.
    module Game
      GS = :gs
      DR = :dr
      ALL = [GS, DR].freeze

      # Where `cartographer download` fetches each game's current map from: the
      # latest elanthia-online/mapdb release, in Lich's native format. GitHub
      # redirects this URL to the newest published release's asset, with no API
      # call and no rate limit. (Until mapdb v1.0.0 this was the mapdb-backup
      # repos, which stopped updating when repo.lichproject.org went offline in
      # 2026-12.)
      DOWNLOAD_URLS = {
        GS => "https://github.com/elanthia-online/mapdb/releases/latest/download/mapdb-gs.json",
        DR => "https://github.com/elanthia-online/mapdb/releases/latest/download/mapdb-dr.json"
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
