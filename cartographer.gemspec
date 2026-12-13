# frozen_string_literal: true

require_relative "lib/elanthia/cartographer/version"

Gem::Specification.new do |spec|
  spec.name = "elanthia-cartographer"
  spec.version = Elanthia::Cartographer::VERSION
  spec.authors = ["Elanthia Online"]
  spec.summary = "Split, build and validate Lich's map database"
  spec.description = "Splits a Lich map database into one file per room for git, builds it back " \
                     "byte for byte, and validates it. Standard library only."
  spec.license = "BSD-3-Clause"
  spec.homepage = "https://github.com/elanthia-online/cartographer"
  spec.required_ruby_version = ">= 4.0"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir["lib/**/*.rb", "exe/*", "README.md", "CHANGELOG.md", "LICENSE"]
  spec.bindir = "exe"
  spec.executables = ["cartographer"]
  spec.require_paths = ["lib"]
end
