# CLAUDE.md

Guidance for Claude Code when working in this repository. Read README.md first; it describes the
format and every command.

## What this is

Ruby tooling for Lich's map database. It is used in two places, so keep both working:

- as a CLI in CI, mainly in `elanthia-online/mapdb`;
- as a library inside Lich (planned for repository.lic v3's in-game map submit, and later
  `lich-5/lib/common/`). So: **standard library
  only** (`json`, `prism`, `optparse`, `net/http`, `fileutils`), no Lich globals, no top-level
  side effects in `lib/`, and every constant inside `Elanthia::Cartographer` (required as
  `elanthia/cartographer`; the bare `cartographer` path belongs to another gem). Lich defines
  top-level `Room`, `Map` and `StringProc`, so never write `::Room` and friends.

## Rules that are easy to break

- **The format is Lich's.** `Room.canonical` mirrors `Room#to_json` in
  `lich-5/lib/common/map/map_base.rb` (and DR's `json_extra_fields` in `map_dr.rb`). If Lich's
  serializer changes, change this to match; never "improve" the format on our side.
  `bin/lich-contract` checks this against a lich-5 checkout (CI runs it on lich-5 `main`).
- **Lossless round trip.** `Mapdb.dump(Tree.read(Tree.write(rooms)))` must equal the original file
  byte for byte. CI checks this against both games' current maps (`cartographer roundtrip`).
- **Never modify StringProc code.** It runs on players' machines; reviewers must see exactly what
  runs. No trimming, no formatting. The only transformation is the one final newline in the file.
- **Never drop data silently.** Unknown keys are refused, not stripped.
- **Never touch paths a map's contents choose.** File names come only from room ids and room-id
  keys (`StringProc.check_key!`, `Tree.room_path`), and nothing goes through a symlink inside a map.
- New validation rules: if the real maps already break a rule, make it a quality check (a warning
  across the map, an error under `strict`), or every mapdb PR fails. Give the issue a `detail` so
  `Validator.introduced` can tell an old problem from a new one.

## Commands

```sh
bundle exec rspec
bundle exec rubocop -A                   # shared EO rules; Ruby 4.0
bundle exec exe/cartographer --help
bundle exec exe/cartographer download --dr -o dr.json && bundle exec exe/cartographer roundtrip -i dr.json
```

`.rubocop/` is a copy of `elanthia-online/.github`'s master; don't edit it here. `Gemfile.lock` and
`.ruby-version` follow lich-5 (`bin/sync-lockfile` in `elanthia-online/.github`).

PR titles must be conventional commits (`feat:`, `fix:`, ...); release-please cuts releases from them.
