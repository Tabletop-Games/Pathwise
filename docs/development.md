# Development

## Requirements

Flutter 3.50.1 (Dart 3.14 or later), JDK 21, Android SDK platform 36 with build tools, and NDK 28.2.13676358. Minimum API 24, target API 36. Accept SDK licences with `flutter doctor --android-licenses`, then:

```sh
flutter pub get --enforce-lockfile
```

## Android only

Pathwise is Android-only until the project owner says otherwise. Do not build, sign, test or investigate iOS, do not add iOS CI jobs or iOS billing, ads, sign-in or cloud-save code, and leave the dormant `ios/` scaffolding untouched (it is excluded from analysis in `analysis_options.yaml`).

## Configuration

Build-time configuration comes from a JSON file passed with `--dart-define-from-file`. Copy the template and fill in only what you have; never commit the copy.

```sh
cp config/production.example.json /secure/pathwise-production.json
```

| Key | Needed for |
| --- | --- |
| `PATHWISE_ADS_ENABLED`, `PATHWISE_ADS_CONSENT_CONFIGURED`, `PATHWISE_ADMOB_*` | Live ads (keep `false` until the AdMob checklist is complete) |
| `PATHWISE_GAMES_ENABLED` | Play Games sign-in and cloud save |
| `PATHWISE_BILLING_ENABLED`, `PATHWISE_PLAY_BILLING_PUBLIC_KEY` | Purchases |

Gradle reads `PATHWISE_GAMES_PROJECT_ID` (the Play Games application ID number; unset means Play Games is off). Release signing reads `PATHWISE_KEYSTORE`, `PATHWISE_KEY_ALIAS`, `PATHWISE_STORE_PASSWORD` and `PATHWISE_KEY_PASSWORD`; without them Gradle builds unsigned artifacts. The debug package (`com.shenmareparas.pathwise.debug`) uses a local fake cloud save and ad test mode, so test progress never reaches a production save. Publisher-side setup is in [play-console-setup.md](play-console-setup.md).

Debug builds unlock level navigation. Coins, themes, tips and other progression use the normal game rules.

## Build and run

```sh
flutter build apk --debug --dart-define-from-file=config/production.example.json
flutter build apk --release --dart-define-from-file=/secure/pathwise-production.json
flutter build appbundle --release --dart-define-from-file=/secure/pathwise-production.json
python3 tool/prepare_play_bundle.py build/app/outputs/bundle/release/app-release.aab /secure/pathwise-play.aab
```

Emulator workflow:

```sh
flutter emulators --launch <EMULATOR_ID>
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell monkey -p com.shenmareparas.pathwise.debug -c android.intent.category.LAUNCHER 1
```

Turn off Wi-Fi and mobile data on the emulator to check that play continues offline and that the offline notice appears once.


## Verification

```sh
dart format --output=none --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub
dart run tool/economy_simulation.dart
dart run tool/validate_catalogue.dart modes
```

CI also produces a small development catalogue (levels 1–300 in packs of 100), signs it with a throwaway key and verifies it, so the whole catalogue pipeline runs on every pull request. The real catalogue is produced locally on a Mac with the compiled tool; see [catalogue-production.md](catalogue-production.md). CI never produces production levels.

CI (`.github/workflows/verify.yml`) runs these plus the credential-pattern scan, the Android debug build, the minified release APK and AAB, bundle validation and the R8 checks described in [release.md](release.md). Analyzer infos fail the build. The enforced lints are `prefer_relative_imports` and `directives_ordering`.

## Tests

Tests live under `test/`, one folder per responsibility, and import the library as `package:pathwise/...`. Shared fixtures (`MemoryStorage`, the 3×3 certified board, `MemoryKeyValueStore`) are in `test/support/fixtures.dart`.

