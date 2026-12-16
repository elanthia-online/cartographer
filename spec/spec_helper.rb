# frozen_string_literal: true

require "elanthia/cartographer"
require "elanthia/cartographer/cli"
require "tmpdir"

FIXTURES = File.expand_path("fixtures", __dir__)

module SpecHelpers
  def fixture(name)
    File.join(FIXTURES, name)
  end

  # A fresh temporary directory, removed after the example.
  def tmpdir
    @tmpdir ||= Dir.mktmpdir("cartographer-spec")
  end

  def room(id, **fields)
    { "id" => id, "wayto" => {}, "timeto" => {} }.merge(fields.transform_keys(&:to_s))
  end
end

RSpec.configure do |config|
  config.include SpecHelpers
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |c| c.syntax = :expect }
  config.after { FileUtils.rm_rf(@tmpdir) if @tmpdir }
end
