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
end
