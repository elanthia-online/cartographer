# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::Build do
  let(:raw) { File.read(fixture("gs-sample.json")) }

  before { Elanthia::Cartographer::Tree.write(Elanthia::Cartographer::Mapdb.parse(raw), tmpdir) }

  it "builds Lich's native format, identical to the database it was split from" do
    expect(described_class.native(tmpdir)).to eq(raw)
  end

  it "builds the userland format with evaluate_script references and the code beside it" do
    out = File.join(tmpdir, "out")
    result = described_class.userland(tmpdir, out)
    rooms = Elanthia::Cartographer::Mapdb.read(File.join(out, "mapdb.json"))
    original = Elanthia::Cartographer::Mapdb.parse(raw).to_h { |r| [r["id"], r] }

    expect(result[:rooms]).to eq(original.size)
    ref = rooms.find { |r| r["id"] == 0 }["wayto"]["1"]
    expect(ref).to eq(";e Cartographer.evaluate_script('wayto/room-0-to-1.rb')")
    expect(File.read(File.join(out, "stringprocs/wayto/room-0-to-1.rb"))).to eq(original[0]["wayto"]["1"].delete_prefix(";e "))
    expect(Dir.exist?(File.join(out, "stringprocs/timeto"))).to be(true)
  end

  it "refuses a hostile StringProc key in the userland build" do
    allow(Elanthia::Cartographer::Tree).to receive(:read).and_return([[room(1, wayto: { "../../x" => ";e y" })], []])
    expect { described_class.userland(tmpdir, File.join(tmpdir, "ul")) }
      .to raise_error(Elanthia::Cartographer::StringProc::UnsafeKeyError)
    expect(Dir.exist?(File.join(tmpdir, "ul"))).to be(false)
  end

  it "refuses to build a map with no rooms" do
    empty = File.join(tmpdir, "empty")
    FileUtils.mkdir_p(File.join(empty, "rooms"))
    [empty, File.join(tmpdir, "missing")].each do |root|
      expect { described_class.native(root) }.to raise_error(described_class::NoRooms, /has no rooms/)
      expect { described_class.userland(root, File.join(tmpdir, "ul")) }.to raise_error(described_class::NoRooms)
    end
    expect(File.exist?(File.join(tmpdir, "ul"))).to be(false)
  end

  it "refuses to build from a map with unreadable rooms" do
    File.write(File.join(tmpdir, "rooms/0/room.json"), "{")
    expect { described_class.native(tmpdir) }.to raise_error(described_class::Failed, /1 room\(s\) could not be read/)
  end
end
