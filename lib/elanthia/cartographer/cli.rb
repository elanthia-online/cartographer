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
        "download"       => "fetch a game's current map database",
        "split"          => "split a map database into one directory per room (alias: git)",
        "build"          => "build a map database from a split map",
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
          o.on("--game GAME", "gs or dr (default gs)") { |v| opts[:game] = Game.fetch(v) }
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

        rooms = Mapdb.read(require_opt(opts, :input, "--input"))
        root = require_opt(opts, :output, "--output")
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

        root = require_opt(opts, :input, "--input")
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
                  rooms, read_errors = Tree.read(input)
                  rooms
                else
                  Mapdb.read(input)
                end
        issues = Validator.new(rooms, game: opts[:game]).issues(strict: opts[:strict])
        errors = issues.select(&:error?)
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

      # Validates the rooms that changed files belong to. Room checks and map
      # checks are both errors for these rooms (map checks across the whole map
      # are only warnings; see Validator), and canonical form is checked too.
      # The JSON output keeps the TypeScript cartographer's shape
      # ({validFiles, errors: [{file, id, title, error}], files}) so existing
      # PR comment scripts keep working.
      def cmd_validate_files(argv)
        opts = parse(argv, "validate-files [--dr] [--json] FILE...") do |o, h|
          o.on("--json", "print the result as JSON") { h[:json] = true }
        end
        return 0 unless opts
        raise UsageError, "no files given" if argv.empty?

        files = argv
        by_root = Hash.new { |h, k| h[k] = {} }
        errors = []
        files.each do |file|
          root, id = locate(file)
          if root
            (by_root[root][id] ||= []) << file
          else
            errors << { file: file, error: "not inside a split map (expected <root>/rooms/<id>/...)" }
          end
        end

        valid = 0
        by_root.each do |root, rooms_files|
          rooms, = Tree.read(root)
          by_id = rooms.to_h { |room| [room["id"], room] }
          validator = Validator.new(rooms, game: opts[:game])
          checker = Checker.new(root)
          rooms_files.each do |id, changed|
            file = changed.find { |f| f.end_with?(Tree::ROOM_FILE) } || changed.first
            room_errors = []
            if by_id[id]
              room_errors.concat(validator.issues(ids: [id], strict: true).select(&:error?).map(&:message))
              room_errors.concat(checker.problems(ids: [id]).map(&:to_s))
            elsif File.exist?(File.join(root, Tree::ROOMS_DIR, id.to_s))
              begin
                Tree.read_room(root, id)
              rescue Tree::ReadError => e
                room_errors << e.message
              end
            else
              # The change deleted this room; whatever led to it is checked as a
              # dangling wayto on the rooms that still exist.
              valid += 1
              next
            end
            if room_errors.empty?
              valid += 1
            else
              title = Array(by_id.dig(id, "title")).first
              room_errors.each { |message| errors << { file: file, id: id, title: title, error: message }.compact }
            end
          end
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

      def cmd_check(argv)
        opts = parse(argv, "check DIR [--fix] [--json]") do |o, h|
          o.on("--fix", "rewrite rooms that aren't canonical") { h[:fix] = true }
          o.on("--json", "print the result as JSON") { h[:json] = true }
        end
        return 0 unless opts
        raise UsageError, "give exactly one directory" unless argv.size == 1

        problems = Checker.new(argv.first).problems(fix: opts[:fix])
        if opts[:json]
          @out.puts(JSON.pretty_generate(problems: problems.map(&:to_h), fixed: opts[:fix] ? true : false))
        else
          problems.each { |p| @out.puts(p) }
          verb = opts[:fix] ? "fixed" : "found"
          @out.puts(problems.empty? ? "all rooms are canonical" : "#{verb} #{problems.size} problem(s)")
        end
        problems.empty? || opts[:fix] ? 0 : 1
      end

      def cmd_roundtrip(argv)
        opts = parse(argv, "roundtrip -i MAPDB") do |o, h|
          o.on("-i", "--input FILE", "map database to split and build back") { |v| h[:input] = v }
        end
        return 0 unless opts

        path = require_opt(opts, :input, "--input")
        original = File.binread(path).force_encoding(Encoding::UTF_8)
        rooms = Mapdb.parse(original)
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
      def locate(file)
        parts = File.expand_path(file).split("/")
        idx = parts.rindex(Tree::ROOMS_DIR)
        return nil unless idx && parts[idx + 1]&.match?(Tree::ID_DIR)

        root = parts[0...idx].join("/")
        [root.empty? ? "/" : root, parts[idx + 1].to_i]
      end
    end
  end
end
