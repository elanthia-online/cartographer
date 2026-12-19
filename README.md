# cartographer

Tooling for Lich's map database (the "mapdb"): split a map into one directory per room so it can
live in git and be changed through pull requests, build it back, and validate it.

It is plain Ruby using only the standard library, with no Lich globals. It runs as a CLI in CI (the
[mapdb](https://github.com/elanthia-online/mapdb) repo), and is built to run inside Lich too: the
planned `;repository mapdb submit` (stage 2 of repository.lic v3,
[lich-5#1678](https://github.com/elanthia-online/lich-5/issues/1678)) will use it to turn a player's
local map changes into the files a pull request changes.

## The format

The canonical form of a room is exactly what Lich's own `Room#to_json` writes: keys in Lich's
order, `wayto`/`timeto` sorted by integer room id, `tags` sorted, nil values and empty arrays
dropped, `JSON.pretty_generate`. A whole database is those rooms in id order joined into one array,
which is what Lich saves as `map-<epoch>.json`. mapdb's release assets (`mapdb-gs.json`,
`mapdb-dr.json`) are byte for byte this output.

A split map looks like this:

```
<root>/rooms/<id>/room.json                   the room, canonical, plus a final newline
<root>/rooms/<id>/wayto/stringproc-<to>.rb    a StringProc's Ruby
<root>/rooms/<id>/timeto/stringproc-<to>.rb
```

In `room.json` a StringProc (`";e <code>"`) is replaced by a reference to its file, e.g.
`"/rooms/123/wayto/stringproc-456.rb"`. The file holds the code exactly as it was, plus one final
newline. StringProcs are never reformatted: they run on players' machines, so the code reviewers
read must be the code that runs.

Splitting and building are exact inverses: `split` then `build` reproduces the original file byte
for byte. `cartographer roundtrip` checks that, and CI runs it against both games' latest mapdb
release and against the last map Lich wrote before the move (the frozen `mapdb-backup-<game>`
repositories), which catches a serializer bug that a mapdb release built by cartographer would share.

## Install

Ruby 4.0 or newer, the same as Lich.

```sh
bundle install
bundle exec exe/cartographer --help
```

## Commands

Commands that care about the game take `--game gs|dr` (or `--dr`); the default is GemStone. Short aliases: `dl` (download), `git` (split), `b` (build), `v` (validate), `vf` (validate-files).

| Command | What it does |
|---|---|
| `download [-o FILE] [--url URL]` | Fetch a game's current map from the latest [mapdb](https://github.com/elanthia-online/mapdb/releases/latest) release (`mapdb-gs.json` / `mapdb-dr.json`). The file is replaced only once the download is known to be a map. |
| `split -i MAPDB -o DIR [--no-prune]` | Split a map into `DIR/rooms/`. Only files whose contents change are written, and rooms the map no longer has are deleted (unless `--no-prune`). Refuses a map with keys Lich doesn't know. |
| `build -i DIR -o FILE` | Build Lich's native map file from a split map. |
| `build --userland -i DIR -o OUTDIR` | Build `OUTDIR/mapdb.json` with `;e Cartographer.evaluate_script('wayto/room-<from>-to-<to>.rb')` references, plus the code under `OUTDIR/stringprocs/`. For clients that resolve StringProcs themselves (VellumFE); Lich can't load it. |
| `validate -i MAPDB\|DIR [--strict] [--json]` | Validate a whole map. Quality problems the real maps already have are warnings unless `--strict`. |
| `validate-files [--base DIR] [--json] [--files-from LIST] FILE...` | The pull-request check. Paths can also come from LIST (NUL- or newline-separated, `-` for stdin), for changes too big for a command line. Validates the rooms that changed files belong to (any file under `rooms/<id>/`): every check is an error for a room the change adds or edits, including canonical form, and a room that still leads to a room the change deletes fails with a dangling wayto. With `--base` (the same split map before the change), problems a room already had there don't count, so nobody is blocked by debt they didn't create. The JSON output keeps the TypeScript version's shape (`validFiles`, `errors: [{file, id, title, error}]`, `files`); `validFiles` counts changed rooms. |
| `check DIR [--fix] [--json]` | Check that every file under `DIR/rooms/` is in canonical form, with no stray files. `--fix` rewrites what it can and exits 1 if anything is left. **`--fix` also deletes any file in a room's directory that its `wayto`/`timeto` doesn't refer to**, so link a new StringProc first (if it was committed, `git restore` brings it back). |
| `roundtrip -i MAPDB` | Split into a temporary directory, build back, and compare. |

Exit status: 0 success, 1 problems found or the command failed, 2 bad usage. A missing input, or a directory with no
`rooms/` in it, is bad usage. A map with no rooms is a failure: `build` writes nothing, `split`
won't prune a tree to nothing, and `validate` and `validate-files` report it as an error. An OS error (say, an output directory that doesn't exist) is reported on
one line; set `CARTOGRAPHER_DEBUG=1` for the backtrace.

## Validation

Room checks are always errors: field types, keys Lich doesn't know (or the other game's keys, such
as DR's `genie_*` on a GS room), unknown climate or terrain, a `timeto` that is neither a number, a
StringProc nor null, and StringProcs that don't parse. Code is parsed with Prism and never run.

Quality checks are problems Lich tolerates and the current maps already have, so across a whole
map they are warnings; `validate --strict` and `validate-files` report them as errors (with
`--base`, only the ones a change introduces):

| Check | GS / DR, 2026-12 |
|---|---|
| `wayto` and `timeto` list different rooms | 40 / 480 rooms |
| `uid` shared by more than one room | 32 / 64 rooms (42 / 1 distinct uids) |
| null `wayto` | 0 / 53 entries |
| null inside `paths` (or another list) | 0 / 4 rooms |
| `wayto`/`timeto` key that isn't a room id | 0 / 22 rooms |
| `wayto` to a room that doesn't exist | 0 / 0 |
| no room leads here (always a warning) | 1,343 / 325 rooms |

## Using it as a library

```ruby
require "elanthia/cartographer"   # the gem, elanthia-cartographer, is attached to each GitHub release
                                  # (not on RubyGems); bare "cartographer" is another gem

C = Elanthia::Cartographer
rooms = C::Mapdb.read("map-1765000000.json")
C::Tree.files(rooms.first)   # => {"rooms/0/room.json" => "...", "rooms/0/wayto/stringproc-1.rb" => "..."}
C::Tree.write(rooms, "gs")    # split onto disk
C::Build.native("gs")         # => the map file's contents
C::Validator.introduced(head: rooms, base: base_rooms, changed: [12, 40])   # what a change broke
```

`Tree.files` touches no disk, so a caller can build a commit through the GitHub API from it.
`Validator.introduced` applies the same rule as `validate-files --base`, for the planned in-game
submit, which knows the release a player's map came from.

Paths are only ever built from room ids and from `wayto`/`timeto` keys that are room ids, and
nothing is read or written through a symlink inside a map, so a hostile pull request can't make
the tools touch files outside it.

## Staying in step with lich-5

`Room::KEYS`, `Game::EXTRA_KEYS` and the sort rules copy Lich's `Room#to_json`.
`bin/lich-contract LICH_DIR gs|dr [MAPDB...]` checks them against a lich-5 checkout: it reads the
keys from Lich's source and byte-compares Lich's real serializer with `Room.dump`. CI runs it
against lich-5 `main` on every change and weekly.

Rooms with keys Lich doesn't write are refused rather than dropped. If lich-5 adds a room field,
this check fails until cartographer adds the same key, which has to happen before a Lich release
that writes the field reaches players.

## Development

```sh
bundle exec rspec
bundle exec rubocop
```

RuboCop uses the shared Elanthia Online rules in `.rubocop/` (a byte-identical copy of
`elanthia-online/.github`; don't edit it here). `Gemfile.lock` and `.ruby-version` stay aligned
with lich-5; see `bin/sync-lockfile` in `elanthia-online/.github`.

Releases are cut by release-please from conventional commit titles. Each release attaches the
built gem.

## License

BSD 3-Clause, the same as lich-5. See [LICENSE](LICENSE).
