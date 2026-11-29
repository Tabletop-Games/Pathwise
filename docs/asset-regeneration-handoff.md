# Asset regeneration handoff

Inventory for whoever regenerates Pathwise artwork. It lists what exists, what the UI now asks for, and what must not change. It has no image prompts. Screens request art by meaning through `SemanticAsset` in `lib/ui/art/game_assets.dart`, so a new file replaces a path there (or in the table below) and no screen code changes.

## Counts

| Measure | Count |
| --- | --- |
| Existing non-Journey assets in use, to regenerate | 55 (22 `ui`, 10 `resources`, 19 `tips`, 4 `biomes`) |
| `SemanticAsset` registry entries | 72 |
| Registry entries backed by an existing file | 48, mapping to 32 distinct files (all of `ui` and `resources`) |
| Placeholder-backed registry entries (resolve to `assets/placeholders/transparent.png`) | 24 |
| Newly required semantic assets added in the second refinement pass | 18 |
| Newly required semantic assets added earlier | 6 (`momentum`, `researchMomentum`, four mechanic emblems) |
| Journey assets, untouched | 20 |

Registry entries that share a file today (for example `achievementStreak` and `streakFlame` both use `flame.webp`) are listed per ID in the registry tables. Giving them distinct art later only needs a path change in the enum.

## Defaults and conventions

- Format: WebP for existing files. Keep the same format and the same path unless a row says otherwise (regenerate in place).
- Aspect ratio 1:1 and source size 192x192 for every `ui`, `resources` and `tips` file. Biomes are 2:1 at 640x320.
- Transparency required: yes for `ui`, `resources` and `tips` (no background, soft edge on transparent). No for `biomes` (full-bleed).
- Must preserve unchanged: no, for every asset in this file. Only `assets/art/journey/*` must stay unchanged.
- Display sizes are logical pixels as used in code today (`SemanticAssetImage(size:)`, `GameArt(size:)`). Art is shown square with `BoxFit.contain`.
- Placeholder column: `none` means the ID already has its own file. `transparent` means the ID resolves to `assets/placeholders/transparent.png` and the screen draws a vector fallback.
- Small gameplay variant: only needed where art is drawn on the board or at 24px or less. Marked in the last column.

## UI art (`assets/art/ui`), 22 files, existing, regenerate