| Folder | What it covers |
| --- | --- |
| `catalogue/` | The catalogue: bit packing, Ed25519 against the RFC 8032 vectors, records, packs, manifests and configuration, the repository, mirror downloads and prefetch, and the production pipeline end to end on small fixtures |
| `domain/` | Pure rules: puzzle rules, exact solver against an independent reference, logic engine, generation and scheduling, puzzle service, game controller, move rejection, tutorials, star thresholds, tip tracking, economy, Fortune Wheel odds, streaks |
| `model/` | `AppModel` behaviour and persistence: save round trips, rewards and purchases, hints and boosts, Journey and mystery rewards, stars, statistics, Time Attack, transactions and rollback, developer tools, theme contrast |
| `cloud/` | Cloud envelope, sync planning, the sync service and provider selection |
| `services/` | Ads and frequency, billing, connectivity, notifications, audio and haptics, sharing, native achievements |
| `viewmodels/` | Presentation logic and screen coordinators |
| `widgets/` | Screens and flows, board rendering and rejection, Store, Journey, navigation, tutorials, settings, plus `ui_captures_test.dart` |
| `architecture/` | Import boundaries, Android identity and launch resources, asset validation |

Use named, seeded fixtures, fake clocks and fake services. Do not make real network calls, show real ads or make real purchases in tests. Test observable behaviour and domain invariants, not private implementation, and derive expected prices and thresholds from the code under test (`economy`, `StarThresholds`) instead of copying numbers. Delete a test when its feature is removed. `flutter test --coverage` writes `coverage/lcov.info`.

## Tools

| Tool | Purpose |
| --- | --- |
| `tool/economy_simulation.dart` | Seeded economy scenarios (run in CI) |
| `tool/journey_economy.dart` | Campaign reward estimate |
| `tool/validate_catalogue.dart`, `tool/validate.sh` | The catalogue production system: parallel candidate generation, crash-safe resume, global duplicate index, export, signing, verification, publishing and bundling, plus an audit of the run-time generator ([catalogue-production.md](catalogue-production.md)) |
| `tool/benchmark_puzzles.dart` | Generation latency by band and size on the host |
| `tool/puzzle_lab.dart` | Prints generated boards with their measurements; `grid` mode sweeps band, size and archetype |
| `tool/compare_generators.dart` | Judges two generators' boards with the same tools |
| `tool/export_play_games_achievements.dart` | Writes the Play Games achievement import files |
| `tool/prepare_play_bundle.py` | Builds the slim Play upload bundle and signs it with the upload key |
| `tool/verify_android_artifacts.py` | Checks the slim bundle matches the release APK's native libraries |

Python tools use only the standard library; run them with `python3`, or `uv run` when a dependency is ever needed.

## Working agreements

Instructions for coding agents are in [`AGENTS.md`](../AGENTS.md). The short version: keep the repository in step with the code, delete what a change makes obsolete, commit as Aman Sanoj, and use a pull request.

The Developer dashboard can simulate each premium capability independently. Debug overrides live in device preferences and do not enter the purchase ledger or the cloud save. Resetting them leaves Google Play ownership intact.

Android supplies the startup splash until Flutter has resolved the saved theme and initialized the application. Notification reminders use Android's inexact alarms and the monochrome launcher symbol. The game reconciles reminders on state changes and resume. Android controls permission and delivery timing.
An available free spin is advertised on Home. An interrupted spin with a saved pending prize can still resume automatically.

## Screenshot collection

With the Pathwise debug app installed on a running Pixel_8, run
`uv run tool/capture_all_screens.py` from the repository. The collector uses
Android accessibility labels for the installed app's navigation. Flutter
fixtures use in-memory saves and simulated services to capture results, rewards,
recovery and other conditional states. The collection contains original PNGs
from both sources, independent 4 × 3 contact sheets for Pixel_8 and Flutter
(540 pixels per screenshot), and a manifest of capture failures. Unused cells
remain blank. Device captures are read-only: the collector does not spin the
wheel, buy items or watch ads.
The timestamped folder opens in Finder when the run finishes.

## Release performance checks

Use a disposable Android emulator or a test phone with the release APK. Repeat Home → Journey → fling both directions → Store → Progress → Home. Collect `adb shell dumpsys meminfo com.shenmareparas.pathwise` on Home between loops. Compare steady-state PSS and swap alongside process identity. Use Flutter frame timing or SurfaceFlinger for the Flutter surface. A zero frame count from gfxinfo cannot establish smoothness.

For the Play listing, use reviewed Android captures. Keep generated marketing exports outside the runtime asset directories.
