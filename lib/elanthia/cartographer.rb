# frozen_string_literal: true

module Elanthia
  # Tooling for Lich's map database: split a map into one file per room for
  # git, build it back, and validate it.
  #
  # Standard library only and free of Lich globals, so the same code runs as a
  # CLI in CI and inside Lich (for example from repository.lic v3's planned map submit). The require path
  # (elanthia/cartographer) matches the gem name, elanthia-cartographer; the
  # unrelated `cartographer` gem on RubyGems owns the bare path.
  module Cartographer
    # Base class for every error cartographer raises on purpose.
    class Error < StandardError; end
  end
end

require_relative "cartographer/version"
require_relative "cartographer/game"
require_relative "cartographer/room"
require_relative "cartographer/mapdb"
require_relative "cartographer/string_proc"
require_relative "cartographer/tree"
require_relative "cartographer/validator"
require_relative "cartographer/checker"
require_relative "cartographer/build"
require_relative "cartographer/download"
