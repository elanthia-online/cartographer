# Changelog

## [1.0.2](https://github.com/elanthia-online/cartographer/compare/v1.0.1...v1.0.2) (2026-12-18)


### Bug Fixes

* download from the latest mapdb release, not the frozen backup repos ([#22](https://github.com/elanthia-online/cartographer/issues/22)) ([6820a93](https://github.com/elanthia-online/cartographer/commit/6820a9395628fdee6411e2d67e40d5f1fe3905cc))

## [1.0.1](https://github.com/elanthia-online/cartographer/compare/v1.0.0...v1.0.1) (2026-12-17)


### Bug Fixes

* refuse a missing or empty map instead of building an empty one ([#18](https://github.com/elanthia-online/cartographer/issues/18)) ([a27c125](https://github.com/elanthia-online/cartographer/commit/a27c125acefefd94b5387d4f07790e9dc0c48649))

## [1.0.0](https://github.com/elanthia-online/cartographer/compare/v0.6.0...v1.0.0) (2026-12-16)


### ⚠ BREAKING CHANGES

* room.json no longer has the {checksum, room} wrapper and StringProc files keep their code verbatim, so the first split rewrites every file in an existing tree (old trees can still be read). The npm package and the bun binary are no longer published; releases attach a gem instead. `build` without --userland now writes Lich's native format with StringProcs inline instead of leaving file paths in wayto.

### Features

* port cartographer to Ruby ([#13](https://github.com/elanthia-online/cartographer/issues/13)) ([210bcd4](https://github.com/elanthia-online/cartographer/commit/210bcd4a5cb0a130008472ac5e1cb08b3a9f5d1e))

## [0.6.0](https://github.com/elanthia-online/cartographer/compare/v0.5.0...v0.6.0) (2025-07-24)


### Features

* improve userland StringProc architecture and make git generation resumable ([#10](https://github.com/elanthia-online/cartographer/issues/10)) ([75e88db](https://github.com/elanthia-online/cartographer/commit/75e88dbfced84ec684bc0d81328879fd6753d19d))

## [0.5.0](https://github.com/elanthia-online/cartographer/compare/v0.4.0...v0.5.0) (2025-07-22)


### Features

* add validate --input option and refactor project structure ([#8](https://github.com/elanthia-online/cartographer/issues/8)) ([5472846](https://github.com/elanthia-online/cartographer/commit/5472846802fc1f533bac3c967a221aa95dcea823))

## [0.4.0](https://github.com/elanthia-online/cartographer/compare/v0.3.1...v0.4.0) (2025-07-22)


### Features

* add validate-files command for PR validation ([#6](https://github.com/elanthia-online/cartographer/issues/6)) ([82e6637](https://github.com/elanthia-online/cartographer/commit/82e663755752ef3b180981243b9fe1b7fd153ef7))

## [0.3.1](https://github.com/elanthia-online/cartographer/compare/v0.3.0...v0.3.1) (2025-07-22)


### Bug Fixes

* use NPM_CONFIG_TOKEN for npm auth; ([870a512](https://github.com/elanthia-online/cartographer/commit/870a512fa993e2ff961fe13ca39c52f245020b8d))

## [0.3.0](https://github.com/elanthia-online/cartographer/compare/v0.2.0...v0.3.0) (2025-07-22)


### Features

* add npm publishing to release workflow ([#3](https://github.com/elanthia-online/cartographer/issues/3)) ([daa47a5](https://github.com/elanthia-online/cartographer/commit/daa47a5d3bde65bccdc969b1752f09e3f883d808))

## [0.2.0](https://github.com/elanthia-online/cartographer/compare/v0.1.0...v0.2.0) (2025-07-17)


### Features

* add dragonrealms support; ([28de110](https://github.com/elanthia-online/cartographer/commit/28de110ce9420d953b4dfcecb5dfbce19e5d8e98))
* add mapdb reconstruction; ([c7b08e3](https://github.com/elanthia-online/cartographer/commit/c7b08e31f24d6a0f48b8d0db64e4fcccd6a3a09d))
* add mapdb reconstruction; ([245ea71](https://github.com/elanthia-online/cartographer/commit/245ea71e011aba7881d4dbd2b9cc6b0cdb7c1969))
* add zod RoomSchema; ([c847b39](https://github.com/elanthia-online/cartographer/commit/c847b39c01d1949276e3f4ad3648f40a3db2a9ea))
* start to flesh out git layout; ([721ec8b](https://github.com/elanthia-online/cartographer/commit/721ec8b348f6e63a0cd4d10d979ed8e55057bf37))


### Bug Fixes

* broken tests should use new project logic; ([a95defc](https://github.com/elanthia-online/cartographer/commit/a95defc4a50e2d9e930a91fef238acad0176e0e2))
* error reporting offset; ([4f377b6](https://github.com/elanthia-online/cartographer/commit/4f377b66f45bdc322ff142826e14c76ce2916865))
* error reporting table; ([8419a87](https://github.com/elanthia-online/cartographer/commit/8419a8796f0069061752c5e2d3e9211db7ab5bc4))
