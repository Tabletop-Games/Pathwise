# Catalogue production

Campaign levels are not generated on the player's phone. They are produced ahead of time on a developer machine, certified, packed into signed binary files and shipped: the first 10,000 levels inside the APK and the rest as downloads. The goal is a catalogue of up to 1,000,000 levels in which every board is certified, none is a fallback or a downgrade, and none repeats another.

`tool/validate_catalogue.dart` is the production system. It is the same tool that was the catalogue validator: it keeps the engine, the exact solver, the logic engine, structural generation, workers and diagnostics, and adds a deterministic production pipeline on top.

The file formats are in [catalogue-format.md](catalogue-format.md). Hosting and publishing are in [catalogue-publishing.md](catalogue-publishing.md). The engine is in [puzzle-engine.md](puzzle-engine.md).

## How a level is produced

For each level the tool:

1. takes the level's intended spec from `campaignSpec(level)`: band, board size, mechanics, archetype and checkpoint style;
2. builds **candidate 0** from that spec;
3. checks the candidate (below);
4. checks it against every board accepted so far;
5. on any rejection, builds the next candidate and repeats.

A rejected candidate is not a fallback. Candidate *c* changes only the seed and, after the first six, the checkpoint style and the wall archetype among those that suit the same band and board size. It never changes the band, the mechanics or the size, so there is no downgrade and no dropped mechanic. The first accepted candidate is stored, with its candidate number.

### What is checked

A candidate is accepted only if all of these hold:

- the exact solver proves its solution **unique**;
- **logic alone** solves it, along the same route, with no guessing;
- its mechanics (walls, ice, gate, portal) and board size are the level's;
- its measured difficulty is in the level's **band**, exactly: the band it is measured in equals the band the level asks for (`--band-window` accepts the generator's wider window instead);
- the hardest deduction tier is within the band's limit;
- **no wall formation, ice cell or gate is redundant**: each changes how the board is solved;
- the game's own controller plays the route and the hints finish the board;
- it **encodes and decodes** to the same board and route;
- its board is **not a duplicate** of any accepted board, exact or rotated or reflected, anywhere in the catalogue;
- it is **not too similar** (similarity of 0.92 or more, boards of 5×5 and larger) to any of the previous eight levels.

### Determinism

Workers generate candidates ahead of the level that needs them, but a coordinator settles levels strictly in ascending order and takes each level's candidates in candidate order. The result therefore depends on the engine, the level list and the budget, never on the number of workers or their timing. A test runs the same levels inline and on three workers and compares every byte.

Every accepted level stores its candidate number, and each pack header stores the engine identity. Rebuilding level *n* from its stored candidate number reproduces the same bytes on the same engine; `validate_catalogue reproduce` does it and says plainly when it does not.

### Duplicates

A persistent index holds the 64-bit hash of every accepted board's canonical form (the smallest of its eight rotations and reflections). It lives in two typed arrays, about 24 MB for a million levels, and survives restarts because it is rebuilt from `accepted.bin`. A hash match is never trusted: the earlier board is decoded and the canonical text compared, so a hash collision is not mistaken for a repeat. Accepted levels are never changed; a new duplicate is rejected and the next candidate is tried. The check also finds repeats across packs and across runs, and `verify-packs` checks the finished packs again from scratch.

### Budgets and unresolved levels

A level may spend `--budget` candidates (200 by default) that did real work. Candidates that fail before the exact solver runs, such as walls that leave no route, are free, up to eight times the budget in all. A level that uses its budget is **unresolved**: nothing is accepted for it, it is written to `unresolved.jsonl` with the reasons, and the run goes on. Nothing loops forever.

An unresolved level blocks the pack it is in: `export` will not write that pack or any after it. Resolve it with `retry --budget 1000` (it continues the candidate numbers where the last attempt stopped), look at it with `explain`, or improve the engine. Never relax a check to make it pass.

### Crash safety, stop and resume

Accepted levels are appended to `accepted.bin`. Each entry has its own CRC-32 and is written whole; a crash can leave at most one torn entry, which the next run drops. The whole file is scanned on start, rebuilding the index from hashes and file offsets, so no board is kept in memory. Ctrl-C, or a `STOP` file in the directory, finishes the candidates in flight and stops. `resume` carries on. Progress, an ETA, rejection counts and the candidates needed per level are printed live and saved in `status.json` and `stats.json`.

One engine produces a whole pack. A run refuses to add levels to a pack that another engine started, so every pack is reproducible from one set of sources. The next pack may use a newer engine; levels already accepted are never touched.

### The files