| Semantic ID | Current source and final path | Placeholder | Feature and screen | Meaning | Must differ from | Display size | Gameplay variant |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `streakFlame`, `achievementStreak` | `assets/art/ui/flame.webp` | none | Streak screen, Daily result, Home, Achievements | Daily play streak | `momentum` (reward), `boost` (bolt) | 84, 40, 20 | No |
| `freeze` | `assets/art/ui/freeze.webp` | none | Streak screen, weekly row, Daily result | Streak Freeze that protects a missed day | `streakFlame`, `lock` | 40, 24 | No |
| `dailyChallenge`, `researchFortune` | `assets/art/ui/daily.webp` | none | Home Daily card, Streak, Research | Calendar of the Daily puzzle | `timeAttack` | 28 to 56 | No |
| `timeAttack`, `achievementTime`, `researchEfficiency` | `assets/art/ui/timer.webp` | none | Home Time Attack card, Time Attack and results, Achievements | Countdown clock for timed play | `dailyChallenge` | 28 to 56 | No |
| `fortuneWheel` | `assets/art/ui/wheel_ticket.webp` | none | Home Fortune card, Fortune Wheel | Free spin ticket for the wheel | `supplyCrate`, `mysteryDiscovery` | 40 to 72 | No |
| `videoReward` | `assets/art/ui/video_reward.webp` | none | Every "watch" button (Store, Fortune, crates, hints, boosts) | Rewarded video | `check` | 22 | Yes, 16 to 22 px legible |
| `mysteryDiscovery` | `assets/art/ui/gift.webp` | none | Store Discovery, reward dialogs | Surprise reward | `supplyCrate`, `treasureClosed` | 28 to 56 | No |
| `achievementProgress`, `researchScout` | `assets/art/ui/compass.webp` | none | Home Journey card, Achievements, Research | Journey and level progress | `achievementTrophy` | 28 to 56 | No |
| `achievementSkill`, `researchGolden`, `check` | `assets/art/ui/check.webp` | none | Skill achievements, Research, completion marks | Verified or completed | `lock` | 20 to 28 | Yes, 20 px |
| `achievementCollection`, `themesForever` | `assets/art/ui/themes_forever.webp` | none | Achievements, Store Themes Forever offer | Theme and tip collection | `premium` | 40 to 56 | No |
| `achievementResearch` | `assets/art/ui/research.webp` | none | Research tab, Achievements | Research lab | `researchTuning` | 28 to 40 | No |
| `achievementTrophy` | `assets/art/ui/trophy.webp` | none | Results, Milestones, Streak, Settings | Trophy for high achievements and records | `researchMastery` | 28 to 56 | No |
| `researchMastery` | `assets/art/ui/achievement.webp` | none | Research, Achievements | Medal for mastery and badges | `achievementTrophy` | 28 to 40 | No |
| `researchTuning`, `boostGeneric` | `assets/art/ui/boost.webp` | none | Boosts tab, Research, active strip | Generic energy bolt | `boostQuickCharge` and the other boost art | 16 to 40 | No |
| `boostQuickCharge` | `assets/art/ui/boost_2x_fast.webp` | none | Boosts tab, Store, Puzzle HUD | 2x coins for 5 minutes | `boostEndurance` | 34 to 42 | No |
| `boostEndurance` | `assets/art/ui/boost_2x_long.webp` | none | Boosts tab | 2x coins for 15 minutes | `boostQuickCharge` | 34 to 42 | No |
| `boostPowerSurge` | `assets/art/ui/boost_3x.webp` | none | Boosts tab | 3x coins for 5 minutes | 2x and 4x art | 34 to 42 | No |
| `boostRoyalRush` | `assets/art/ui/boost_4x.webp` | none | Boosts tab | 4x coins for 3 minutes | 3x art | 34 to 42 | No |
| `premium` | `assets/art/ui/premium.webp` | none | Store Premium card | Premium upgrade crown | `themesForever`, `removeAds` | 48 to 72 | No |
| `removeAds` | `assets/art/ui/remove_ads.webp` | none | Store Remove Ads card | Ad-free play | `premium` | 48 to 72 | No |
| `store`, `researchProcurement` | `assets/art/ui/store.webp` | none | Home Store entry, Store header, Research | Shop | `supplyCrate` | 28 to 56 | No |
| `lock` | `assets/art/ui/lock.webp` | none | Locked cards, themes, achievements | Locked content | `freeze`, `check` | 16 to 28 | Yes, 16 px |

## Resource art (`assets/art/resources`), 10 files, existing, regenerate

