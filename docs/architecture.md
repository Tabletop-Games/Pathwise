# Pathwise Architecture

Pathwise is a local-first, offline-capable Android route-drawing puzzle built with Flutter and `Provider`. This document describes the target MVVM architecture, dependency boundaries, state ownership, transaction integrity, persistence/cloud sync, and practical development rules.



---

## 1. Overall Architecture

Pathwise is organized into five strict layers:

1. **Views (`lib/views/`, `lib/ui/`)**: Declarative Flutter widgets, `CustomPainter`s, gesture collection, animations, accessibility, and palette application. Views delegate user intentions to ViewModels and observe state via `Provider` (`context.select`, `ValueListenableBuilder`, scoped tickers).
2. **ViewModels (`lib/viewmodels/`)**: Widget-free, `BuildContext`-free coordinators for the screens that need orchestration beyond `AppModel` calls: `HomeViewModel` (opening and leaving puzzles), `StreakViewModel` (freeze purchases, weekly history, Daily action), `TimeAttackViewModel` and `TimeAttackResults` (duration cards, start label, labelled run statistics), `CrateViewModel` (crate claims), `StatisticsSummary` (statistics and achievement summaries) and `store_viewmodel.dart` (pack ordering, local price comparisons and shortfall recommendations). Other screens call `AppModel` and the infrastructure services directly. Add a ViewModel when a view starts to accumulate service orchestration; do not add one that no view uses.
3. **Application State & Persistence Coordinator (`lib/model/app_model.dart`)**: Single coherent source of truth for shared player state (`Wallet`, `Progression`, `PlayStreak`, `UserPreferences`, `AchievementLedger`, results, unlocks, cosmetics, entitlements) and atomic snapshot persistence (`flush()`).
4. **Domain & Pure Logic (`lib/model/`, `lib/logic/puzzle*.dart`, `lib/logic/engine/`, `lib/logic/game_controller.dart`, `lib/logic/star_rating.dart`, `lib/logic/mechanic_tutorials.dart`, `lib/logic/ad_frequency.dart`, `lib/cloud/cloud_save_format.dart`)**: Pure Dart rules for puzzle generation/solving, route validation, Economy 2.0 payouts, star ratings, and cloud sync planning.
5. **Repositories & Infrastructure Services (`lib/catalogue/`, `lib/logic/catalogue_runtime.dart`, `lib/logic/game_state_storage.dart`, `lib/cloud/`, `lib/logic/ad_service.dart`, `lib/logic/billing_service.dart`, `lib/logic/connectivity_service.dart`, `lib/logic/achievement_sync.dart`, `lib/logic/attack_clock.dart`, `lib/logic/play_games.dart`, `lib/logic/update_service.dart`)**: Local storage, the campaign catalogue (packs, manifest, downloads), Play Games Saved Games, AdMob, Google Play Billing, connectivity probing, native elapsed clock, and Play In-App Updates.

```mermaid
flowchart TD
    V["Views & Painters (lib/views, lib/ui)"] --> VM["Feature ViewModels (lib/viewmodels)"]
    VM --> AM["AppModel (Shared Player State & Snapshot Writer)"]
    VM --> SVC["Infrastructure Services (Ads, Billing, Connectivity, PlayGames, Updates)"]
    AM --> DOM["Pure Domain & Rules (lib/model, Puzzle, Solver, Generator)"]
    AM --> REPO["Persistence & Sync (GameStateStorage, CloudSyncService)"]
    REPO --> PLAT["Android Platform Channels & Plugins"]
    SVC --> PLAT
```

---

## 2. Dependency Direction

- **Inward-only dependencies**: Views depend on ViewModels, `AppModel`, and UI helpers; ViewModels depend on `AppModel` and service interfaces; `AppModel` depends on domain models and storage/connectivity abstractions; pure domain models and `cloud_save_format.dart` have **zero** Flutter UI or platform dependencies.
- **No upward dependencies**: `lib/logic/` never imports `lib/views/`, `lib/ui/`, or `AppModel` (e.g., `AchievementSync` depends on `AchievementSyncTarget`, not `AppModel`). `lib/cloud/` never imports `lib/logic/` or `lib/model/`.
- **Automated enforcement**: `test/architecture/architecture_boundaries_test.dart` verifies import boundaries on every CI run.

```mermaid
flowchart LR
    Views["lib/views"] --> ViewModels["lib/viewmodels"]
    Views --> UI["lib/ui"]
    ViewModels --> AppModel["lib/model/app_model.dart"]
    ViewModels --> Services["lib/logic/*_service.dart"]
    AppModel --> Domain["Pure Domain (lib/model, puzzle*)"]
    AppModel --> Storage["GameStateStorage"]
    CloudSync["lib/cloud/cloud_sync_service.dart"] --> CloudFmt["cloud_save_format.dart"]
    CloudSync --> CloudProv["cloud_save_provider.dart"]
    Services --> Domain
```

