# Pathwise agent guide

This is the single canonical instruction file for every coding agent (Kiro, Codex, Antigravity and others). Tool-specific files only point here.

Pathwise is a published, Android-only, local-first Flutter route-puzzle game by Tabletop Games. Draw one path from checkpoint 1 through every tile, visiting the numbers in order.

## Product policy

- **Android only.** Do not build, test, investigate or modify iOS. Do not add iOS CI jobs or iOS code paths. The `ios/` directory is dormant scaffolding excluded from analysis; see [development](https://tabletop-games.github.io/Pathwise/development/development/#android-only).
- **Offline-capable.** Daily Challenge, Time Attack, tutorials, every coin purchase and every campaign level that is installed work without a network. The first 10,000 campaign levels ship in the APK; later levels download once, in packs, and then stay. Reaching a pack that is not installed says that it needs a connection and never blocks other modes. Ads, Google Play Billing, Play Games (sign-in and cloud save) and pack downloads need connectivity, and they fail gracefully. `ConnectivityService` is the only place that decides whether the device is online; screens never probe the network. Gameplay never waits for a network feature.
- **No hosted backend.** Do not add Cloud Run, Firestore, custom APIs, paid hosting, domains or backend-issued identities. The campaign packs are static, signed, immutable files on free public hosts (jsDelivr and UNPKG over npm, GitHub Releases); see [catalogue publishing](https://tabletop-games.github.io/Pathwise/catalogue/catalogue-publishing/). Progress syncs through Google Play Games Saved Games ([cloud saves](https://tabletop-games.github.io/Pathwise/engineering/cloud-saves/)). The client is not tamper-proof and the docs say so.
- **Published on Google Play.** Preserve existing players’ progress, purchases and cloud saves. Check compatibility with shipped versions before changing save schemas, cloud envelopes, identifiers or generation rules. Add migration and regression coverage when needed. Keep format validation, corruption detection, transaction integrity and purchase restoration intact.
- Check the implementation and tests first. Human guides live in `content/` on `gh-pages`. Use a local worktree or [the documentation](https://tabletop-games.github.io/Pathwise/). Never infer product rules from old tests.
- **Puzzle quality is logical structure, not counts.** A board is accepted only when it has one solution, logic can solve it without guessing, and every wall formation, ice cell and gate changes how it is solved. Never raise difficulty by adding walls, mechanics or cells, or by removing checkpoints. Change the generator only together with the puzzle engine guide, the tests in `test/domain/`, and `generationVersion` if boards change. The campaign is a catalogue produced by `tool/validate_catalogue.dart` ([catalogue production](https://tabletop-games.github.io/Pathwise/catalogue/catalogue-production/)). A generator change affects only levels produced after it; published packs never change, and an engine change that would make them wrong is a `gameplayRulesVersion` bump. Never weaken a gate, accept a downgraded or fallback board, or relax a test to meet an acceptance target; a level that cannot be built stays unresolved and is reported. See [puzzle engine](https://tabletop-games.github.io/Pathwise/engineering/puzzle-engine/).
- Do not invent economic rates or gameplay rules. Economy values live in `lib/model/economy.dart`, `lib/model/journey.dart` and `lib/model/progression.dart`. Keep chapter rewards indexed by the chapter being claimed. Simulate continuing pack releases by default and use `--live` to test the manifest ceiling. Research mastery and visual theme mastery are separate. ThemeStage defines permanent cosmetic upgrades and their first-unlock pricing. Keep both optional. Star thresholds live in `lib/logic/star_rating.dart`.

## Design work

Before any substantial UI, UX, theme, artwork, animation or screen work, load the canonical skill [.agents/skills/pathwise-design/SKILL.md](.agents/skills/pathwise-design/SKILL.md) and the references it names. Codex and Antigravity discover `.agents/skills/` directly. Kiro discovers it through the adapter in `.kiro/skills/pathwise-design/`. Do not copy the skill into other files. Preserve the approved Achievements, Research and Boosts artwork and layouts. The artwork reference sets the edge, lighting and optical-size rules for the remaining illustrations.

## Architecture rules

- Dependency direction: views → ViewModels and `AppModel` → pure domain; services and storage sit beside `AppModel`. `lib/logic`, `lib/cloud` and `lib/model` (except `app_model.dart` and `app_themes.dart`) must not import `lib/views`, `lib/ui` or `AppModel`. `test/architecture/architecture_boundaries_test.dart` enforces this.
- Pure rules live in `lib/logic`, `lib/model` and `lib/cloud` and are unit-tested. Presentation coordination lives in `lib/viewmodels` (no `BuildContext`, no widgets). `AppModel` owns shared player state and persistence. Widgets stay declarative.
- A reward, spend or purchase uses a stable ledger ID, mutates state and persists in one `flush()`, and rolls back if the write fails. Never grant before the save succeeds.
- **The catalogue is immutable and signed.** Publish each pack in its own six-digit scoped npm package at `1.0.0`. Publish npm packs first, then one immutable pack-NNNNNN release per pack on Pathwise-Catalogue. Keep the original batch release and Latest pointer on Pathwise for build 15. Verify and promote both production manifest files together on Pathwise-Catalogue before publishing the signed npm manifest last. Never edit `accepted.bin`, overwrite a published pack, change a published manifest entry, or commit `signing.key` or any private key. `lib/catalogue/` is plain Dart that depends only on the engine's rules. `AppModel` reads campaign boards through `CampaignCatalogue` and never generates a campaign level when a catalogue is installed. A store build must bundle a production catalogue (`validate_catalogue check-release`) and be built with `PATHWISE_REQUIRE_PRODUCTION_CATALOGUE=true`.
- Keep puzzle seeds, checkpoint order and route semantics deterministic. Generation never reads the clock, and movement rules live only in `lib/logic/puzzle.dart`. Use named, seeded fixtures and fake clocks in tests.
- Use GameNavigation and ResourcePill for shared navigation and header counters. Check Journey against a nonzero system inset and verify both tab directions per [navigation guidance](.agents/skills/pathwise-design/references/gameplay-and-navigation.md).
- Keep pointer-only rendering inside the board's pointer layer.
- Keep monetization flags off by default. Use the Play internal track and AdMob test units before live services. Never commit signing keys, service-account credentials or purchase tokens.
- Preserve R8 optimisation. Add a keep rule only for a diagnosed problem, scoped to the class or member.
- Keep the application IDs `com.shenmareparas.pathwise` (release) and `com.shenmareparas.pathwise.debug`.
- Keep GPL-3.0 notices, the upstream Chess attribution and the Bricolage Grotesque OFL notice.

## Verification

Run before every commit, and expect CI to run the same:

```sh
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze --no-pub
flutter test --no-pub
dart run tool/economy_simulation.dart
dart run tool/validate_catalogue.dart modes --daily 30 --attack 10
# CI also produces, signs and verifies a small development catalogue with the same tool (see verify.yml)
```

Release-affecting changes also need the Android debug APK, the minified release APK and AAB, and the R8 checks in [the release checklist](https://tabletop-games.github.io/Pathwise/development/release/). Analyzer infos fail CI. Do not use `continue-on-error` for a correctness check. Do not claim a build, test or emulator run that did not happen.

## Keep the repository in step with the code

A change is not finished until the repository matches it. When you add, change or remove a feature:

1. Link a companion `gh-pages` PR for product, tooling, release or design changes. Update the relevant MDX, run `npm run reference` with GAME_DIR pointing at this checkout and inspect the diff. Publish compatible replacements before removing old paths.
2. Update this file and the design skill if a rule or reusable principle changed.
3. Update or rewrite the affected tests. Delete tests of removed behaviour. Do not weaken a test to make it pass; a failing test that finds a real defect stays.
4. Delete superseded code, orphaned assets, unused dependencies and unused tooling.
5. Delete completed or superseded plans and specifications. Do not leave finished `.kiro/specs`, audit reports or implementation notes behind.
6. Check that Markdown links resolve and that no document contradicts the code.

Do not add a new audit report or historical document for each task. History belongs in Git, commit messages and pull requests. Do not create `archive`, `old`, `backup` or `deprecated` directories.

## Git

- Commit as **Aman Sanoj** `<72658023+amansanoj@users.noreply.github.com>`. Set it locally (`git config --local user.name`, `user.email`) and check `git var GIT_AUTHOR_IDENT` and `git var GIT_COMMITTER_IDENT`. No agent identities, bot addresses or co-author trailers.
- Work on a branch, open a pull request into `main`, and never force-push or rewrite shared history. Do not merge your own pull request unless asked.
- Never commit credentials. CI scans tracked files for private keys and tokens.

For Android startup changes: Decode board surfaces, medallions, mechanics and both gate states alongside local startup work. Resolve the equipped tip before presenting Home. Keep Journey scenery and Fortune Wheel painter assets scoped to those features. Yield between Android sound batches. Never wait for network services to accept a Play tap. On a cold launch, tap Play once on the first Home frame and check the first puzzle frame for an artwork swap. See [the design system](https://tabletop-games.github.io/Pathwise/design/design-system/#first-playable-frame) and run `test/widgets/startup_theme_test.dart` alongside the affected flows.

## Runtime checks

For changes to Journey image ownership or routing, exercise repeated tab transitions and verify cleanup after leaving the last map. See [performance checks](https://tabletop-games.github.io/Pathwise/development/development/#release-performance-checks).
