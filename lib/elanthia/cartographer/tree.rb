# frozen_string_literal: true

require "fileutils"
require "json"

module Elanthia
  module Cartographer
    # A map split into one directory per room, the layout the mapdb repo keeps
    # in git:
    #
    #   <root>/rooms/<id>/room.json                     the room, canonical (Room.dump)
    #   <root>/rooms/<id>/wayto/stringproc-<to>.rb      each StringProc's code
    #   <root>/rooms/<id>/timeto/stringproc-<to>.rb
    #
    # In room.json a StringProc is replaced by a reference to its file
    # (StringProc.ref). Splitting and reading back are exact inverses, so
    # `Mapdb.dump(Tree.read(root))` reproduces the original database byte for byte.
    module Tree
      ROOMS_DIR = "rooms"
      ROOM_FILE = "room.json"
      # A room directory name: a room id with no leading zeros.
      ID_DIR = /\A(?:0|[1-9]\d*)\z/

      # Raised for a room directory that can't be turned back into a room.
      class ReadError < Error
        attr_reader :path

        def initialize(path, message)
          @path = path
          super("#{path}: #{message}")
        end
      end

      # Raised instead of reading or writing through an unsafe path: a room id
      # that isn't one (so "../../x" can't name a directory), or a symlink
      # anywhere inside the map, which could point outside it.
      class UnsafePathError < Error; end

      # Every file one room splits into. Pure: no disk access, so an in-game client can use
      # it to build a commit through the GitHub API.
      # @param room [Hash] a room with inline StringProcs
      # @return [Hash{String => String}] path relative to the root => contents
      def self.files(room)
        id = room.fetch("id")
        out = {}
        stored = room.dup
        StringProc::KINDS.each do |kind|
          next unless room[kind].is_a?(Hash)

          stored[kind] = room[kind].to_h do |to, value|
            next [to, value] unless StringProc.proc?(value)

            out[StringProc.path(kind, id, to)] = StringProc.encode(value)
            [to, StringProc.ref(kind, id, to)]
          end
        end
        { room_path(id) => "#{Room.dump(stored)}\n" }.merge(out)
      end

      # @param id [Integer, String] a room id; anything else raises
      # @return [String] e.g. "rooms/123/room.json"
      # @raise [UnsafePathError]
      def self.room_path(id)
        raise UnsafePathError, "#{id.inspect} is not a room id" unless StringProc::ROOM_ID.match?(id.to_s)

        "#{ROOMS_DIR}/#{id}/#{ROOM_FILE}"
      end

      # Write rooms under root, touching only files whose contents change.
      # @param rooms [Array<Hash>]
      # @param root [String]
      # @param prune [Boolean] delete room directories (and files inside a room's
      #   directory) that the rooms no longer produce, so a full sync mirrors
      #   deletions
      # @return [Hash{Symbol => Integer}] :created, :updated, :unchanged, :deleted
      #   counts of rooms
      # @raise [UnsafePathError] for a symlink inside the map
      def self.write(rooms, root, prune: true)
        refuse_symlink!(root, ROOMS_DIR) if prune
        stats = { created: 0, updated: 0, unchanged: 0, deleted: 0 }
        ids = {}
        rooms.each do |room|
          ids[room["id"].to_s] = true
          stats[write_room(room, root, prune: prune)] += 1
        end
        stats[:deleted] = prune_rooms(root, ids) if prune
        stats
      end

      # @return [Symbol] :created, :updated or :unchanged
      def self.write_room(room, root, prune: true)
        files = files(room)
        dir = File.join(root, ROOMS_DIR, room["id"].to_s)
        existed = Dir.exist?(dir)
        changed = false
        files.each do |rel, contents|
          changed = true if write_if_changed(root, rel, contents)
        end
        if prune && existed
          expected = files.keys.to_h { |rel| [File.join(root, rel), true] }
          Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).each do |rel|
            path = File.join(dir, rel)
            next if !File.file?(path) || expected[path]

            File.delete(path)
            changed = true
          end
          remove_empty_dirs(dir)
        end
        return :created unless existed

        changed ? :updated : :unchanged
      end

      # Room ids present under root, sorted.
      # @return [Array<Integer>]
      def self.room_ids(root)
        dir = File.join(root, ROOMS_DIR)
        return [] unless Dir.exist?(dir)

        Dir.children(dir).grep(ID_DIR).select { |id| File.file?(File.join(dir, id, ROOM_FILE)) }.map(&:to_i).sort
      end

      # Read every room under root.
      # @return [Array(Array<Hash>, Array<ReadError>)] rooms in id order, and the
      #   rooms that could not be read
      def self.read(root)
        rooms = []
        errors = []
        room_ids(root).each do |id|
          rooms << read_room(root, id)
        rescue ReadError => e
          errors << e
        end
        [rooms, errors]
      end

      # Read one room and put its StringProcs back inline.
      # @param root [String]
      # @param id [Integer, String]
      # @return [Hash]
      # @raise [ReadError]
      def self.read_room(root, id)
        rel = room_path(id)
        path = File.join(root, rel)
        if (link = symlink_in(root, rel))
          raise ReadError.new(path, "#{link} is a symlink; a map may not contain symlinks")
        end

        room = parse_room_file(path)
        raise ReadError.new(path, "id #{room["id"].inspect} does not match its directory") unless room["id"].to_s == id.to_s

        inline_procs(room, root, path)
      end

      # Parse a room.json. Also accepts the TypeScript cartographer's
      # {"checksum": ..., "room": {...}} wrapper so an old tree can be migrated;
      # Checker reports such files as not canonical.
      # @return [Hash]
      # @raise [ReadError]
      def self.parse_room_file(path)
        data = JSON.parse(File.read(path, mode: "r:UTF-8"))
        data = data["room"] if data.is_a?(Hash) && data.keys.sort == %w[checksum room]
        raise ReadError.new(path, "expected a JSON object") unless data.is_a?(Hash)

        data
      rescue JSON::ParserError => e
        raise ReadError.new(path, "not valid JSON: #{e.message}")
      rescue SystemCallError => e
        raise ReadError.new(path, e.message)
      end

      def self.inline_procs(room, root, path)
        room = room.dup
        id = room["id"]
        StringProc::KINDS.each do |kind|
          next unless room[kind].is_a?(Hash)

          room[kind] = room[kind].to_h do |to, value|
            next [to, value] unless value.is_a?(String) && value.start_with?("/#{ROOMS_DIR}/")

            expected = begin
              StringProc.ref(kind, id, to)
            rescue StringProc::UnsafeKeyError => e
              raise ReadError.new(path, e.message)
            end
            unless value == expected
              raise ReadError.new(path, "#{kind}[#{to}] refers to #{value}; a room may only refer to its own file #{expected}")
            end

            [to, StringProc.decode(read_proc(root, kind, id, to, path))]
          end
        end
        room
      end
      private_class_method :inline_procs

      def self.read_proc(root, kind, id, to, path)
        rel = StringProc.path(kind, id, to)
        if (link = symlink_in(root, rel))
          raise ReadError.new(path, "#{kind}[#{to}] refers to #{rel}, but #{link} is a symlink; a map may not contain symlinks")
        end

        File.read(File.join(root, rel), mode: "r:UTF-8")
      rescue SystemCallError
        raise ReadError.new(path, "#{kind}[#{to}] refers to #{StringProc.path(kind, id, to)}, which is missing")
      end
      private_class_method :read_proc

      # @return [Boolean] whether the file was written
      def self.write_if_changed(root, rel, contents)
        refuse_symlink!(root, rel)
        path = File.join(root, rel)
        return false if File.file?(path) && File.binread(path) == contents.b

        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, contents)
        true
      end
      private_class_method :write_if_changed

      # The first path component under root (rel itself included) that is a
      # symlink, or nil. Components that don't exist yet are fine.
      # @return [String, nil] relative path of the symlink
      def self.symlink_in(root, rel)
        parts = rel.split("/")
        parts.each_index do |i|
          sub = parts[0..i].join("/")
          return sub if File.symlink?(File.join(root, sub))
        end
        nil
      end

      def self.refuse_symlink!(root, rel)
        link = symlink_in(root, rel)
        raise UnsafePathError, "#{File.join(root, link)} is a symlink; refusing to write through it" if link
      end
      private_class_method :refuse_symlink!

      def self.prune_rooms(root, keep)
        dir = File.join(root, ROOMS_DIR)
        return 0 unless Dir.exist?(dir)

        gone = Dir.children(dir).reject { |name| keep[name] }
        gone.each { |name| FileUtils.rm_rf(File.join(dir, name)) }
        gone.size
      end
      private_class_method :prune_rooms

      def self.remove_empty_dirs(dir)
        Dir.glob("**/", base: dir).sort_by { |d| -d.count("/") }.each do |rel|
          path = File.join(dir, rel)
          Dir.rmdir(path) if Dir.empty?(path)
        end
      end
      private_class_method :remove_empty_dirs
    end
  end
end