---

## 3. State Ownership & Initialization

- **Application Initialization (`lib/main.dart`)**:
  - `main()` configures `PaintingBinding.instance.imageCache` (48 MiB / 200 entries), registers licenses, constructs `GameStateStorage`, `AttackClock`, `ConnectivityService`, `PreferencesKeyValueStore`, and `AppSession` (owning `CloudSyncService` and `AppModel`).
  - On Android, native launch screen stays visible while `initialize()` syncs `AttackClock` and loads `pathwise.save.v1` (schema 16).
  - `PathwiseRoot` provides `AppModel`, `ConnectivityService`, and `CloudSyncService`, and `PathwiseApp` provides `BillingService`, `AdService`, and `AchievementSync`.
- **Single Source of Truth**:
  - `AppModel` owns the authoritative in-memory `Wallet`, `Progression`, `PlayStreak`, hints, cosmetics, entitlements, and puzzle results. ViewModels never duplicate mutable balances or entitlements.
  - `AppSession.replaceModel(payload)` flushes the restored snapshot first and only swaps the active `AppModel` if `flush()` succeeds, disposing the previous `AppModel` post-frame.

---

## 3a. Campaign Catalogue

Campaign boards are not generated on the device. `lib/catalogue/` is plain Dart (it imports only the engine's rules) and holds:

- the binary format: `record.dart` (one level), `pack.dart` (header, block index, random access), `manifest.dart` (the signed list of packs) and `ed25519.dart` (signatures), specified in [catalogue-format.md](catalogue-format.md);
- `repository.dart`: `CampaignCatalogue`, the interface `AppModel` loads campaign boards through, and `PackCatalogue`, which serves levels from packs bundled in the APK and packs installed later. A level in an installed pack is one record read and decoded; the generator is never asked for it. A level in a missing pack raises `LevelUnavailable`, and nothing else stands in for it;
- `pack_store.dart`, `download.dart` and `sync.dart`: the on-device store (atomic installs in the no-backup folder), the mirror downloader (failover, resume, size and SHA-256 checks) and `CatalogueSync`, which downloads the next pack in the background when about 2,000 levels remain, once at a time, and again when the connection returns or the player asks.

`lib/logic/catalogue_runtime.dart` opens the catalogue at start-up and decides what a build may play. Store builds (`PATHWISE_REQUIRE_PRODUCTION_CATALOGUE=true`, and any release-mode build) play only a signed production catalogue and otherwise show a locked campaign. Debug builds with no catalogue bundled generate the campaign at run time, as before. `AppModel` takes a `CampaignCatalogue` and a `CatalogueSync`; it holds no pack logic. Daily Challenge and Time Attack always generate their boards with `PuzzleService`, so they never wait for a pack.

The packs are produced by `tool/validate_catalogue.dart` ([catalogue-production.md](catalogue-production.md)) and hosted as described in [catalogue-publishing.md](catalogue-publishing.md).

---

## 4. Gameplay Completion & Reward Flow

`Puzzle` defines grid topology and movement rules; `GameController` owns route edits, undo history, and hint highlights; `puzzle_solver.dart` certifies uniqueness; `PuzzleService` builds Daily and Time Attack boards in isolates and caches them, while campaign boards come from the catalogue (see [puzzle-engine.md](puzzle-engine.md) and section 3a). `PuzzleBoard` separates rendering into `board-layer`, `pointer-layer` (`_TipPainter` driven by `TipTracker` without `rejection` repaints), and `rejection-layer`.

```mermaid
sequenceDiagram
    participant U as Player
    participant PB as PuzzleBoard (View)
    participant AM as AppModel
    participant GC as GameController
    participant ST as GameStateStorage
    participant CS as CloudSyncService

    U->>PB: Drag / Tap tile
    PB->>AM: begin(cell) / step(cell)
    AM->>GC: step(cell)
    GC-->>AM: RouteEdit.advance (complete == true)
    AM->>AM: Rate stars, compute Economy 2.0 coins, advance Journey/Streak
    AM->>AM: _wallet.add('clear/...') + _awardAchievements()
    AM->>ST: flush() -> atomic JSON snapshot save
    ST-->>AM: saved == true
    AM-->>CS: onPersisted(decodedSnapshotCopy)
    AM-->>PB: notifyListeners()
```

---

## 5. Purchase & Transaction Flow

All coin debits, ad rewards, and Google Play purchases use stable, idempotent ledger IDs (`purchase/<sha256>`, `ad/<id>`, `crate-ad/<receipt>`, `journey/multiplier/<level>`, `tip/<name>`, `theme/<name>`). Async ad/purchase mutations roll back in-memory state if `flush()` fails, and `applyVerifiedPurchase` rejects mutations when `storageError` is active.

```mermaid
sequenceDiagram
    participant V as StoreView
    participant BS as BillingService
    participant CS as CloudSyncService
    participant AM as AppModel

    V->>BS: buy(product)
    BS->>CS: readyForConsumable() -> prepareForPurchase()
    CS-->>BS: signedIn & synced
    BS->>BS: Google Play sheet + RSA verifyPlayPurchase()
    BS->>AM: applyVerifiedPurchase(grant, coins, entitlements)
    AM->>AM: flush() (rollback if storage fails)
    AM-->>BS: persisted == true
    BS->>CS: beforeConsume() -> syncNow()
    BS->>BS: consumePurchase() / completePurchase()
```

---

## 6. Local Persistence & Cloud Synchronization

The device save (`pathwise.save.v1`, schema 16) is authoritative for offline gameplay. `CloudSyncService` runs serialized passes (`_lock`), compares `economyDigest` and `payloadDigest` against `CloudBase`, merges only `progressKeys` automatically, and prompts the player via `CloudChoiceWatcher` when both devices modified economy.

```mermaid
flowchart TD
    L["Local Mutation (AppModel.flush)"] --> S["GameStateStorage.save (SharedPreferencesAsync)"]
    S -->|success| P["onPersisted(decodedCopy)"]
    P --> CS["CloudSyncService.localChanged"]
    CS -->|economy changed| U["2s Urgent Sync"]
    CS -->|progress only| D["20s Debounced Sync"]
    U --> PASS["Serialized Sync Pass (_lock)"]
    D --> PASS
    PASS --> PLAN{"planSync(base, local, remote)"}
    PLAN -->|PlanNone| IDLE["Mark Synced & Idle"]
    PLAN -->|PlanUpload| UP["Write CloudEnvelope v5"]
    PLAN -->|PlanApply| APP["Backup Local -> AppSession.replaceModel"]
    PLAN -->|PlanAskUser| CONF["CloudSyncStatus.conflict -> Player Choice"]
```

---

## 7. View Interaction

Views forward user intentions to `AppModel`, a ViewModel or an infrastructure service and render the typed result, without embedding economy formulas. Rewarded videos follow one shape everywhere: the view asks `AdService` to show a video with a reward callback, the callback applies one ledger-ID transaction through `AppModel` and persists it, and the view reports the outcome. High-frequency timers (Fortune Wheel cooldown, active boost countdowns, the star bar) live in leaf widgets so a tick never rebuilds a screen.

```mermaid
sequenceDiagram
    participant V as View
    participant AM as AppModel
    participant AD as AdService

    alt Coin purchase
        V->>AM: buy (balance check, ledger debit, flush)
        AM-->>V: success or failure
    else Rewarded video
        V->>AD: prepare() / watchVideo(rewardCallback)
        AD->>AM: rewardCallback(receipt) -> flush()
        AM-->>AD: persisted
        AD-->>V: shown and granted
    end
```

---

## 8. Navigation, Lifecycle & Performance Boundaries

- **Lifecycle**: `PathwiseRoot` observes `AppLifecycleState` to pause/resume `ConnectivityService` and trigger `cloud.syncNow()` on backgrounding. `PathwiseApp` manages `AttackClock` sync, `AchievementSync.foreground`, and midnight `dayCheck`.
- **Android-only**: Dormant iOS/StoreKit code is prohibited (`test/architecture/architecture_boundaries_test.dart` enforces this).
- **Performance**:
  - `PuzzleBoard` isolates pointer motion in `_TipPainter` and rejection flashes in `_RejectionPainter`.
  - Flutter’s image cache has a 48 MiB budget and a 200-entry limit. The painter cache is separate. Each Journey route retains its scenery until disposal. The last route releases decoded Journey images and detaches pending loads. A generation check discards stale frames if a new visit starts during decoding. Each map also disposes its own recorded pictures.
  - Journey node sprites use `cacheWidth` to cap decoded bitmap memory.

---

## 9. Practical Rules for Future Development

1. **Never put business rules or economy math in `lib/views/`**. Put them in `AppModel` or the pure domain, and keep any ViewModel `BuildContext`-free.
2. **Never add Flutter UI or `AppModel` imports to `lib/model/` (except `app_model.dart`/`app_themes.dart`), `lib/cloud/`, or `lib/logic/`**. Run `flutter test test/architecture` to verify.
3. **Preserve `AppModel` as the single source of truth** for balances, inventory, cosmetics, and entitlements. Never copy mutable balances into ViewModels.
4. **Keep async transactions atomic**: any new `AppModel` reward or purchase persisted via `flush()` must guard against `storageError` and roll back in-memory mutations if `flush()` fails.
5. **Scope timers and `context.select` to leaf widgets** so countdowns and pointer updates never rebuild entire screens.
6. **Guard every `await` in `State` classes** with `if (!mounted) return;` and reset `_busy` flags in `try/finally`.