| Semantic ID | Current source and final path | Placeholder | Feature and screen | Meaning | Must differ from | Display size | Gameplay variant |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `coin`, `researchMagnet` | `assets/art/resources/coin.webp` | none | Every coin balance chip, Fortune prizes, results, falling coins | One coin | `coinPackStarter` and other stacks | 16 to 40 | Yes, 16 to 18 px (balance chip), also preloaded at 96 px for the board |
| `coinPackStarter`, `researchSavings` | `assets/art/resources/coin_stack_1.webp` | none | Store 500 coin pack, Research | Smallest coin pack | Stacks 2 to 5, ascending size | 48 to 72 | No |
| `coinPackBronze` | `assets/art/resources/coin_stack_2.webp` | none | Store 1250 coin pack, Research list | Second coin pack | Stacks 1 and 3 | 48 to 72 | No |
| `coinPackSilver`, `researchSpecialist` | `assets/art/resources/coin_stack_3.webp` | none | Store 3000 coin pack | Third coin pack | Stacks 2 and 4 | 48 to 72 | No |
| `coinPackGold` | `assets/art/resources/coin_stack_4.webp` | none | Store 7500 coin pack | Fourth coin pack | Stacks 3 and 5 | 48 to 72 | No |
| `coinPackDiamond` | `assets/art/resources/coin_stack_5.webp` | none | Store 18000 coin pack | Largest coin pack | Stack 4 | 48 to 72 | No |
| `hint` | `assets/art/resources/hint.webp` | none | Puzzle hint button, Store, rewards | A hint charge | `check`, `mysteryDiscovery` | 24 to 56 | Yes, 24 px on the hint button |
| `supplyCrate`, `achievementSupply`, `researchHunter` | `assets/art/resources/crate.webp` | none | Falling crate, Research, Achievements, Supplies | Supply crate | `treasureClosed` | 40 to 80 | No |
| `treasureClosed` | `assets/art/resources/chest_closed.webp` | none | Journey chapter treasure, claim dialogs | Unclaimed chapter treasure | `supplyCrate`, `treasureOpen` | 40 to 96 | No |
| `treasureOpen`, `researchCollector` | `assets/art/resources/chest_open.webp` | none | Treasure claimed, reward dialogs | Claimed treasure | `treasureClosed` | 40 to 96 | No |

## Path tips (`assets/art/tips`), 19 files, existing, regenerate

Tips are the equippable path markers. Each file is used in two ways: a catalogue and preview image (`TipArtwork`, 40 to 72 px, in Store, Settings, Home hero) and the live marker on the board (`tip_art.dart` painter).

- Source path and final path: `assets/art/tips/<id>.webp`, IDs `bee cat classic crystal dog dragon flame fox frog ghost panda penguin phoenix rabbit robot rocket star turtle ufo`.
- Placeholder: none. A missing file already falls back to a vector painter.
- Aspect ratio 1:1 at 192x192, transparent background required.
- Meaning: the animal, object or creature the player equips as their route marker. `classic` is the default plain marker.
- Must differ from: each other by silhouette, since they are shown as a single flat shape at about 20 to 32 px on the board and as a concealed single-colour silhouette (`BlendMode.srcIn`) in the Store before they are discovered. Silhouettes must stay readable as one colour.
- Small gameplay variant: yes. Required at board scale, 20 to 32 px, with a thicker outline and less internal detail than the 72 px catalogue art.
- Anchor: the visible art must be centred horizontally and fill the canvas vertically within the bounds recorded in `tipVisibleVerticalBounds` (`lib/ui/art/game_assets.dart`), for example `classic` 0.040 to 0.960, `bee` 0.010 to 0.990, `dog` 0.135 to 0.865. Discovery reveals the tip bottom to top using those numbers, so new art must keep the same vertical extent or the table must be updated with it.
- Extra uses outside the catalogue: `rabbit.webp` appears as a Play Games sign-in fallback in `play_games_view.dart`, and `crystal.webp` represents the Collector achievement in `settings_view.dart`.

## Biomes (`assets/art/biomes`), 4 files, existing, regenerate

| Semantic ID | Current source and final path | Placeholder | Feature and screen | Meaning | Must differ from | Display size | Gameplay variant |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Ocean biome (`BiomeKind.ocean`) | `assets/art/biomes/ocean.webp` | none | Home hero card, Settings theme preview | Water environment for 6 themes | Other biomes by dominant hue | Card width x about 160, 2:1 source 640x320 | No |
| Forest biome (`BiomeKind.forest`) | `assets/art/biomes/forest.webp` | none | Same | Woodland environment for 4 themes | Same | Same | No |
| Winter biome (`BiomeKind.winter`) | `assets/art/biomes/winter.webp` | none | Same | Snow environment for 6 themes | Same | Same | No |
| Desert biome (`BiomeKind.desert`) | `assets/art/biomes/desert.webp` | none | Same | Sand environment for 7 themes | Same | Same | No |

Biome art sits under a text scrim on the left, so keep the left third low in detail. Transparency is not required.