```
catalogue/run/
  production.json   pack size, channel, band mode, the engines used, the last range
  accepted.bin      append-only log: one checksummed entry per accepted level
  unresolved.jsonl  levels that used their budget, with rejection counts
  stats.json        cumulative counts by reason and band
  status.json       the latest progress snapshot
  STOP              create it to stop a run
```

The production directory and the signing key are the two things to back up. Packs can always be rebuilt from `accepted.bin`.

## Channels

A production directory is created as `production` (the default) or `development`. Production packs hold exactly 10,000 levels and the directory refuses another size. Development catalogues are fixtures: small packs, a manifest marked `development`, and packs flagged in their header. A store release refuses them (see [release.md](release.md)), `verify-packs --production` fails on them and `check-release` rejects them. CI builds a small fixture catalogue to exercise the whole pipeline and never produces production levels.

## Commands on macOS

Everything below runs on the Mac that produces the catalogue. Install the Flutter SDK (which includes Dart) and check out the repository at the commit you intend to release from; the engine identity includes the sources, and a modified tree is recorded as such.

```sh
cd Pathwise
flutter pub get --enforce-lockfile
```

### Build

```sh
tool/validate.sh build          # compiles build/validate_catalogue, an ARM64 AOT executable
build/validate_catalogue help
```

`tool/validate.sh` passes `dart compile exe` the engine's commit and source hash, so results are tied to the engine. Every command below can also be run as `dart run tool/validate_catalogue.dart …` while developing; the compiled one is much faster and is what to use for production.

### Benchmark the workers

```sh
build/validate_catalogue bench --workers 4,6,8,10 --levels 240
```

It generates the first candidate of 240 levels spread over 1–100,000 at each worker count and prints candidates per second, the speed-up and the share accepted at the first try. Use the worker count after which the speed-up flattens. The M5 has performance and efficiency cores; the best count is usually the number of performance cores plus a few.

### Produce the first 10,000 levels

```sh
build/validate_catalogue produce --dir catalogue/run --levels 1-10000 --workers 8
```

The first run creates a production directory. Add `--budget 400` for a more patient run. To stop: press Ctrl-C once, or from another terminal `build/validate_catalogue stop --dir catalogue/run`. To continue:

```sh
build/validate_catalogue resume --dir catalogue/run --workers 8
```

### Look at a run

```sh
build/validate_catalogue status  --dir catalogue/run               # counts, engines, rejection reasons, candidates per level
build/validate_catalogue inspect --dir catalogue/run --unresolved   # the levels that need attention, and why
build/validate_catalogue inspect --dir catalogue/run --level 137    # one board, its candidate, its profile
build/validate_catalogue explain --level 2820 --candidates 400      # why a level's candidates fail
```

`explain` runs candidates in-process and prints the rejection histogram and the difficulty the boards reached, to see whether a level class is out of reach or only unlucky.

### Retry unresolved levels

```sh
build/validate_catalogue retry --dir catalogue/run --budget 1000 --workers 8
```

Run it until `status` shows no unresolved levels. The candidate numbering continues, up to candidate 4,095 per level. If a level stays unresolved, the engine cannot yet build its spec: improve the engine ([puzzle-engine.md](puzzle-engine.md)), and produce that pack again in a new directory.

### Extend to 1,000,000

Extending never changes an accepted level and needs no other change:

```sh
build/validate_catalogue produce --dir catalogue/run --levels 10001-100000 --workers 8
build/validate_catalogue produce --dir catalogue/run --levels 100001-1000000 --workers 8
```

Stop and resume as often as you like. Work in whatever ranges suit your evenings.

### Export packs

```sh
build/validate_catalogue keygen --out ~/pathwise-keys --key-id 2026-a      # once; back up signing.key, never commit it
build/validate_catalogue export --dir catalogue/run --out catalogue/packs \
  --catalogue-version 1 --package-prefix pathwise-catalogue --packs-per-package 25 \
  --version 1.0.0 --tag catalogue-v1
build/validate_catalogue sign --manifest catalogue/packs --key ~/pathwise-keys/signing.key --key-id 2026-a
```

`export` writes `pack-000001.pwc` and so on and an unsigned `manifest.json`. It writes only complete packs from an unbroken run starting at pack 1, reads every level back from the packed file and compares it with the log, and refuses to overwrite a pack that differs. Packs already in `--out` are kept byte for byte.

### Verify

```sh
build/validate_catalogue verify-packs --packs catalogue/packs --pub ~/pathwise-keys/signing.pub --production --recertify-every 50
build/validate_catalogue sizes --packs catalogue/packs
build/validate_catalogue reproduce --packs catalogue/packs --level 137
```

