# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::Mapdb do
  %w[gs-sample.json dr-sample.json].each do |name|
    it "reproduces #{name}, cut from the real database, byte for byte" do
      raw = File.read(fixture(name))
      expect(described_class.dump(described_class.parse(raw))).to eq(raw)
    end
  end

  it "joins rooms the way Lich's Map.to_json does and orders them by id" do
    expect(described_class.dump([room(2), room(1)]))
      .to eq("[#{Elanthia::Cartographer::Room.dump(room(1))},#{Elanthia::Cartographer::Room.dump(room(2))}]")
  end

  describe ".parse" do
    it "rejects invalid JSON" do
      expect { described_class.parse("[{") }.to raise_error(described_class::FormatError, /not valid JSON/)
    end

    it "rejects a document that isn't an array" do
      expect { described_class.parse("{}") }.to raise_error(described_class::FormatError, /expected a JSON array/)
    end

    it "rejects a room without an integer id" do
      expect { described_class.parse('[{"id": "3"}]') }.to raise_error(described_class::FormatError, /must be a non-negative integer/)
    end

    it "rejects duplicate ids" do
      expect { described_class.parse('[{"id": 3}, {"id": 3}]') }.to raise_error(described_class::FormatError, /duplicate room ids: 3/)
    end
  end
end
