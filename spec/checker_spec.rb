# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::Checker do
  subject(:checker) { described_class.new(tmpdir) }

  let(:proc_room) { room(3, wayto: { "4" => ";e move 'go gate'" }, timeto: { "4" => 0.2 }) }

  before { Elanthia::Cartographer::Tree.write([proc_room, room(1)], tmpdir) }

  def problems(**kw) = checker.problems(**kw).map(&:to_s)

  it "finds nothing wrong with a freshly split map" do
    expect(problems).to be_empty
  end

  it "flags a room.json with different formatting" do
    File.write(File.join(tmpdir, "rooms/1/room.json"), JSON.generate(room(1)))
    expect(problems).to eq(["rooms/1/room.json: not in canonical form"])
  end

  it "flags a StringProc file with CRLF line endings" do
    File.write(File.join(tmpdir, "rooms/3/wayto/stringproc-4.rb"), "move 'go gate'\r\n")
    expect(problems).to eq(["rooms/3/wayto/stringproc-4.rb: not in canonical form"])
  end

  it "flags a file nothing refers to" do
    File.write(File.join(tmpdir, "rooms/3/wayto/stringproc-9.rb"), "x\n")
    expect(problems).to eq(["rooms/3/wayto/stringproc-9.rb: unexpected file: no wayto or timeto refers to it"])
  end

  it "flags the TypeScript cartographer's checksum wrapper" do
    path = File.join(tmpdir, "rooms/1/room.json")
    File.write(path, JSON.pretty_generate("checksum" => "x", "room" => room(1)))
    expect(problems).to eq(["rooms/1/room.json: not in canonical form"])
  end

  it "flags a directory that isn't a room id" do
    FileUtils.mkdir_p(File.join(tmpdir, "rooms/abc"))
    expect(problems).to eq(["rooms/abc: not a room directory (expected rooms/<id>)"])
  end

  it "reports a room it can't read" do
    File.write(File.join(tmpdir, "rooms/1/room.json"), "{")
    expect(problems.first).to start_with("rooms/1/room.json: not valid JSON")
  end

  it "reports unknown keys" do
    File.write(File.join(tmpdir, "rooms/1/room.json"), JSON.pretty_generate(room(1, color: "red")))
    expect(problems).to eq(["rooms/1/room.json: room 1: unknown keys color"])
  end

  it "reports dangling symlinks under rooms/" do
    nowhere = File.join(tmpdir, "nowhere")
    FileUtils.rm_rf(File.join(tmpdir, "rooms/3"))
    File.symlink(nowhere, File.join(tmpdir, "rooms/3"))
    File.symlink(nowhere, File.join(tmpdir, "rooms/notaroom"))
    expect(problems).to include("rooms/3: is a symlink; a map may not contain symlinks",
                                "rooms/notaroom: is a symlink; a map may not contain symlinks")
  end

  it "reports a dangling symlink inside a room directory" do
    FileUtils.mkdir_p(File.join(tmpdir, "rooms/3/wayto"))
    File.symlink(File.join(tmpdir, "nowhere"), File.join(tmpdir, "rooms/3/wayto/junk.rb"))
    expect(problems).to include("rooms/3/wayto/junk.rb: is a symlink; a map may not contain symlinks")
  end

  it "reports a StringProc file that is a symlink" do
    outside = File.join(tmpdir, "outside.rb")
    File.write(outside, "move 'go gate'\n")
    path = File.join(tmpdir, "rooms/3/wayto/stringproc-4.rb")
    File.delete(path)
    File.symlink(outside, path)
    expect(problems).to eq(["rooms/3/room.json: wayto[4] refers to rooms/3/wayto/stringproc-4.rb, but rooms/3/wayto/stringproc-4.rb is a symlink; a map may not contain symlinks"])
  end

  it "fixes what it can and is clean afterwards" do
    File.write(File.join(tmpdir, "rooms/1/room.json"), JSON.generate(room(1)))
    File.write(File.join(tmpdir, "rooms/3/wayto/stringproc-9.rb"), "x\n")
    expect(checker.problems(fix: true).size).to eq(2)
    expect(problems).to be_empty
  end

  it "checks only the rooms asked for, and treats a deleted room as nothing to check" do
    File.write(File.join(tmpdir, "rooms/1/room.json"), JSON.generate(room(1)))
    expect(problems(ids: [3, 99])).to be_empty
  end
end
