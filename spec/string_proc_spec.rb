# frozen_string_literal: true

RSpec.describe Elanthia::Cartographer::StringProc do
  it "recognizes StringProcs by Lich's rule: a string starting with ';e '" do
    expect(described_class.proc?(";e fput 'go door'")).to be(true)
    expect(described_class.proc?(";efput")).to be(false)
    expect(described_class.proc?("go door")).to be(false)
    expect(described_class.proc?(0.2)).to be(false)
  end

  it "builds the reference and the file path for one edge" do
    expect(described_class.ref("wayto", 12, "34")).to eq("/rooms/12/wayto/stringproc-34.rb")
    expect(described_class.path("timeto", 12, "34")).to eq("rooms/12/timeto/stringproc-34.rb")
  end

  it "refuses keys that could escape the map's directory, but allows DR's empty keys" do
    expect(described_class.path("wayto", 1, "")).to eq("rooms/1/wayto/stringproc-.rb")
    ["../../x", "2/../3", "", "-1", "1a"].product([1]).each do |to, from|
      next if to.empty?

      expect { described_class.path("wayto", from, to) }.to raise_error(described_class::UnsafeKeyError, /not a room id/)
    end
    expect { described_class.path("wayto", "../1", "2") }.to raise_error(described_class::UnsafeKeyError)
  end

  [
    ";e move 'north'",
    ";e  leading spaces",
    ";e trailing whitespace \n\n",
    ";e multi\nline\n  code",
    ";e "
  ].each do |value|
    it "encodes and decodes #{value.inspect} losslessly" do
      expect(described_class.decode(described_class.encode(value))).to eq(value)
    end
  end

  it "ends every file with exactly one added newline" do
    expect(described_class.encode(";e x")).to eq("x\n")
  end

  it "turns CRLF and CR into LF when decoding, as Lich's StringProc does" do
    expect(described_class.decode("a\r\nb\rc\r\n")).to eq(";e a\nb\nc")
  end

  it "reports syntax errors without running the code" do
    expect(described_class.syntax_errors(";e exit!")).to be_empty
    expect(described_class.syntax_errors(";e if true")).to include(a_string_matching(/line 1:/))
  end
end