## New semantic assets (no art yet), 24

All 24 currently resolve to `assets/placeholders/transparent.png` and show a vector fallback. Create them as new files and change only the enum path.

| Semantic ID | Current source | Intended final path | Placeholder | Feature and screen | Meaning | Must differ from | Aspect, transparency | Display size | Gameplay variant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `momentum` | none | `assets/art/ui/momentum.webp` | transparent | Not yet shown by a screen; reserved for reward rows | Momentum, bonus coins on every fifth first clear | `streakFlame` (daily streak) and `boost` bolt | 1:1, 192x192, yes | 24 to 40 | No |
| `researchMomentum` | none | `assets/art/ui/research_momentum.webp` | transparent | Research tab | Momentum research item | `momentum` (reward) and `researchTuning` | 1:1, 192x192, yes | 28 to 40 | No |
| `mechanicWalls` | none | `assets/art/ui/mechanic_walls.webp` | transparent | Mechanic tutorial view | Walls block connections between tiles | The other three mechanics | 1:1, 192x192, yes | 40 to 72 | No |
| `mechanicIce` | none | `assets/art/ui/mechanic_ice.webp` | transparent | Same | Ice carries the path straight ahead until a normal tile | Walls, gate, portal | 1:1, 192x192, yes | 40 to 72 | No |
| `mechanicGate` | none | `assets/art/ui/mechanic_gate.webp` | transparent | Same | Key and gate: a gate opens after its key tile is visited | Walls, ice, portal | 1:1, 192x192, yes | 40 to 72 | No |
| `mechanicPortal` | none | `assets/art/ui/mechanic_portal.webp` | transparent | Same | Portal that links two tiles | Walls, ice, gate | 1:1, 192x192, yes | 40 to 72 | No |

### Added in the second refinement pass (18)

Same conventions as above: 1:1, 192x192, transparent, WebP under `assets/art/ui/`, regenerate: new file, new: yes, must preserve unchanged: no. The screen draws a vector icon until the file exists.

| Semantic ID | Current source | Intended final path | Placeholder | Feature and screen | Meaning | Must differ from | Display size |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `boostsNavigation` | none | `assets/art/ui/boosts_nav.webp` | transparent | Home Boosts tile, empty inventory panel | The Boosts area as a whole | Every single boost (`boostQuickCharge` and others) and `researchTuning` | 30, 72 |
| `achievementCampaign` | none | `assets/art/ui/achievement_campaign.webp` | transparent | Achievements, puzzles solved | Solving campaign and Daily puzzles | `achievementProgress` (Journey compass) | 40 |
| `achievementStarTier1` | none | `assets/art/ui/achievement_star_1.webp` | transparent | Achievements, three-star mastery up to 20 levels | Early star mastery | Tiers 2 and 3 | 40 |
| `achievementStarTier2` | none | `assets/art/ui/achievement_star_2.webp` | transparent | Same, 21 to 1,000 levels | Mid star mastery | Tiers 1 and 3 | 40 |
| `achievementStarTier3` | none | `assets/art/ui/achievement_star_3.webp` | transparent | Same, above 1,000 levels | Top star mastery | Tiers 1 and 2 | 40 |
| `achievementHintFree` | none | `assets/art/ui/achievement_hint_free.webp` | transparent | Achievements, solves without hints | Solving without hints | `hint` | 40 |
| `achievementPrecision` | none | `assets/art/ui/achievement_precision.webp` | transparent | Achievements, first-try solves | Solving on the first attempt | `achievementHintFree` | 40 |
| `achievementDaily` | none | `assets/art/ui/achievement_daily.webp` | transparent | Achievements, Daily counts below 30 | Playing the Daily Challenge | `achievementStreak` (flame) | 40 |
| `achievementTimeAttackFirst` | none | `assets/art/ui/achievement_attack_first.webp` | transparent | Achievements, finish a Time Attack run | First Time Attack run | Score tiers | 40 |
| `achievementTimeAttackTier1` | none | `assets/art/ui/achievement_attack_1.webp` | transparent | Achievements, Time Attack score up to 300 | Quick Draw tier | Tiers 2 and 3 | 40 |
| `achievementTimeAttackTier2` | none | `assets/art/ui/achievement_attack_2.webp` | transparent | Same, score up to 600 | Speed Solver tier | Tiers 1 and 3 | 40 |
| `achievementTimeAttackTier3` | none | `assets/art/ui/achievement_attack_3.webp` | transparent | Same, score above 600 | Time Lord tier | Tiers 1 and 2 | 40 |
| `achievementThemes` | none | `assets/art/ui/achievement_themes.webp` | transparent | Achievements, theme collection | Owning themes | `themesForever` | 40 |
| `achievementPathTips` | none | `assets/art/ui/achievement_path_tips.webp` | transparent | Achievements, path tip collection | Owning path tips | `pathTipsForever` | 40 |
| `achievementCrates` | none | `assets/art/ui/achievement_crates.webp` | transparent | Achievements, Legendary crates | Collecting Legendary supply crates | `supplyCrate` | 40 |
| `pathTipsForever` | none | `assets/art/ui/path_tips_forever.webp` | transparent | Store Premium tab | Every current and future path tip | `themesForever`, `completeCosmetics` | 40, 48 |
| `completeCosmetics` | none | `assets/art/ui/complete_cosmetics.webp` | transparent | Store Premium tab | Every theme and every path tip | `themesForever`, `pathTipsForever`, `completePremium` | 40 |
| `completePremium` | none | `assets/art/ui/complete_premium.webp` | transparent | Store Premium tab, featured card | Every cosmetic and no banner or exit ads | `premium`, `completeCosmetics` | 48 |

