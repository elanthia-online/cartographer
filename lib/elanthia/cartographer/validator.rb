# frozen_string_literal: true

module Elanthia
  module Cartographer
    # Checks a map's rooms.
    #
    # Two kinds of check:
    # - Room checks (always errors): the fields Lich reads have the types it
    #   expects, there are no keys Lich doesn't know, and every StringProc parses.
    # - Quality checks: problems Lich tolerates and the current databases already
    #   have. Within a room: a null inside paths (or title, tags...), a wayto or
    #   timeto key that isn't a room id. Across the map (the "graph" checks):
    #   wayto and timeto list the same rooms, every wayto leads to a room that
    #   exists, no uid is shared by two rooms, no wayto is null, and some room
    #   leads to each room. Across a whole map these are warnings, since the
    #   real GS and DR data would otherwise never pass. Pass `strict: true` to
    #   make them errors, which is what CI does for the rooms a pull request
    #   changes. A room nothing leads to is always only a warning: plenty of real
    #   rooms are entered by script or at login.
    class Validator
      CLIMATES = [
        "", "arid", "arid, temperate", "cold, damp", "cold, dry", "freshwater", "glacial", "hot, damp",
        "humid", "moist", "none", "saltwater", "snowy, arctic", "temperate"
      ].freeze

      TERRAINS = [
        "", "barren scrub", "coniferous", "coniferous forest", "cultivated", "deciduous", "deciduous forest",
        "grassland", "hard, flat", "hilly", "icy glacier", "mountainous", "muddy wetlands", "none",
        "plain dirt", "riparian", "rough", "sandy", "subterranean", "tropical"
      ].freeze

      ROOM_ID_KEY = /\A(?:0|[1-9]\d*)\z/

      # One problem found in one room.
      Issue = Data.define(:id, :check, :severity, :message) do
        def error? = severity == :error

        def to_h
          { id: id, check: check.to_s, severity: severity.to_s, message: message }
        end

        def to_s
          "room #{id}: [#{severity}] #{message}"
        end
      end

      # @param rooms [Array<Hash>] every room in the map (map checks need them all)
      # @param game [Symbol] :gs or :dr
      def initialize(rooms, game: Game::GS)
        @rooms = rooms
        @game = Game.fetch(game)
        @allowed_keys = (Room::KEYS + Game::EXTRA_KEYS.fetch(@game)).freeze
      end

      # @param ids [Array<Integer>, nil] only report on these rooms (nil: all)
      # @param strict [Boolean] report map checks as errors instead of warnings
      # @return [Array<Issue>]
      def issues(ids: nil, strict: false)
        wanted = ids&.to_h { |id| [id, true] }
        selected = wanted ? @rooms.select { |room| wanted[room["id"]] } : @rooms
        selected.flat_map { |room| room_issues(room, strict: strict) + map_issues(room, strict: strict) }
      end

      # Checks that need only the room itself.
      # @param strict [Boolean] report data-quality problems Lich tolerates
      #   (a null inside paths, a timeto key that isn't a room id) as errors
      # @return [Array<Issue>]
      def room_issues(room, strict: false)
        found = []
        id = room["id"]
        quality = strict ? :error : :warning
        err = ->(check, message) { found << Issue.new(id, check, :error, message) }

        err.call(:id, "id must be a non-negative integer, got #{id.inspect}") unless id.is_a?(Integer) && id >= 0
        unknown = room.keys - @allowed_keys
        err.call(:unknown_key, "unknown keys for #{@game}: #{unknown.join(", ")}") unless unknown.empty?

        %w[title description paths tags unique_loot].each do |key|
          if optional?(room, key) { |v| string_array?(v) }
            next
          elsif room[key].is_a?(Array) && room[key].all? { |v| v.is_a?(String) || v.nil? }
            found << Issue.new(id, :null_entry, quality, "#{key} contains null")
          else
            err.call(:type, "#{key} must be an array of strings")
          end
        end
        unless optional?(room, "location") { |v| v.is_a?(String) || v == true || v == false }
          err.call(:type, "location must be a string or boolean")
        end
        err.call(:climate, "unknown climate #{room["climate"].inspect}") unless optional?(room, "climate") { |v| CLIMATES.include?(v) }
        err.call(:terrain, "unknown terrain #{room["terrain"].inspect}") unless optional?(room, "terrain") { |v| TERRAINS.include?(v) }
        err.call(:type, "image must be a string") unless optional?(room, "image") { |v| v.is_a?(String) }
        unless optional?(room, "image_coords") { |v| v.is_a?(Array) && v.size == 4 && v.all?(Numeric) }
          err.call(:type, "image_coords must be four numbers")
        end
        err.call(:type, "check_location must be a boolean") unless optional?(room, "check_location") { |v| [true, false].include?(v) }
        err.call(:type, "uid must be an array of integers") unless optional?(room, "uid") { |v| v.is_a?(Array) && v.all?(Integer) }
        %w[genie_id genie_zone].each do |key|
          err.call(:type, "#{key} must be a string") unless optional?(room, key) { |v| v.is_a?(String) }
        end

        found.concat(edge_issues(room, "wayto", quality))
        found.concat(edge_issues(room, "timeto", quality))
        found
      end

      # Checks that need the rest of the map.
      # @return [Array<Issue>]
      def map_issues(room, strict: false)
        found = []
        id = room["id"]
        severity = strict ? :error : :warning
        wayto = room["wayto"].is_a?(Hash) ? room["wayto"] : {}
        timeto = room["timeto"].is_a?(Hash) ? room["timeto"] : {}

        missing_time = wayto.keys - timeto.keys
        extra_time = timeto.keys - wayto.keys
        found << Issue.new(id, :timeto_missing, severity, "wayto without timeto: #{missing_time.join(", ")}") unless missing_time.empty?
        found << Issue.new(id, :timeto_extra, severity, "timeto without wayto: #{extra_time.join(", ")}") unless extra_time.empty?

        nulls = wayto.select { |_to, v| v.nil? }.keys
        found << Issue.new(id, :null_wayto, severity, "null wayto to: #{nulls.join(", ")}") unless nulls.empty?

        dangling = wayto.keys.reject { |to| ids.key?(to.to_i) }
        found << Issue.new(id, :dangling_wayto, severity, "wayto leads to missing rooms: #{dangling.join(", ")}") unless dangling.empty?

        shared = Array(room["uid"]).select { |uid| uid_owners.fetch(uid, []).size > 1 }
        shared.each do |uid|
          others = uid_owners[uid] - [id]
          found << Issue.new(id, :shared_uid, severity, "uid #{uid} is also on room #{others.join(", ")}")
        end

        found << Issue.new(id, :unreachable, :warning, "no room leads here") unless inbound.key?(id)
        found
      end

      private

      def edge_issues(room, kind, quality)
        id = room["id"]
        edges = room[kind]
        return [Issue.new(id, :type, :error, "#{kind} must be an object")] unless edges.is_a?(Hash)

        edges.flat_map do |to, value|
          issues = []
          issues << Issue.new(id, :bad_key, quality, "#{kind} key #{to.inspect} is not a room id") unless ROOM_ID_KEY.match?(to)
          if StringProc.proc?(value)
            StringProc.syntax_errors(value).each do |msg|
              issues << Issue.new(id, :syntax, :error, "#{kind}[#{to}] StringProc does not parse: #{msg}")
            end
          elsif !valid_edge_value?(kind, value)
            issues << Issue.new(id, :type, :error, "#{kind}[#{to}] has an invalid value #{value.inspect[0, 80]}")
          end
          issues
        end
      end

      # wayto: a movement command (String) or a StringProc; null is a map warning.
      # timeto: a number, a StringProc, or null (Lich treats null as impassable).
      def valid_edge_value?(kind, value)
        return value.is_a?(String) || value.nil? if kind == "wayto"

        value.is_a?(Numeric) || value.nil?
      end

      def optional?(room, key)
        room[key].nil? || yield(room[key])
      end

      def string_array?(value)
        value.is_a?(Array) && value.all?(String)
      end

      def ids
        @ids ||= @rooms.to_h { |room| [room["id"], true] }
      end

      def inbound
        @inbound ||= @rooms.each_with_object({}) do |room, seen|
          next unless room["wayto"].is_a?(Hash)

          room["wayto"].each_key { |to| seen[to.to_i] = true unless to.to_i == room["id"] }
        end
      end

      def uid_owners
        @uid_owners ||= @rooms.each_with_object(Hash.new { |h, k| h[k] = [] }) do |room, owners|
          Array(room["uid"]).each { |uid| owners[uid] << room["id"] }
        end
      end
    end
  end
end
