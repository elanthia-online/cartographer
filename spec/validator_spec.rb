# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::Validator do
  def issues(rooms, game: :gs, **kw)
    described_class.new(rooms, game: game).issues(**kw)
  end

  def errors(...) = issues(...).select(&:error?).map(&:message)

  # Two rooms that lead to each other, so map checks have nothing to say.
  let(:pair) do
    [room(1, wayto: { "2" => "north" }, timeto: { "2" => 0.2 }), room(2, wayto: { "1" => "south" }, timeto: { "1" => 0.2 })]
  end

  it "finds no errors in rooms cut from the real GS and DR databases" do
    expect(errors(Elanthia::Cartographer::Mapdb.read(fixture("gs-sample.json")), game: :gs)).to be_empty
    expect(errors(Elanthia::Cartographer::Mapdb.read(fixture("dr-sample.json")), game: :dr)).to be_empty
  end

  it "accepts a well-formed pair of rooms without warnings" do
    expect(issues(pair)).to be_empty
  end

  describe "room checks (always errors)" do
    it "rejects wrong field types" do
      bad = pair.first.merge("title" => "x", "location" => 3, "image_coords" => [1, 2], "uid" => ["7"], "check_location" => "yes")
      expect(errors([bad, pair.last])).to contain_exactly(
        "title must be an array of strings", "location must be a string or boolean",
        "image_coords must be four numbers", "uid must be an array of integers", "check_location must be a boolean"
      )
    end

    it "rejects unknown climates and terrains" do
      expect(errors([pair.first.merge("climate" => "balmy", "terrain" => "lava"), pair.last]))
        .to contain_exactly('unknown climate "balmy"', 'unknown terrain "lava"')
    end

    it "rejects keys the game doesn't use, including the other game's" do
      expect(errors([pair.first.merge("genie_id" => "3"), pair.last], game: :gs)).to eq(["unknown keys for gs: genie_id"])
      expect(errors([pair.first.merge("genie_id" => "3"), pair.last], game: :dr)).to be_empty
    end

    it "rejects a StringProc that doesn't parse" do
      broken = pair.first.merge("wayto" => { "2" => ";e if true" })
      expect(errors([broken, pair.last])).to include(a_string_matching(/wayto\[2\] StringProc does not parse/))
    end

    it "rejects a timeto string that isn't a StringProc" do
      expect(errors([pair.first.merge("timeto" => { "2" => "0.2" }), pair.last])).to eq(['timeto[2] has an invalid value "0.2"'])
    end

    it "requires wayto and timeto to be objects" do
      expect(errors([pair.first.merge("wayto" => []), pair.last])).to eq(["wayto must be an object"])
    end
  end

  describe "map checks" do
    let(:messy) do
      [
        room(1, wayto: { "2" => "north", "9" => "east", "3" => nil }, timeto: { "2" => 0.2, "4" => 0.2 }, uid: [77]),
        room(2, wayto: { "1" => "south" }, timeto: { "1" => 0.2 }, uid: [77]),
        room(3, paths: [nil], timeto: { "" => 0.2 })
      ]
    end

    it "are warnings across a whole map" do
      found = issues(messy)
      expect(found).to all(satisfy { |i| !i.error? })
      expect(found.map(&:check)).to include(:timeto_missing, :timeto_extra, :null_wayto, :dangling_wayto, :shared_uid,
                                            :null_entry, :bad_key)
    end

    it "are errors in strict mode, except a room nothing leads to" do
      found = issues(messy + [room(5)], strict: true)
      expect(found.reject(&:error?).map { |i| [i.id, i.check] }).to eq([[5, :unreachable]])
      expect(found.select(&:error?).map(&:id).uniq).to contain_exactly(1, 2, 3)
    end

    it "can be limited to some rooms while still seeing the whole map" do
      expect(issues(messy, ids: [2]).map(&:message)).to eq(["uid 77 is also on room 1"])
    end
  end

  describe "ids" do
    it "accepts room ids given as strings" do
      bad = [pair.first.merge("wayto" => { "2" => 5 }), pair.last]
      expect(errors(bad, ids: ["1"])).to eq(errors(bad, ids: [1]))
      expect(errors(bad, ids: ["1"])).not_to be_empty
    end

    it "raises for something that isn't a room id instead of matching nothing" do
      expect { issues(pair, ids: ["../1"]) }.to raise_error(ArgumentError)
    end
  end

  describe ".introduced" do
    let(:base) do
      [room(4, wayto: { "5" => "go arch", "6" => "north" }, timeto: { "5" => 0.2 }),
       room(5, wayto: { "4" => "out" }, timeto: { "4" => 0.2 }),
       room(6, wayto: { "4" => "south" }, timeto: { "4" => 0.2 })]
    end

    def introduced(head, changed, base: nil)
      described_class.introduced(head: head, base: base, changed: changed).map(&:message)
    end

    it "fails a room that still leads to a room the change deleted" do
      head = base.reject { |r| r["id"] == 5 }
      expect(introduced(head, [5])).to eq(["wayto leads to missing room 5"])
    end

    it "doesn't blame the neighbour for its other, older problems" do
      head = base.reject { |r| r["id"] == 5 }
      expect(introduced(head, [5])).not_to include("wayto to 6 has no timeto")
    end

    it "without a base, counts every problem on an edited room" do
      head = base.map { |r| r["id"] == 4 ? r.merge("title" => ["Arch"]) : r }
      expect(introduced(head, [4])).to eq(["wayto to 6 has no timeto"])
    end

    it "with a base, counts only problems the change adds" do
      head = base.map { |r| r["id"] == 4 ? r.merge("title" => ["Arch"]) : r }
      expect(introduced(head, [4], base: base)).to be_empty

      worse = base.map { |r| r["id"] == 4 ? r.merge("wayto" => r["wayto"].merge("7" => "east")) : r }
      expect(introduced(worse, ["4"], base: base)).to contain_exactly("wayto to 7 has no timeto", "wayto leads to missing room 7")
    end

    it "never reports unreachable rooms" do
      expect(described_class.introduced(head: [room(9)], changed: [9]).map(&:check)).not_to include(:unreachable)
    end
  end
end
