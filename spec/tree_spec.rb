# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::Tree do
  let(:proc_room) do
    room(3, wayto: { "4" => ";e move 'go gate'", "5" => "north" }, timeto: { "4" => ";e 0.2 ", "5" => 0.2 })
  end

  describe ".files" do
    it "moves StringProcs into their own files and leaves plain values inline" do
      files = described_class.files(proc_room)
      expect(files.keys).to contain_exactly("rooms/3/room.json", "rooms/3/wayto/stringproc-4.rb", "rooms/3/timeto/stringproc-4.rb")
      stored = JSON.parse(files["rooms/3/room.json"])
      expect(stored["wayto"]).to eq("4" => "/rooms/3/wayto/stringproc-4.rb", "5" => "north")
      expect(stored["timeto"]).to eq("4" => "/rooms/3/timeto/stringproc-4.rb", "5" => 0.2)
      expect(files["rooms/3/timeto/stringproc-4.rb"]).to eq("0.2 \n")
    end

    it "writes room.json in canonical form with a final newline" do
      expect(described_class.files(room(1))["rooms/1/room.json"]).to eq("#{Elanthia::Cartographer::Room.dump(room(1))}\n")
    end
  end

  %w[gs-sample.json dr-sample.json].each do |name|
    it "splits #{name} and reads it back to the identical database" do
      raw = File.read(fixture(name))
      described_class.write(Elanthia::Cartographer::Mapdb.parse(raw), tmpdir)
      rooms, errors = described_class.read(tmpdir)
      expect(errors).to be_empty
      expect(Elanthia::Cartographer::Mapdb.dump(rooms)).to eq(raw)
    end
  end

  it "never writes outside the root for a hostile StringProc key" do
    hostile = room(1, wayto: { "../../../escape" => ";e x" }, timeto: {})
    expect { described_class.write([hostile], tmpdir) }.to raise_error(Elanthia::Cartographer::StringProc::UnsafeKeyError)
    expect(Dir.glob("#{File.dirname(tmpdir)}/escape*")).to be_empty
  end

  it "refuses a room.json reference built from a hostile key" do
    described_class.write([room(1)], tmpdir)
    File.write(File.join(tmpdir, "rooms/1/room.json"),
               JSON.generate(room(1, wayto: { "../x" => "/rooms/1/wayto/stringproc-../x.rb" })))
    expect { described_class.read_room(tmpdir, 1) }.to raise_error(described_class::ReadError, /not a room id/)
  end

  describe ".write" do
    it "reports creates, then leaves unchanged rooms alone" do
      expect(described_class.write([proc_room, room(1)], tmpdir)).to eq(created: 2, updated: 0, unchanged: 0, deleted: 0)
      expect(described_class.write([proc_room, room(1)], tmpdir)).to eq(created: 0, updated: 0, unchanged: 2, deleted: 0)
    end

    it "deletes rooms the map no longer has" do
      described_class.write([proc_room, room(1)], tmpdir)
      expect(described_class.write([room(1)], tmpdir)).to include(deleted: 1)
      expect(Dir.exist?(File.join(tmpdir, "rooms/3"))).to be(false)
    end

    it "deletes a StringProc file once the edge is no longer a StringProc" do
      described_class.write([proc_room], tmpdir)
      plain = proc_room.merge("wayto" => { "4" => "go gate", "5" => "north" })
      expect(described_class.write([plain], tmpdir)).to include(updated: 1)
      expect(File.exist?(File.join(tmpdir, "rooms/3/wayto/stringproc-4.rb"))).to be(false)
      expect(Dir.exist?(File.join(tmpdir, "rooms/3/wayto"))).to be(false)
    end

    it "keeps rooms it wasn't given when prune is off" do
      described_class.write([proc_room, room(1)], tmpdir)
      described_class.write([room(1)], tmpdir, prune: false)
      expect(described_class.room_ids(tmpdir)).to eq([1, 3])
    end
  end

  describe ".read_room" do
    before { described_class.write([proc_room], tmpdir) }

    let(:room_file) { File.join(tmpdir, "rooms/3/room.json") }

    def rewrite_room
      data = JSON.parse(File.read(room_file))
      yield data
      File.write(room_file, JSON.pretty_generate(data))
    end

    it "refuses a reference to another room's file" do
      rewrite_room { |d| d["wayto"]["4"] = "/rooms/9/wayto/stringproc-4.rb" }
      expect { described_class.read_room(tmpdir, 3) }.to raise_error(described_class::ReadError, /may only refer to its own file/)
    end

    it "reports a missing StringProc file" do
      File.delete(File.join(tmpdir, "rooms/3/wayto/stringproc-4.rb"))
      expect { described_class.read_room(tmpdir, 3) }.to raise_error(described_class::ReadError, /which is missing/)
    end

    it "refuses a room whose id doesn't match its directory" do
      rewrite_room { |d| d["id"] = 30 }
      expect { described_class.read_room(tmpdir, 3) }.to raise_error(described_class::ReadError, /does not match its directory/)
    end

    it "reads the TypeScript cartographer's {checksum, room} wrapper" do
      wrapped = { "checksum" => "abc", "room" => JSON.parse(File.read(room_file)) }
      File.write(room_file, JSON.pretty_generate(wrapped))
      expect(described_class.read_room(tmpdir, 3)).to eq(proc_room)
    end

    it "reports invalid JSON" do
      File.write(room_file, "{")
      expect { described_class.read_room(tmpdir, 3) }.to raise_error(described_class::ReadError, /not valid JSON/)
    end
  end

  describe "unsafe room ids" do
    it "refuses a room id that would name a path outside the map" do
      expect { described_class.files({ "id" => "../../x", "wayto" => {}, "timeto" => {} }) }
        .to raise_error(described_class::UnsafePathError, /not a room id/)
      expect { described_class.write([{ "id" => "../../x", "wayto" => {}, "timeto" => {} }], tmpdir) }
        .to raise_error(described_class::UnsafePathError)
      expect(Dir.glob(File.join(File.dirname(tmpdir), "x"))).to be_empty
    end

    it "refuses a negative id rather than writing a room it can't read back" do
      expect { described_class.files(room(-5)) }.to raise_error(described_class::UnsafePathError)
    end
  end

  describe "symlinks" do
    let(:outside) { File.join(tmpdir, "outside.rb") }
    let(:root) { File.join(tmpdir, "map") }

    before do
      File.write(outside, "secret\n")
      described_class.write([room(3, wayto: { "4" => ";e go" }, timeto: { "4" => 0.2 })], root)
    end

    it "won't read a StringProc file that is a symlink" do
      proc_file = File.join(root, "rooms/3/wayto/stringproc-4.rb")
      File.delete(proc_file)
      File.symlink(outside, proc_file)
      expect { described_class.read_room(root, 3) }
        .to raise_error(described_class::ReadError, %r{rooms/3/wayto/stringproc-4.rb is a symlink})
    end

    it "won't read a room whose directory is a symlink" do
      FileUtils.mv(File.join(root, "rooms/3"), File.join(tmpdir, "elsewhere"))
      File.symlink(File.join(tmpdir, "elsewhere"), File.join(root, "rooms/3"))
      expect { described_class.read_room(root, 3) }.to raise_error(described_class::ReadError, %r{rooms/3 is a symlink})
    end

    it "won't write through a symlink" do
      room_file = File.join(root, "rooms/3/room.json")
      File.delete(room_file)
      File.symlink(outside, room_file)
      expect { described_class.write([room(3, title: ["New"])], root) }.to raise_error(described_class::UnsafePathError, /is a symlink/)
      expect(File.read(outside)).to eq("secret\n")
    end
  end

  it "ignores directories that aren't room ids" do
    described_class.write([room(1)], tmpdir)
    FileUtils.mkdir_p(File.join(tmpdir, "rooms/007"))
    File.write(File.join(tmpdir, "rooms/007/room.json"), "{}")
    expect(described_class.room_ids(tmpdir)).to eq([1])
  end
end
