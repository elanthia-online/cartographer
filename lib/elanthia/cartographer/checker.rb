# frozen_string_literal: true

module Elanthia
  module Cartographer
    # Checks that a split map is in canonical form: every file under rooms/ is
    # exactly what Tree.files would write for the room it belongs to. Anything
    # else (a hand-edited room.json with different whitespace or key order, a
    # StringProc file with CRLF line endings, a stray file, the TypeScript
    # cartographer's checksum wrapper) would turn into noise in later diffs.
    class Checker
      # One file that isn't canonical.
      Problem = Data.define(:path, :message) do
        def to_h = { path: path, message: message }
        def to_s = "#{path}: #{message}"
      end

      SYMLINK = "is a symlink; a map may not contain symlinks"

      # @param root [String] the split map's root (the directory holding rooms/)
      def initialize(root)
        @root = root
      end

      # @param ids [Array<Integer>, nil] check only these rooms (nil: every
      #   directory under rooms/)
      # @param fix [Boolean] rewrite rooms that can be read but aren't canonical
      # @return [Array<Problem>] what is (or, with fix, was) wrong
      def problems(ids: nil, fix: false)
        names = ids ? ids.map(&:to_s) : room_dir_names
        names.flat_map { |name| room_problems(name, fix: fix) }
      end

      private

      def room_dir_names
        dir = File.join(@root, Tree::ROOMS_DIR)
        Dir.exist?(dir) ? Dir.children(dir).sort : []
      end

      def room_problems(name, fix:)
        dir = File.join(@root, Tree::ROOMS_DIR, name)
        rel_dir = "#{Tree::ROOMS_DIR}/#{name}"
        # A room a pull request deletes has nothing left to check. File.exist?
        # follows links, so a dangling one would look deleted; check the link.
        return [] unless File.exist?(dir) || File.symlink?(dir)
        return [Problem.new(rel_dir, SYMLINK)] if File.symlink?(dir)
        return [Problem.new(rel_dir, "not a room directory (expected rooms/<id>)")] unless Tree::ID_DIR.match?(name) && File.directory?(dir)
        unless File.exist?(File.join(dir, Tree::ROOM_FILE)) || File.symlink?(File.join(dir, Tree::ROOM_FILE))
          return [Problem.new("#{rel_dir}/#{Tree::ROOM_FILE}", "missing; delete the whole #{rel_dir} directory to delete the room")]
        end

        room = Tree.read_room(@root, name)
        expected = Tree.files(room)
        actual = Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).map { |rel| "#{rel_dir}/#{rel}" }
                    .select { |rel| File.file?(File.join(@root, rel)) || File.symlink?(File.join(@root, rel)) }
        problems = expected.filter_map do |rel, contents|
          path = File.join(@root, rel)
          next Problem.new(rel, "missing") unless File.file?(path)
          next if File.binread(path) == contents.b

          Problem.new(rel, "not in canonical form")
        end
        (actual - expected.keys).each do |rel|
          problems << Problem.new(rel, File.symlink?(File.join(@root, rel)) ? SYMLINK : "unexpected file: no wayto or timeto refers to it")
        end
        Tree.write_room(room, @root, prune: true) if fix && !problems.empty?
        problems
      rescue Tree::ReadError => e
        [Problem.new(relative(e.path), e.message.delete_prefix("#{e.path}: "))]
      rescue Room::UnknownKeyError, StringProc::UnsafeKeyError, Tree::UnsafePathError => e
        [Problem.new("#{rel_dir}/#{Tree::ROOM_FILE}", e.message)]
      end

      def relative(path)
        path.delete_prefix("#{@root}/")
      end
    end
  end
end