`verify-packs` checks the signature, every pack's size, checksum, header and blocks, decodes every level through the game's rules, finds repeats anywhere in the catalogue and, with `--recertify-every N`, proves uniqueness and logic solvability again for every N-th level (`1` does all of them, slowly). It exits 0 only if everything holds.

### Publish

```sh
build/validate_catalogue publish-prepare --packs catalogue/packs --out catalogue/publish-v1 \
  --repo OWNER/REPO --version 1.0.0 --tag catalogue-v1
```

Then publish as described in [catalogue-publishing.md](catalogue-publishing.md). Extending later is the same export with a higher `--catalogue-version`, `--version` and `--tag`.

### Bundle pack 1 into the app

```sh
build/validate_catalogue bundle --packs catalogue/packs --pub ~/pathwise-keys/signing.pub \
  --repo OWNER/REPO --pack-numbers 1
build/validate_catalogue check-release
```

`bundle` copies the signed manifest, its signature, pack 1 and a generated `config.json` (trusted key, mirror templates) into `assets/catalogue/`, and removes pack files bundled earlier. `check-release` exits 1 unless the bundle is a signed production catalogue with at least 10,000 levels and valid configuration. Commit the bundle in a release commit; it is a few hundred kilobytes.

### Build and test the Android app

```sh
dart format --output=none --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --dart-define=PATHWISE_REQUIRE_PRODUCTION_CATALOGUE=true \
  --dart-define-from-file=/secure/pathwise-production.json
flutter build appbundle --release --dart-define=PATHWISE_REQUIRE_PRODUCTION_CATALOGUE=true \
  --dart-define-from-file=/secure/pathwise-production.json
```

Then the manual checks in [release.md](release.md#manual-device-checks): install, play levels 1 to 10,000 offline, and play past level 10,000 on and off a connection.

## Audit of the run-time generator

Daily Challenge, Time Attack and the debug-build campaign still generate boards on the device. These commands audit that generator:

```sh
build/validate_catalogue audit --dir validation/audit --levels 1-1000 --workers 8
build/validate_catalogue modes --daily 30 --attack 10
```

`audit-resume`, `audit-status`, `audit-stop` and `audit-report` work like the production commands. The audit reports fallbacks and variants of the run-time generator; the catalogue has none.

## Measured sizes

These sizes were measured in CI on a development catalogue produced by the exact pipeline above: levels 1–3,000 of the real schedule in three packs of 1,000, with exact-band acceptance.

| Measure | Value |
| --- | --- |
| Mean pack size | **40.7 bytes per level** (122,101 bytes for 3,000 levels) |
| Bare records | 40.2 bytes per level (smallest 26, median 41, largest 56) |
| 4×4 / 5×5 / 6×6 / 7×7 records | 27.2 / 31.3 / 36.5 / 43.6 bytes on average |
| Header and index | 192 bytes per pack of 1,000 levels |
| Block compression | 45 of 48 blocks stored deflated; the saving is about 2% |
| Compact JSON of the same fields | 421 bytes per level, 10.3 times the packs, before any compression |
| Projection, 10,000 levels | about 0.41 MB per pack, about 0.44 MB if the levels are all 7×7 |
| Projection, 1,000,000 levels | about 41 MB, about 44 MB if the later levels are all 7×7 |

The records are bit-packed, so most of the saving over JSON comes from the packing and deflate adds a little: a block is stored deflated only when that makes it smaller. The packs on disk are about 1% larger than the bare records once the per-record length, the block method byte, the index and the headers are counted. The first levels are small boards; later levels are mostly 7×7, so the real figure for a full catalogue is nearer the 7×7 line. `validate_catalogue sizes` prints these numbers for any catalogue. At about 44 bytes per level a package of 25 packs is about 11 MB.

## Throughput

Candidate throughput is measured by `bench` and depends on the machine. Measured on a GitHub Actions runner with three workers: 3,000 levels (1–3,000) took 5 minutes 19 seconds, about 9 levels or 83 candidates per second, with 8.8 candidates per accepted level on average (2,998 accepted within the first budget of 200 and the last two on a retry of 107 candidates).

Extrapolating that to 1,000,000 levels gives about 30 hours on three runner cores. A Mac with eight or more fast cores should take a fraction of that, but this has not been measured on one: run `bench` first and use its candidates-per-second figure with the "candidates needed per accepted level" line of `status`. The later levels are mostly 7×7 expert and master boards, which need more candidates than the early ones, so expect the rate to fall as the range grows.

## If the engine changes

Boards in a published catalogue never change, whatever the engine does. A new engine produces new packs: new levels from where the catalogue ends, or a new production directory for a different catalogue. A change that would make an old pack wrong (the rules, not the generator) bumps `gameplayRulesVersion`, and apps then refuse the old packs instead of playing them.
