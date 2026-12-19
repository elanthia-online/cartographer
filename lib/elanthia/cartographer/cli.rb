# frozen_string_literal: true

require "json"
require "optparse"
require "tmpdir"
require_relative "../cartographer"

module Elanthia
  module Cartographer
    # The `cartographer` command. Exit status: 0 success, 1 problems found or
    # the operation failed, 2 bad usage.
    class CLI
      COMMANDS = {
        "download"       => "fetch a game's current map database (alias: dl)",
        "split"          => "split a map database into one directory per room (alias: git)",
        "build"          => "build a map database from a split map (alias: b)",
        "validate"       => "validate a map database or a split map (alias: v)",
        "validate-files" => "validate the rooms some changed files belong to (alias: vf)",
        "check"          => "check that a split map is in canonical form",
        "roundtrip"      => "check that splitting a map and building it back is lossless"
      }.freeze
      ALIASES = { "git" => "split", "v" => "validate", "vf" => "validate-files", "dl" => "download", "b" => "build" }.freeze

      # Raised for bad arguments.
      class UsageError < Error; end

      def self.start(argv = ARGV, out: $stdout, err: $stderr)
        new(out: out, err: err).run(argv.dup)
      end

      def initialize(out: $stdout, err: $stderr)
        @out = out
        @err = err
      end

      # @return [Integer] exit status
      def run(argv)
        command = argv.shift
        case command
        when nil, "-h", "--help", "help"
          @out.puts(usage)
          return command.nil? ? 2 : 0
        when "-v", "--version", "version"
          @out.puts(VERSION)
          return 0
        end
        name = ALIASES.fetch(command, command)
        raise UsageError, "unknown command #{command.inspect}\n\n#{usage}" unless COMMANDS.key?(name)

        send("cmd_#{name.tr("-", "_")}", argv)
      rescue UsageError, OptionParser::ParseError => e
        @err.puts("cartographer: #{e.message}")
        2
      rescue Error => e
        @err.puts("cartographer: #{e.message}")
        1
      rescue SystemCallError => e
        # An OS error (an output directory that doesn't exist, an unreadable
        # file) is one line, not a backtrace. CARTOGRAPHER_DEBUG=1 shows it.
        @err.puts("cartographer: #{e.message}")
        @err.puts(e.full_message(highlight: false)) if ENV["CARTOGRAPHER_DEBUG"]
        1
      end

      private

      def usage
        width = COMMANDS.keys.map(&:size).max
        lines = COMMANDS.map { |name, desc| "  #{name.ljust(width)}  #{desc}" }
        <<~TEXT
        Usage: cartographer <command> [options]

        Commands:
        #{lines.join("\n")}

        Run `cartographer <command> --help` for a command's options.
      TEXT
      end

      def parser(banner, opts)
        OptionParser.new do |o|
          o.banner = "Usage: cartographer #{banner}"
          o.on("--game GAME", "gs or dr (default gs)") do |v|
            opts[:game] = Game.fetch(v)
          rescue ArgumentError
            raise OptionParser::InvalidArgument, v
          end
          o.on("--dr", "same as --game dr") { opts[:game] = Game::DR }
          yield o if block_given?
          o.on("-h", "--help", "show this help") do
            @out.puts(o)
            throw :help
          end
        end
      end

      def parse(argv, banner)
        opts = { game: Game::GS }
        op = parser(banner, opts) { |o| yield o, opts if block_given? }
        helped = true
        catch(:help) do
          op.parse!(argv)
          helped = false
        end
        helped ? nil : opts
      end

      def require_opt(opts, key, flag)
        raise UsageError, "#{flag} is required" if opts[key].nil?

        opts[key]
      end

      def cmd_download(argv)
        opts = parse(argv, "download [--dr] [-o FILE] [--url URL]") do |o, h|
          o.on("-o", "--output FILE", "where to write it (default mapdb-<game>.json)") { |v| h[:output] = v }
          o.on("--url URL", "download from this URL instead") { |v| h[:url] = v }
        end
        return 0 unless opts

        url = opts[:url] || Game::DOWNLOAD_URLS.fetch(opts[:game])
        path = opts[:output] || "mapdb-#{opts[:game]}.json"
        result = Download.fetch(url, path)
        @out.puts("downloaded #{result[:rooms]} rooms (#{(result[:bytes] / 1_048_576.0).round(2)} MB) to #{path}")
        0
      end

      def cmd_split(argv)
        opts = parse(argv, "split -i MAPDB -o DIR [--no-prune]") do |o, h|
          h[:prune] = true
          o.on("-i", "--input FILE", "map database to split") { |v| h[:input] = v }
          o.on("-o", "--output DIR", "directory to write rooms/ into") { |v| h[:output] = v }
          o.on("--[no-]prune", "delete rooms and files the map no longer has (default on)") { |v| h[:prune] = v }
        end
        return 0 unless opts

        rooms = Mapdb.read(input_file!(require_opt(opts, :input, "--input")))
        root = require_opt(opts, :output, "--output")
        # Splitting an empty map prunes every room from the tree.
        raise Error, "#{opts[:input]} has no rooms; nothing was written" if rooms.empty?

        bad = rooms.filter_map do |room|
          Tree.files(room)
          nil
        rescue Room::UnknownKeyError, StringProc::UnsafeKeyError => e
          e.message
        end
        unless bad.empty?
          @err.puts(bad.first(50))
          raise Error, "#{bad.size} room(s) can't be split; nothing was written"
        end

        stats = Tree.write(rooms, root, prune: opts[:prune])
        @out.puts("split #{rooms.size} rooms into #{root}: " + stats.map { |k, v| "#{k}=#{v}" }.join(" "))
        0
      end

      def cmd_build(argv)
        opts = parse(argv, "build -i DIR -o FILE  |  build --userland -i DIR -o DIR") do |o, h|
          o.on("-i", "--input DIR", "split map to build from") { |v| h[:input] = v }
          o.on("-o", "--output PATH", "map file to write (with --userland: a directory)") { |v| h[:output] = v }
          o.on("--userland", "write mapdb.json with Cartographer.evaluate_script references plus stringprocs/") { h[:userland] = true }
          o.on("-s", "--source FILE", "ignored; accepted for compatibility with the TypeScript cartographer") { nil }
        end
        return 0 unless opts

        root = split_map!(require_opt(opts, :input, "--input"))
        output = require_opt(opts, :output, "--output")
        if opts[:userland]
          result = Build.userland(root, output)
          @out.puts("built #{result[:rooms]} rooms and #{result[:stringprocs]} StringProcs into #{output}")
        else
          json = Build.native(root)
          File.binwrite(output, json)
          @out.puts("built #{output} (#{(json.bytesize / 1_048_576.0).round(2)} MB)")
        end
        0
      rescue Build::Failed => e
        @err.puts(e.errors.map(&:message))
        raise Error, "#{e.errors.size} room(s) could not be read; nothing was written"
      end

      def cmd_validate(argv)
        opts = parse(argv, "validate -i MAPDB|DIR [--strict] [--json]") do |o, h|
          o.on("-i", "--input PATH", "map database file, or a split map's directory") { |v| h[:input] = v }
          o.on("--strict", "report map checks as errors, not warnings") { h[:strict] = true }
          o.on("--json", "print the result as JSON") { h[:json] = true }
        end
        return 0 unless opts

        input = require_opt(opts, :input, "--input")
        read_errors = []
        rooms = if File.directory?(input)
                  rooms, read_errors = Tree.read(split_map!(input))
                  rooms
                else
                  Mapdb.read(input_file!(input))
                end
        issues = Validator.new(rooms, game: opts[:game]).issues(strict: opts[:strict])
        errors = issues.select(&:error?)
        # A missing or moved tree, or a truncated download, must not pass.
        read_errors = [Tree::ReadError.new(input, "the map has no rooms")] if rooms.empty? && read_errors.empty?
        warnings = issues.reject(&:error?)

        if opts[:json]
          @out.puts(JSON.pretty_generate(
                      rooms: rooms.size,
                      errors: read_errors.map { |e| { file: e.path, message: e.message } } + errors.map(&:to_h),
                      warnings: warnings.map(&:to_h)
                    ))
        else
          read_errors.each { |e| @out.puts(e.message) }
          errors.each { |i| @out.puts(i) }
          summary = warnings.group_by(&:check).map { |check, list| "#{check}=#{list.size}" }.join(" ")
          @out.puts("validated #{rooms.size} rooms: #{read_errors.size + errors.size} errors, #{warnings.size} warnings#{" (#{summary})" unless summary.empty?}")
        end
        read_errors.empty? && errors.empty? ? 0 : 1
      end

      # Validates the rooms that changed files belong to, the check a map pull
      # request gets. Rooms the change adds or edits must pass every check,
      # including canonical form; rooms that still lead to a room the change
      # deletes fail with a dangling wayto. With --base (the same split map
      # before the change), problems those rooms already had there don't
      # count, so a mapper isn't blocked by debt they didn't create.
      # The JSON output keeps the TypeScript cartographer's shape
      # ({validFiles, errors: [{file, id, title, error}], files}) so existing
      # PR comment scripts keep working; validFiles counts changed rooms.
      def cmd_validate_files(argv)
        opts = parse(argv, "validate-files [--dr] [--base DIR] [--json] [--files-from LIST] FILE...") do |o, h|
          o.on("--base DIR", "the split map before the change; only new problems count") { |v| h[:base] = v }
          o.on("--files-from LIST", "also read paths from LIST, NUL- or newline-separated ('-': stdin)") { |v| h[:files_from] = v }
          o.on("--json", "print the result as JSON") { h[:json] = true }
        end
        return 0 unless opts

        files = argv + read_file_list(opts[:files_from])
        raise UsageError, "no files given" if files.empty?
        by_root = Hash.new { |h, k| h[k] = {} }
        display_root = {}
        errors = []
        files.each do |file|
          root, id = locate(file)
          if root
            (by_root[File.expand_path(root)][id] ||= []) << file
            display_root[File.expand_path(root)] ||= root
          else
            errors << { file: file, error: "not inside a split map (expected <root>/rooms/<id>/...)" }
          end
        end
        raise UsageError, "--base needs every file to be in one split map" if opts[:base] && by_root.size > 1

        split_map!(opts[:base], "--base #{opts[:base]}") if opts[:base]

        valid = 0
        by_root.each do |root, rooms_files|
          valid += validate_changed_rooms(display_root.fetch(root), rooms_files, opts, errors)
        end

        result = { validFiles: valid, errors: errors, files: files }
        if opts[:json]
          @out.puts(JSON.pretty_generate(result))
        else
          errors.each { |e| @out.puts("#{e[:file]}: #{e[:error]}") }
          @out.puts("validated #{files.size} files: #{errors.size} errors")
        end
        errors.empty? ? 0 : 1
      end

      # @return [String] dir, a split map's root
      # @raise [UsageError] unless dir exists and holds a rooms/ directory
      def split_map!(dir, what = dir)
        raise UsageError, "#{what}: no such directory" unless File.directory?(dir)
        raise UsageError, "#{what} is not a split map (no #{Tree::ROOMS_DIR}/ directory)" unless File.directory?(File.join(dir, Tree::ROOMS_DIR))

        dir
      end

      # @return [String] path
      # @raise [UsageError] for a missing path or a directory. Anything else
      #   that exists is read, so a pipe (`-i /dev/stdin`, `-i <(...)`) works;
      #   one that can't be read fails later, as an OS error.
      def input_file!(path)
        raise UsageError, "#{path}: no such file" unless File.exist?(path)
        raise UsageError, "#{path} is not a file" if File.directory?(path)

        path
      end

      # Whether anything is at path, counting a dangling symlink.
      def entry?(path)
        File.exist?(path) || File.symlink?(path)
      end

      # Paths from a --files-from list: NUL-separated when the list holds a
      # NUL (git diff -z), else one per line. Empty entries are skipped.
      def read_file_list(path)
        return [] unless path

        text = path == "-" ? $stdin.read : File.read(path)
        text.include?("\0") ? text.split("\0").reject(&:empty?) : text.lines(chomp: true).reject(&:empty?)
      rescue SystemCallError => e
        raise UsageError, "can't read --files-from #{path}: #{e.message}"
      end

      # @return [Integer] how many of the changed rooms passed
      def validate_changed_rooms(root, rooms_files, opts, errors)
        head, read_errors = Tree.read(root)
        # A change that removes the whole tree leaves nothing to lead to a
        # deleted room, so the dangling-wayto check can't catch it.
        if head.empty? && read_errors.empty?
          errors << { file: display_path(root, Tree::ROOMS_DIR), error: "the split map has no rooms left" }
          return 0
        end
        unreadable = read_errors.to_h { |e| [locate(e.path)&.last, e] }
        base = (Tree.read(opts[:base]).first if opts[:base])
        changed = rooms_files.keys - unreadable.keys
        by_id = head.to_h { |room| [room["id"], room] }
        file_for = lambda do |id|
          rooms_files[id]&.find { |f| f.end_with?(Tree::ROOM_FILE) } || rooms_files[id]&.first ||
            display_path(root, Tree.room_path(id))
        end
        failed = {}
        report = lambda do |id, message, blame: id, file: nil|
          failed[blame] = true
          errors << { file: file || file_for.call(id), id: id, title: Array(by_id.dig(id, "title")).first, error: message }.compact
        end

        rooms_files.each_key do |id|
          next unless (e = unreadable[id])

          report.call(id, e.message.delete_prefix("#{e.path}: "), file: e.path)
        end
        Validator.introduced(head: head, base: base, changed: changed, game: opts[:game]).select(&:error?).each do |issue|
          if rooms_files.key?(issue.id)
            report.call(issue.id, issue.message)
          else
            report.call(issue.id, "#{issue.message} (deleted by this change)", blame: Integer(issue.detail, 10))
          end
        end
        # A room counts as deleted only when its whole directory is gone. One
        # that lost room.json but kept other files, or was replaced by a
        # symlink (even a dangling one), is checked, so the leftover is
        # reported instead of merging.
        checker = Checker.new(root)
        changed.select { |id| by_id.key?(id) || entry?(File.join(root, Tree::ROOMS_DIR, id.to_s)) }.each do |id|
          checker.problems(ids: [id]).each { |problem| report.call(id, problem.message, file: display_path(root, problem.path)) }
        end
        rooms_files.keys.count { |id| !failed[id] }
      end

      def cmd_check(argv)
        opts = parse(argv, "check DIR [--fix] [--json]") do |o, h|
          o.on("--fix", "rewrite rooms that aren't canonical") { h[:fix] = true }
          o.on("--json", "print the result as JSON") { h[:json] = true }
        end
        return 0 unless opts
        raise UsageError, "give exactly one directory" unless argv.size == 1

        checker = Checker.new(split_map!(argv.first))
        problems = checker.problems(fix: opts[:fix])
        # Some problems can't be fixed (an unreadable room, an unknown key, a
        # symlink), so after fixing, check again and fail on what is left.
        remaining = opts[:fix] && !problems.empty? ? checker.problems : problems
        if opts[:json]
          @out.puts(JSON.pretty_generate(problems: remaining.map(&:to_h), fixed: opts[:fix] ? problems.size - remaining.size : 0))
        else
          remaining.each { |p| @out.puts(p) }
          @out.puts("fixed #{problems.size - remaining.size} problem(s)") if opts[:fix] && remaining.size < problems.size
          @out.puts(remaining.empty? ? "all rooms are canonical" : "#{remaining.size} problem(s) remain")
        end
        remaining.empty? ? 0 : 1
      end

      def cmd_roundtrip(argv)
        opts = parse(argv, "roundtrip -i MAPDB") do |o, h|
          o.on("-i", "--input FILE", "map database to split and build back") { |v| h[:input] = v }
        end
        return 0 unless opts

        path = input_file!(require_opt(opts, :input, "--input"))
        original = File.binread(path).force_encoding(Encoding::UTF_8)
        rooms = Mapdb.parse(original)
        raise Error, "#{path} has no rooms" if rooms.empty?

        rebuilt = Dir.mktmpdir("cartographer") do |dir|
          Tree.write(rooms, dir)
          Build.native(dir)
        end
        if rebuilt == original
          @out.puts("#{path}: #{rooms.size} rooms round-trip byte for byte")
          return 0
        end

        at = (0...[rebuilt.size, original.size].min).find { |i| rebuilt[i] != original[i] } || [rebuilt.size, original.size].min
        @out.puts("#{path}: the rebuilt map differs from the original at character #{at}")
        @out.puts("  original: #{original[[at - 60, 0].max, 120].inspect}")
        @out.puts("  rebuilt:  #{rebuilt[[at - 60, 0].max, 120].inspect}")
        1
      end

      # @return [Array(String, Integer), nil] the split map's root and the room id
      #   a changed file belongs to
      # The split map a changed file belongs to, as the caller wrote it (so
      # messages keep their relative paths), and the room id.
      # @return [Array(String, Integer), nil]
      def locate(file)
        parts = file.split("/")
        idx = parts.rindex(Tree::ROOMS_DIR)
        return nil unless idx && parts[idx + 1]&.match?(Tree::ID_DIR)

        root = parts[0...idx].join("/")
        root = "/" if root.empty? && file.start_with?("/")
        [root.empty? ? "." : root, parts[idx + 1].to_i]
      end

      # Joins a root as the caller wrote it with a path inside the map.
      def display_path(root, rel)
        root == "." ? rel : File.join(root, rel)
      end
    end
  end
end
