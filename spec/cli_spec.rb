# frozen_string_literal: true

require "stringio"

RSpec.describe Elanthia::Cartographer::CLI do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }

  def run(*argv) = described_class.start(argv, out: out, err: err)

  let(:split) { File.join(tmpdir, "split") }

  def split_sample(name = "gs-sample.json")
    expect(run("split", "-i", fixture(name), "-o", split)).to eq(0)
    out.truncate(0)
    out.rewind
  end

  it "prints usage and exits 2 with no command" do
    expect(run).to eq(2)
    expect(out.string).to include("Usage: cartographer <command>")
  end

  it "exits 2 for an unknown command" do
    expect(run("frobnicate")).to eq(2)
    expect(err.string).to include('unknown command "frobnicate"')
  end

  it "prints its version" do
    expect(run("--version")).to eq(0)
    expect(out.string.strip).to eq(Elanthia::Cartographer::VERSION)
  end

  it "exits 2 when a required option is missing" do
    expect(run("split", "-i", fixture("gs-sample.json"))).to eq(2)
    expect(err.string).to include("--output is required")
  end

  it "accepts a game name in any case" do
    expect(run("validate", "--game", "GS", "-i", fixture("gs-sample.json"))).to eq(0)
    expect(run("validate", "--game", "DR", "-i", fixture("dr-sample.json"))).to eq(0)
  end

  it "exits 2 for an unknown game" do
    expect(run("validate", "--game", "xx", "-i", fixture("gs-sample.json"))).to eq(2)
    expect(err.string).to include("invalid argument: --game xx")
  end

  it "prints a command's help" do
    expect(run("build", "--help")).to eq(0)
    expect(out.string).to include("--userland")
  end

  it "splits and builds back the identical file, keeping the TypeScript `git` alias" do
    expect(run("git", "-i", fixture("gs-sample.json"), "-o", split)).to eq(0)
    built = File.join(tmpdir, "built.json")
    expect(run("build", "-i", split, "-o", built)).to eq(0)
    expect(File.read(built)).to eq(File.read(fixture("gs-sample.json")))
  end

  it "refuses to split a map with keys Lich doesn't know, writing nothing" do
    bad = File.join(tmpdir, "bad.json")
    File.write(bad, JSON.generate([{ "id" => 1, "wayto" => {}, "timeto" => {}, "color" => "red" }]))
    expect(run("split", "-i", bad, "-o", split)).to eq(1)
    expect(Dir.exist?(split)).to be(false)
  end

  it "refuses to split a map with a StringProc key that isn't a room id, writing nothing" do
    bad = File.join(tmpdir, "bad.json")
    File.write(bad, JSON.generate([{ "id" => 1, "wayto" => { "../x" => ";e y" }, "timeto" => {} }]))
    expect(run("split", "-i", bad, "-o", split)).to eq(1)
    expect(err.string).to include("can't be split")
    expect(Dir.exist?(split)).to be(false)
  end

  it "builds the userland format" do
    split_sample
    expect(run("build", "--userland", "-i", split, "-o", File.join(tmpdir, "ul"))).to eq(0)
    expect(File.exist?(File.join(tmpdir, "ul/mapdb.json"))).to be(true)
  end

  it "fails a build from a map with unreadable rooms" do
    split_sample
    File.write(File.join(split, "rooms/0/room.json"), "{")
    expect(run("build", "-i", split, "-o", File.join(tmpdir, "x.json"))).to eq(1)
    expect(File.exist?(File.join(tmpdir, "x.json"))).to be(false)
  end

  describe "missing or empty input (#17)" do
    let(:empty) { File.join(tmpdir, "empty").tap { |d| FileUtils.mkdir_p(File.join(d, "rooms")) } }
    let(:missing) { File.join(tmpdir, "missing") }

    before { split_sample }

    it "exits 2 when a split map's directory is missing or has no rooms/" do
      bare = File.join(tmpdir, "bare").tap { |d| FileUtils.mkdir_p(d) }
      [missing, bare].each do |dir|
        expect(run("build", "-i", dir, "-o", File.join(tmpdir, "out.json"))).to eq(2)
        expect(run("build", "--userland", "-i", dir, "-o", File.join(tmpdir, "ul"))).to eq(2)
        expect(run("check", dir)).to eq(2)
        expect(run("validate", "-i", dir)).to eq(2) unless dir == missing
      end
      expect(err.string).to include("#{missing}: no such directory", "#{bare} is not a split map (no rooms/ directory)")
      expect(File.exist?(File.join(tmpdir, "out.json"))).to be(false)
    end

    it "exits 2 for a missing map file" do
      expect(run("validate", "-i", missing)).to eq(2)
      expect(run("split", "-i", missing, "-o", split)).to eq(2)
      expect(run("roundtrip", "-i", missing)).to eq(2)
      expect(err.string).to include("#{missing}: no such file")
    end

    it "fails to build, check or validate a split map with no rooms" do
      expect(run("build", "-i", empty, "-o", File.join(tmpdir, "out.json"))).to eq(1)
      expect(err.string).to include("has no rooms; nothing was written")
      expect(File.exist?(File.join(tmpdir, "out.json"))).to be(false)
      expect(run("validate", "-i", empty)).to eq(1)
      expect(out.string).to include("the map has no rooms")
    end

    it "fails to validate an empty map file" do
      file = File.join(tmpdir, "empty.json").tap { |f| File.write(f, "[]") }
      expect(run("validate", "--json", "-i", file)).to eq(1)
      expect(JSON.parse(out.string)["errors"]).to eq([{ "file" => file, "message" => "#{file}: the map has no rooms" }])
    end

    it "won't split an empty map over an existing tree" do
      file = File.join(tmpdir, "empty.json").tap { |f| File.write(f, "[]") }
      expect(run("split", "-i", file, "-o", split)).to eq(1)
      expect(err.string).to include("has no rooms; nothing was written")
      expect(Dir.children(File.join(split, "rooms"))).not_to be_empty
    end

    it "names a directory given as a map file" do
      expect(run("split", "-i", tmpdir, "-o", split)).to eq(2)
      expect(err.string).to eq("cartographer: #{tmpdir} is not a file\n")
    end

    it "reads a map from a pipe" do
      fifo = File.join(tmpdir, "map.fifo")
      File.mkfifo(fifo)
      writer = Thread.new { File.write(fifo, File.read(fixture("gs-sample.json"))) }
      expect(run("validate", "-i", fifo)).to eq(0)
      writer.join
      expect(out.string).to include("validated 9 rooms: 0 errors")
    end

    it "fails roundtrip on an empty map, naming the input" do
      file = File.join(tmpdir, "empty.json").tap { |f| File.write(f, "[]") }
      expect(run("roundtrip", "-i", file)).to eq(1)
      expect(err.string).to eq("cartographer: #{file} has no rooms\n")
    end

    it "reports an OS error as one line, without a backtrace" do
      expect(run("build", "-i", split, "-o", File.join(tmpdir, "missing/dir/out.json"))).to eq(1)
      expect(err.string.lines.size).to eq(1)
      expect(err.string).to start_with("cartographer: No such file or directory")
    end

    it "fails validate-files when the change removes every room" do
      FileUtils.rm_rf(File.join(split, "rooms"))
      expect(run("validate-files", File.join(split, "rooms/750/room.json"))).to eq(1)
      expect(out.string).to include("#{split}/rooms: the split map has no rooms left")
    end

    it "exits 2 for a --base that isn't a split map" do
      expect(run("validate-files", "--base", missing, File.join(split, "rooms/750/room.json"))).to eq(2)
      expect(err.string).to include("--base #{missing}: no such directory")
    end
  end

  describe "roundtrip" do
    it "passes for a real database" do
      expect(run("roundtrip", "-i", fixture("dr-sample.json"))).to eq(0)
    end

    it "fails and shows where for a file that isn't canonical" do
      compact = File.join(tmpdir, "compact.json")
      File.write(compact, JSON.generate(JSON.parse(File.read(fixture("dr-sample.json")))))
      expect(run("roundtrip", "-i", compact)).to eq(1)
      expect(out.string).to include("differs from the original at character 2")
    end
  end

  describe "validate" do
    it "accepts a real map file with warnings only" do
      expect(run("validate", "--dr", "-i", fixture("dr-sample.json"))).to eq(0)
      expect(out.string).to match(/validated 4 rooms: 0 errors, \d+ warnings/)
    end

    it "fails in strict mode on the same map" do
      expect(run("validate", "--dr", "--strict", "-i", fixture("dr-sample.json"))).to eq(1)
    end

    it "validates a split map and reports rooms it can't read" do
      split_sample
      File.write(File.join(split, "rooms/0/room.json"), "{")
      expect(run("validate", "--json", "-i", split)).to eq(1)
      result = JSON.parse(out.string)
      expect(result["errors"].first["message"]).to include("rooms/0/room.json: not valid JSON")
    end
  end

  describe "validate-files" do
    before { split_sample }

    it "passes the files of a valid, canonical room in the TypeScript JSON shape" do
      own = File.join(tmpdir, "own")
      Elanthia::Cartographer::Tree.write([room(1, wayto: { "2" => ";e move 'north'" }, timeto: { "2" => 0.2 }),
                                          room(2, wayto: { "1" => "south" }, timeto: { "1" => 0.2 })], own)
      files = [File.join(own, "rooms/1/room.json"), File.join(own, "rooms/1/wayto/stringproc-2.rb")]
      expect(run("validate-files", "--json", *files)).to eq(0)
      expect(JSON.parse(out.string)).to eq("validFiles" => 1, "errors" => [], "files" => files)
    end

    it "reports map-check errors and non-canonical files for the changed room" do
      path = File.join(split, "rooms/750/room.json")
      data = JSON.parse(File.read(path))
      data["wayto"] = { "99999" => "north" }
      File.write(path, JSON.generate(data))
      expect(run("validate-files", "--json", path)).to eq(1)
      errors = JSON.parse(out.string)["errors"]
      expect(errors.map { |e| e["error"] }).to include(
        "wayto leads to missing room 99999",
        "wayto to 99999 has no timeto",
        "not in canonical form"
      )
      expect(errors.first).to include("file" => path, "id" => 750)
    end

    it "fails deleting a room that another room still leads to" do
      own = File.join(tmpdir, "own")
      Elanthia::Cartographer::Tree.write([room(4, wayto: { "5" => "go arch" }, timeto: { "5" => 0.2 }),
                                          room(5, wayto: { "4" => "out" }, timeto: { "4" => 0.2 })], own)
      FileUtils.rm_rf(File.join(own, "rooms/5"))
      expect(run("validate-files", "--json", File.join(own, "rooms/5/room.json"))).to eq(1)
      result = JSON.parse(out.string)
      expect(result["validFiles"]).to eq(0)
      expect(result["errors"]).to eq([{ "file" => File.join(own, "rooms/4/room.json"), "id" => 4,
                                        "error" => "wayto leads to missing room 5 (deleted by this change)" }])
    end

    it "with --base, passes an edit to a room that already had a problem" do
      base = File.join(tmpdir, "base")
      head = File.join(tmpdir, "head")
      rooms = [room(4, wayto: { "5" => "go arch", "6" => "north" }, timeto: { "5" => 0.2 }),
               room(5, wayto: { "4" => "out" }, timeto: { "4" => 0.2 }), room(6, wayto: { "4" => "s" }, timeto: { "4" => 0.2 })]
      Elanthia::Cartographer::Tree.write(rooms, base)
      Elanthia::Cartographer::Tree.write(rooms.map { |r| r["id"] == 4 ? r.merge("title" => ["Arch"]) : r }, head)
      changed = File.join(head, "rooms/4/room.json")
      expect(run("validate-files", changed)).to eq(1)
      expect(out.string).to include("wayto to 6 has no timeto")
      out.truncate(0)
      out.rewind
      expect(run("validate-files", "--base", base, changed)).to eq(0)
    end

    it "reads paths from a NUL- or newline-separated --files-from list" do
      files = [File.join(split, "rooms/0/room.json"), File.join(split, "rooms/0/wayto/stringproc-1.rb")]
      nul = File.join(tmpdir, "list.z")
      File.write(nul, files.join("\0") + "\0")
      lines = File.join(tmpdir, "list.txt")
      File.write(lines, files.join("\n") + "\n")
      [nul, lines].each do |list|
        out.truncate(0)
        out.rewind
        run("validate-files", "--json", "--files-from", list)
        expect(JSON.parse(out.string)["files"]).to eq(files)
      end
    end

    it "fails cleanly on an unreadable --files-from list" do
      expect(run("validate-files", "--files-from", File.join(tmpdir, "missing"))).to eq(2)
      expect(err.string).to include("can't read --files-from")
    end

    it "reports every path relative to the split map as given, never as an absolute path" do
      Dir.chdir(tmpdir) do
        Elanthia::Cartographer::Tree.write([room(4, wayto: { "5" => "go arch" }, timeto: { "5" => 0.2 }),
                                            room(5, wayto: { "4" => "out" }, timeto: { "4" => 0.2 }),
                                            room(6, wayto: { "4" => ";e x" }, timeto: { "4" => 0.2 })], "rel")
        FileUtils.rm_rf("rel/rooms/5")
        File.write("rel/rooms/6/wayto/stringproc-4.rb", "x\r\n")
        expect(run("validate-files", "--json", "rel/rooms/5/room.json", "rel/rooms/6/wayto/stringproc-4.rb")).to eq(1)
      end
      errors = JSON.parse(out.string)["errors"].map { |e| [e["file"], e["error"]] }
      expect(errors).to contain_exactly(
        ["rel/rooms/4/room.json", "wayto leads to missing room 5 (deleted by this change)"],
        ["rel/rooms/6/wayto/stringproc-4.rb", "not in canonical form"]
      )
    end

    it "fails a room whose room.json is deleted but whose directory is left behind" do
      own = File.join(tmpdir, "own")
      Elanthia::Cartographer::Tree.write([room(5, wayto: { "6" => ";e move 'go arch'" }, timeto: { "6" => 0.2 }),
                                          room(6, wayto: {}, timeto: {})], own)
      FileUtils.rm_f(File.join(own, "rooms/5/room.json"))
      expect(run("validate-files", "--json", File.join(own, "rooms/5/room.json"))).to eq(1)
      result = JSON.parse(out.string)
      expect(result["validFiles"]).to eq(0)
      expect(result["errors"]).to include(include("id" => 5, "error" => "missing; delete the whole rooms/5 directory to delete the room"))
    end

    it "fails a room directory replaced by a dangling symlink" do
      FileUtils.rm_rf(File.join(split, "rooms/750"))
      File.symlink(File.join(tmpdir, "nowhere"), File.join(split, "rooms/750"))
      expect(run("validate-files", File.join(split, "rooms/750/room.json"))).to eq(1)
      expect(out.string).to include("rooms/750: is a symlink; a map may not contain symlinks")
    end

    it "counts a deleted room as valid" do
      FileUtils.rm_rf(File.join(split, "rooms/750"))
      expect(run("validate-files", File.join(split, "rooms/750/room.json"))).to eq(0)
    end

    it "rejects files outside a split map" do
      expect(run("validate-files", "--json", fixture("gs-sample.json"))).to eq(1)
      expect(JSON.parse(out.string)["errors"].first["error"]).to include("not inside a split map")
    end
  end

  describe "check" do
    before { split_sample }

    it "passes a freshly split map" do
      expect(run("check", split)).to eq(0)
      expect(out.string).to include("all rooms are canonical")
    end

    it "fails --fix when a problem can't be fixed" do
      path = File.join(split, "rooms/0/room.json")
      File.write(path, JSON.pretty_generate(JSON.parse(File.read(path)).merge("color" => "red")))
      expect(run("check", "--fix", split)).to eq(1)
      expect(out.string).to include("1 problem(s) remain")
      expect(out.string).not_to include("fixed")
    end

    it "fails on a non-canonical file and fixes it with --fix" do
      path = File.join(split, "rooms/0/room.json")
      File.write(path, JSON.generate(JSON.parse(File.read(path))))
      expect(run("check", split)).to eq(1)
      expect(run("check", "--fix", split)).to eq(0)
      expect(run("check", split)).to eq(0)
    end
  end

  describe "download" do
    it "defaults to the latest mapdb release for each game" do
      urls = Elanthia::Cartographer::Game::DOWNLOAD_URLS
      expect(urls[:gs]).to eq("https://github.com/elanthia-online/mapdb/releases/latest/download/mapdb-gs.json")
      expect(urls[:dr]).to eq("https://github.com/elanthia-online/mapdb/releases/latest/download/mapdb-dr.json")
    end

    it "writes the map only after checking it is one" do
      ok = Net::HTTPOK.new("1.1", "200", "OK")
      allow(ok).to receive(:body).and_return(File.read(fixture("dr-sample.json")))
      allow(Net::HTTP).to receive(:get_response).and_return(ok)
      path = File.join(tmpdir, "dl.json")
      expect(run("download", "--dr", "-o", path)).to eq(0)
      expect(Net::HTTP).to have_received(:get_response).with(URI(Elanthia::Cartographer::Game::DOWNLOAD_URLS[:dr]))
      expect(File.read(path)).to eq(File.read(fixture("dr-sample.json")))
    end

    it "leaves an existing file alone when the response isn't a map" do
      page = Net::HTTPOK.new("1.1", "200", "OK")
      allow(page).to receive(:body).and_return(+"<html>rate limited</html>")
      allow(Net::HTTP).to receive(:get_response).and_return(page)
      path = File.join(tmpdir, "dl.json")
      File.write(path, "old")
      expect(run("download", "-o", path)).to eq(1)
      expect(err.string).to include("is not a map database")
      expect(File.read(path)).to eq("old")
      expect(Dir.children(tmpdir)).to eq(["dl.json"])
    end

    it "follows redirects and reports HTTP errors" do
      redirect = Net::HTTPFound.new("1.1", "302", "Found")
      redirect["location"] = "https://example.test/moved.json"
      missing = Net::HTTPNotFound.new("1.1", "404", "Not Found")
      allow(Net::HTTP).to receive(:get_response).and_return(redirect, missing)
      expect(run("download", "--url", "https://example.test/map.json", "-o", File.join(tmpdir, "x.json"))).to eq(1)
      expect(err.string).to include("https://example.test/moved.json returned 404")
    end
  end
end
