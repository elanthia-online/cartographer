# frozen_string_literal: true

require "fileutils"

module Elanthia
  module Cartographer
    # Turns a split map back into release files.
    module Build
      # Raised when some rooms can't be read; a partial map is never written.
      class Failed < Error
        attr_reader :errors

        def initialize(errors)
          @errors = errors
          super("#{errors.size} room(s) could not be read:\n#{errors.first(20).map(&:message).join("\n")}")
        end
      end

      # Raised for a split map with no rooms, so a missing or moved tree never
      # becomes an empty release.
      class NoRooms < Error; end

      # The map in Lich's own format, with StringProcs inline. This is the file
      # Lich loads as DATA_DIR/<game>/map-<epoch>.json.
      # @param root [String]
      # @return [String]
      # @raise [Failed, NoRooms]
      def self.native(root)
        Mapdb.dump(read!(root))
      end

      # The "userland" layout for clients that resolve StringProcs themselves
      # (VellumFE): each StringProc becomes
      #   ;e Cartographer.evaluate_script('wayto/room-<from>-to-<to>.rb')
      # and its code is written to <out_dir>/stringprocs/<kind>/room-<from>-to-<to>.rb.
      # Lich itself has no Cartographer module and can't load this format.
      # @param root [String]
      # @param out_dir [String]
      # @return [Hash{Symbol => Integer}] :rooms and :stringprocs written
      # @raise [Failed, NoRooms, StringProc::UnsafeKeyError]
      def self.userland(root, out_dir)
        procs = {}
        rooms = read!(root).map do |room|
          room = room.dup
          StringProc::KINDS.each do |kind|
            next unless room[kind].is_a?(Hash)

            room[kind] = room[kind].to_h do |to, value|
              next [to, value] unless StringProc.proc?(value)

              StringProc.check_key!(room["id"], to)
              rel = "#{kind}/room-#{room["id"]}-to-#{to}.rb"
              procs[rel] = value.delete_prefix(StringProc::PREFIX)
              [to, "#{StringProc::PREFIX}Cartographer.evaluate_script('#{rel}')"]
            end
          end
          room
        end

        sp_dir = File.join(out_dir, "stringprocs")
        FileUtils.rm_rf(sp_dir)
        StringProc::KINDS.each { |kind| FileUtils.mkdir_p(File.join(sp_dir, kind)) }
        procs.each { |rel, code| File.binwrite(File.join(sp_dir, rel), code) }
        File.binwrite(File.join(out_dir, "mapdb.json"), Mapdb.dump(rooms))
        { rooms: rooms.size, stringprocs: procs.size }
      end

      def self.read!(root)
        rooms, errors = Tree.read(root)
        raise Failed, errors unless errors.empty?
        raise NoRooms, "#{File.join(root, Tree::ROOMS_DIR)} has no rooms; nothing was written" if rooms.empty?

        rooms
      end
      private_class_method :read!
    end
  end
end