`achievementDaily` and `achievementStreak` are used by the Daily achievements (target below 30 and 30 or more). Daily and streak achievements must read differently.

New files under `assets/art/ui/` are covered by the existing `assets/art/ui/` entry in `pubspec.yaml`. "Must preserve unchanged": no.

## Registry entries that share a file

These IDs are distinct meanings drawn from one file today. Distinct art is optional and improves clarity.

| Shared file | IDs |
| --- | --- |
| `flame.webp` | `streakFlame`, `achievementStreak` |
| `timer.webp` | `timeAttack`, `achievementTime`, `researchEfficiency` |
| `check.webp` | `check`, `achievementSkill`, `researchGolden` |
| `compass.webp` | `achievementProgress`, `researchScout` |
| `coin.webp` | `coin`, `researchMagnet` |
| `crate.webp` | `supplyCrate`, `achievementSupply`, `researchHunter` |
| `chest_open.webp` | `treasureOpen`, `researchCollector` |
| `coin_stack_1.webp` | `coinPackStarter`, `researchSavings` |
| `coin_stack_3.webp` | `coinPackSilver`, `researchSpecialist` |
| `themes_forever.webp` | `achievementCollection`, `themesForever` |
| `daily.webp` | `dailyChallenge`, `researchFortune` |
| `store.webp` | `store`, `researchProcurement` |
| `boost.webp` | `researchTuning`, `boostGeneric` |

## Expanded inventory by feature

Everything below is covered by the tables above. It restates the semantic IDs by feature so an artist can find every slot a screen asks for. "Existing" means the registry points at a bundled file. "Placeholder" means it resolves to `assets/placeholders/transparent.png`.

### Research items (13, one ID each)

Shown at 38 px in the Research lab. Each ID is distinct even where two share a file today.

