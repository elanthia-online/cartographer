# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::Room do
  describe ".canonical" do
    it "orders keys the way Lich's Room#to_json does, with game-specific keys last" do
      input = { "genie_id" => "1", "uid" => [1], "tags" => ["a"], "timeto" => {}, "wayto" => {}, "title" => ["T"], "id" => 5 }
      expect(described_class.canonical(input).keys).to eq(%w[id title wayto timeto tags uid genie_id])
    end

    it "sorts wayto and timeto by integer room id, not as strings" do
      out = described_class.canonical(room(1, wayto: { "10" => "a", "9" => "b", "100" => "c" }))
      expect(out["wayto"].keys).to eq(%w[9 10 100])
    end

    it "sorts tags case-insensitively, breaking ties case-sensitively" do
      out = described_class.canonical(room(1, tags: %w[beta Alpha alpha Gamma]))
      expect(out["tags"]).to eq(%w[Alpha alpha beta Gamma])
    end

    it "drops nil values and empty arrays but keeps empty hashes and false" do
      out = described_class.canonical(room(1, title: nil, tags: [], location: false, check_location: false))
      expect(out).to eq("id" => 1, "location" => false, "wayto" => {}, "timeto" => {}, "check_location" => false)
    end

    it "refuses keys Lich doesn't know rather than dropping them" do
      expect { described_class.canonical(room(7, "color" => "red")) }
        .to raise_error(Elanthia::Cartographer::Room::UnknownKeyError, /room 7: unknown keys color/)
    end
  end

  describe ".dump" do
    it "renders with JSON.pretty_generate and no trailing newline" do
      expect(described_class.dump(room(1))).to eq(%({\n  "id": 1,\n  "wayto": {},\n  "timeto": {}\n}))
    end
  end
end