| Semantic ID | Existing file | Placeholder | Regenerate | New |
| --- | --- | --- | --- | --- |
| `researchMagnet` | `assets/art/resources/coin.webp` | no | yes | no |
| `researchGolden` | `assets/art/ui/check.webp` | no | yes | no |
| `researchFortune` | `assets/art/ui/daily.webp` | no | yes | no |
| `researchMastery` | `assets/art/ui/achievement.webp` | no | yes | no |
| `researchHunter` | `assets/art/resources/crate.webp` | no | yes | no |
| `researchCollector` | `assets/art/resources/chest_open.webp` | no | yes | no |
| `researchEfficiency` | `assets/art/ui/timer.webp` | no | yes | no |
| `researchSavings` | `assets/art/resources/coin_stack_1.webp` | no | yes | no |
| `researchMomentum` | none | yes | new file | yes |
| `researchSpecialist` | `assets/art/resources/coin_stack_3.webp` | no | yes | no |
| `researchTuning` | `assets/art/ui/boost.webp` | no | yes | no |
| `researchProcurement` | `assets/art/ui/store.webp` | no | yes | no |
| `researchScout` | `assets/art/ui/compass.webp` | no | yes | no |

### Boosts (4 plus navigation)

`boostQuickCharge`, `boostEndurance`, `boostPowerSurge`, `boostRoyalRush` (existing, `assets/art/ui/boost_*.webp`, 42 and 52 px, regenerate, must differ by multiplier) and `boostGeneric` (existing, `boost.webp`). `boostsNavigation` is new and a placeholder.

### Achievements

The Achievements screen uses `semanticAssetForNativeAchievement` (`lib/ui/art/game_assets.dart`): one ID per group, with three star tiers and three Time Attack tiers plus a first-run ID. Existing group art is `achievementTrophy`, `achievementStreak`, `achievementResearch` and `achievementSupply`. The new IDs are in the table above. `achievementSkill`, `achievementProgress`, `achievementCollection` and `achievementTime` remain for the Pathwise milestone categories.

### Store, premium and coin packs

| Product | Semantic ID | Existing file | Placeholder |
| --- | --- | --- | --- |
| Premium | `premium` | `assets/art/ui/premium.webp` | no |
| Remove Ads | `removeAds` | `assets/art/ui/remove_ads.webp` | no |
| Themes Forever | `themesForever` | `assets/art/ui/themes_forever.webp` | no |
| Path Tips Forever | `pathTipsForever` | none | yes, new |
| Complete Cosmetics | `completeCosmetics` | none | yes, new |
| Complete Premium | `completePremium` | none | yes, new |
| Coin packs (5) | `coinPackStarter` to `coinPackDiamond` | `coin_stack_1` to `coin_stack_5` | no |

### Path tips (19)

All 19 tips share the rules in the Path tips section: `classic bee cat crystal dog dragon flame fox frog ghost panda penguin phoenix rabbit robot rocket star turtle ufo`. Existing path and final path are both `assets/art/tips/<id>.webp`, placeholder none, regenerate yes, new no, with the board-scale variant.

### Completion and reward assets

Level complete, Daily complete and Time Attack results use existing IDs only: `coin` (earned card), `timeAttack`, `hint`, `achievementTrophy`, `streakFlame`, `freeze`, `check`, `videoReward` (Watch ad buttons), `mysteryDiscovery` and the tip, theme and boost art for the discovery card. They add no new files.

## Journey inventory (`assets/art/journey`), 20 files, must preserve unchanged

Do not edit, rename or regenerate. Aspect ratio, transparency and display size stay as they are, and no placeholder or gameplay variant applies. Used by the Journey map, Home preview and `GameAssetCache` preloads.

- Terrains (4, WebP): `ocean_terrain`, `forest_terrain`, `winter_terrain`, `desert_terrain`.
- Props (7): `prop_forest_trees.png`, `prop_forest_rocks`, `prop_winter_pine`, `prop_winter_ice`, `prop_ocean_palm`, `prop_desert_cactus`, `prop_signpost` (WebP unless noted).
- Isometric platforms and scenery (9, PNG): `iso_platform_completed`, `iso_platform_current`, `iso_platform_locked`, `iso_pedestal`, `iso_ruin_terrace`, `iso_ocean_cove`, `iso_forest_grove`, `iso_winter_glacier`, `iso_desert_mesa`.
