# Asset regeneration handoff

Inventory for the artwork-regeneration team. It lists every illustration the code asks for, what exists today, what must not change, and where one file still serves more than one place. It has no image prompts.

Sources of truth: `lib/ui/art/game_assets.dart` (`SemanticAsset`, lookup functions, `tipAssetPath`, `boostAssetPath`, `biomeAssetPath`, `tipVisibleVerticalBounds`), `lib/ui/game_art.dart` (`ArtKind`) and the call sites in `lib/views` and `lib/ui`. `lib/ui/art/control_art.dart` defines vector control glyphs only and needs no artwork.

## Counts

| Measure | Count |
| --- | --- |
| `SemanticAsset` entries | 68 |
| Entries that resolve to an existing file | 30 |
| Entries that resolve to the shared transparent placeholder (`isPlaceholder`), each a NEW required asset | 38 |
| Distinct existing files behind the 30 existing entries | 30 (28 to regenerate, 2 Journey chests to preserve). No two entries share a file. |
| Distinct existing non-Journey files in use, to regenerate | 52 (28 from `SemanticAsset` + `ui/compass.webp` via `ArtKind.levels` + 19 tips + 4 biomes) |
| Distinct non-Journey files in use but not behind any `SemanticAsset` | 24 (19 tips and 4 biomes through `tipAssetPath` and `biomeAssetPath`, plus `ui/compass.webp`) |
| Files to preserve unchanged | 22 (20 in `assets/art/journey/` + `chest_closed.webp` and `chest_open.webp`) |
| Art files on disk | 74 (52 to regenerate + 22 to preserve), plus `assets/placeholders/transparent.png`. None is unused. |
| `SemanticAsset` entries no screen reads yet | 7 (listed at the end) |

The 38 placeholder entries are 13 research items, 17 native achievement groups and tiers, 4 board mechanic emblems, 2 store products (`pathTipsForever`, `completeCosmetics`), `momentum` and `boostsNavigation`.

## Conventions

- Paths in the tables are relative to `assets/art/`. "same" means regenerate in place under the same name and format.
- Every file is 1:1 at 192x192 WebP with a transparent background, except biomes (2:1, 640x320, full-bleed, no transparency).
- Sizes are logical pixels read from the call sites. The art is drawn square with `BoxFit.contain`.
- Placeholder `transparent` means the entry resolves to `assets/placeholders/transparent.png` (1x1), so the slot is blank until art exists. Every such entry is a NEW asset: there is no source file, and the Final path column names the file to create. `none` means the entry already has its own file.
- Keep the main silhouette inside the central 80% of a square canvas unless the asset already has fitted bounds. Leave a clear outer margin for glows and shadows, and match silhouette weight across tiers. Journey files are excluded from this guidance.
- Small variant "yes" means the art is drawn at 24 px or less somewhere, so it needs a simplified version that reads at that size.
- Action values: `regenerate` (replace the existing file), `new` (create the file named in Final path), `PRESERVE` (do not touch).
- Replacing a file in place needs no code change. A new file needs only the path in the `SemanticAsset` enum to change.

## Preserve unchanged (Journey)

Do not edit, rename or regenerate these 22 files. They are referenced by `journey_landscape.dart`, `campaign_journey_view.dart`, `GameAssetCache` or the Home Journey preload. No placeholder, small variant or new version applies.

| Files | Notes |
| --- | --- |
| `journey/ocean_terrain.webp`, `forest_terrain.webp`, `winter_terrain.webp`, `desert_terrain.webp` | Terrains |
| `journey/prop_forest_trees.png`, `prop_forest_rocks.webp`, `prop_winter_pine.webp`, `prop_winter_ice.webp`, `prop_ocean_palm.webp`, `prop_desert_cactus.webp`, `prop_signpost.webp` | Props |
| `journey/iso_platform_completed.png`, `iso_platform_current.png`, `iso_platform_locked.png`, `iso_pedestal.png`, `iso_ruin_terrace.png`, `iso_ocean_cove.png`, `iso_forest_grove.png`, `iso_winter_glacier.png`, `iso_desert_mesa.png` | Isometric platforms and scenery |
| `resources/chest_closed.webp`, `resources/chest_open.webp` | Chapter treasure. Drawn by `campaign_journey_view.dart` through `ArtKind.treasure` and `ArtKind.treasureOpen`, so they count as Journey art. Also shown on Home (pending treasure banner, 32) and in the chapter reward dialog (74). |

## Semantic registry (68 entries)

### Streaks, daily play, rewards and supplies (13)

| ID | Source now | Final path | Action | Placeholder | Screens and features | Size | Meaning | Must differ from | Aspect, alpha | Small variant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `streakFlame` | `ui/flame.webp` | same | regenerate | none | Streak screen hero; Daily celebration; Home streak chip and recovery card (via `ArtKind.flame`) | 84; 80; 20, 44 | Daily play streak | `momentum`, `researchMomentum`, the Flame path tip (`tips/flame.webp`), bolt art (`boostGeneric`) | 1:1, yes | Yes, 20 px |
| `momentum` | none | `ui/momentum.webp` | new | transparent | No screen reads it yet | 24 to 40 (planned) | Bonus coins on every fifth first campaign clear | `streakFlame`, `boostGeneric`, `researchMomentum` | 1:1, yes | No |
| `freeze` | `ui/freeze.webp` | same | regenerate | none | Streak screen freeze card; weekly streak row (frozen day); Daily celebration when the streak is saved | 44; 22; 80 | Streak Freeze that protects a missed day | `streakFlame`, `lock` | 1:1, yes | Yes, 22 px |
| `dailyChallenge` | `ui/daily.webp` | same | regenerate | none | Home Daily card and Daily checkpoint result, through `SemanticAsset.dailyChallenge`; Statistics uses `ArtKind.calendar` | 22 to 74 | Daily Challenge calendar emblem | `fortuneWheel`, `researchFortune`, `timeAttack` | 1:1, yes | Yes, 22 px |
| `timeAttack` | `ui/timer.webp` | same | regenerate | none | Home Time Attack setup sheet; Time Attack results; also `ArtKind.timer` on Home card, restart dialog, Statistics | 48; 64; 22 to 56 | Time Attack mode clock | `boostEndurance` (hourglass-style long boost), `researchEfficiency`, `dailyChallenge` | 1:1, yes | Yes, 22 px |
| `fortuneWheel` | `ui/wheel_ticket.webp` | same | regenerate | none | Home Fortune Wheel card and wheel hub in the Fortune Wheel screen, through `SemanticAsset.fortuneWheel` | 30; 36 | Free spin ticket for the Fortune Wheel | `supplyCrate`, `mysteryDiscovery`, `dailyChallenge`, `researchFortune` | 1:1, yes | No |
| `supplyCrate` | `resources/crate.webp` | same | regenerate | none | Flying supply crate overlay; Supply crate dialog | 52; 84 | Collectible supply crate | `treasureClosed` (Journey chapter treasure), `achievementCrates`, `mysteryDiscovery` | 1:1, yes | No |
| `treasureClosed` | `resources/chest_closed.webp` | same | PRESERVE | none | ID unused. File is drawn through `ArtKind.treasure`: Journey map, Home pending treasure banner, chapter reward dialog | 32 to 74 | Unclaimed chapter treasure | `supplyCrate`, `treasureOpen` | 1:1, yes | No |
| `treasureOpen` | `resources/chest_open.webp` | same | PRESERVE | none | ID unused. File is drawn through `ArtKind.treasureOpen`: Journey map, chapter reward dialog | 32 to 74 | Claimed chapter treasure | `treasureClosed`, `researchCollector` | 1:1, yes | No |
| `hint` | `resources/hint.webp` | same | regenerate | none | Get a hint dialog; also `ArtKind.hint` on Home hint chip, chapter reward chip, cloud save conflict dialog | 64; 20, 18, 16 | A hint charge | `check`, `mysteryDiscovery` | 1:1, yes | Yes, 16 px |
| `coin` | `resources/coin.webp` | same | regenerate | none | Store free coins card; Streak screen reward; level and Time Attack result stat card; default of `CurrencyBalance`; also `CoinMark` and `ArtKind.coin` for every price and balance; painted on Fortune Wheel segments; decoded at 96 px by `GameAssetCache.preloadAll` | 48; 40; 26; 18; 14 to 34; about 30 | One coin | The coin pack stacks | 1:1, yes | Yes, 14 to 18 px |
| `videoReward` | `ui/video_reward.webp` | same | regenerate | none | Every rewarded-video button (`GameButtonVariant.rewarded`) | 22 | Watch a reward video | `check` | 1:1, yes | Yes, 22 px |
| `mysteryDiscovery` | `ui/gift.webp` | same | regenerate | none | ID unused. File is drawn only by `ArtKind.gift` in the final stage of `ProgressPips`, which no screen enables today | 26 | Surprise reward | `supplyCrate`, `treasureClosed`, `fortuneWheel` | 1:1, yes | No |

### Achievements (19)

The Achievements screen (`play_games_view.dart`, row art 44 px) calls `semanticAssetForNativeAchievement`, the only achievement lookup. `achievementTrophy` is also used directly as the generic emblem. Daily targets use three tiers. Campaign targets from 1,000 upward use mastery artwork.

| ID | Source now | Final path | Action | Placeholder | Screens and features | Size | Meaning | Must differ from | Aspect, alpha | Small variant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `achievementTrophy` | `ui/trophy.webp` | same | regenerate | none | New-achievement banner on level, Daily and Time Attack results; Home Time Attack setup (best score); Statistics Achievements summary; Streak best-streak chip; also `ArtKind.trophy` on Home Achievements tile and cloud save chip | 44; 22; 40; 16; 34, 16 | Trophy for achievements and records | `researchMastery`, `achievementCampaign` | 1:1, yes | Yes, 16 px |
| `achievementResearch` | `ui/research.webp` | same | regenerate | none | Achievements, Research group (3 items); file also drawn through `ArtKind.research` on the Home Research tile (30) | 44; 30 | Research lab | `researchTuning` | 1:1, yes | No |
| `achievementCampaign` | none | `ui/achievement_campaign.webp` | new | transparent | Achievements, Campaign group, targets below 1,000 | 44 | Solving campaign and Daily puzzles | `achievementTrophy` | 1:1, yes | No |
| `achievementCampaignMastery` | none | `ui/achievement_campaign_mastery.webp` | new | transparent | Campaign group, targets from 1,000 | 44 | Long-term campaign mastery, a summit or landmark | `achievementCampaign`, `achievementTrophy` | 1:1, yes | No |
| `achievementStarTier1` | none | `ui/achievement_star_1.webp` | new | transparent | Achievements, Stars group, target 20 or less (5, 10, 20 levels) | 44 | Early three-star mastery | Tiers 2 and 3, `tips/star.webp`, campaign rating star (vector `RatingStar`) | 1:1, yes | No |
| `achievementStarTier2` | none | `ui/achievement_star_2.webp` | new | transparent | Same, target 21 to 1,000 (50, 100, 500, 1,000) | 44 | Mid three-star mastery | Tiers 1 and 3 | 1:1, yes | No |
| `achievementStarTier3` | none | `ui/achievement_star_3.webp` | new | transparent | Same, target above 1,000 (5,000 to 1,000,000) | 44 | Top three-star mastery | Tiers 1 and 2 | 1:1, yes | No |
| `achievementHintFree` | none | `ui/achievement_hint_free.webp` | new | transparent | Achievements, Hint-free group (1 to 1,000,000 solves) | 44 | Solving without hints | `hint`, `achievementPrecision` | 1:1, yes | No |
| `achievementPrecision` | none | `ui/achievement_precision.webp` | new | transparent | Achievements, Precision group (first-try solves) | 44 | Solving on the first try without Clear or hints | `achievementHintFree` | 1:1, yes | No |
| `achievementDaily` | none | `ui/achievement_daily.webp` | new | transparent | Achievements, Daily group, through 30 days | 44 | Playing the Daily Challenge | `streakFlame`, `dailyChallenge` | 1:1, yes | No |
| `achievementDailyDevotion` | none | `ui/achievement_daily_devotion.webp` | new | transparent | Daily group, targets 31–365 | 44 | Established Daily routine, layered calendar pages | `achievementDaily`, `achievementDailyLegacy`, streak flame | 1:1, yes | No |
| `achievementDailyLegacy` | none | `ui/achievement_daily_legacy.webp` | new | transparent | Daily group, targets above 365 | 44 | Multi-year Daily mastery, an ornate calendar medallion | `achievementDaily`, `achievementDailyDevotion`, trophy | 1:1, yes | No |
| `achievementTimeAttackFirst` | none | `ui/achievement_attack_first.webp` | new | transparent | Achievements, Time Attack group, "Against the Clock" | 44 | First finished Time Attack session | Score tiers, `timeAttack` | 1:1, yes | No |
| `achievementTimeAttackTier1` | none | `ui/achievement_attack_1.webp` | new | transparent | Same, score target 300 or less (Quick Draw) | 44 | Time Attack score tier 1 | Tiers 2 and 3 | 1:1, yes | No |
| `achievementTimeAttackTier2` | none | `ui/achievement_attack_2.webp` | new | transparent | Same, target 301 to 600 (Speed Solver) | 44 | Time Attack score tier 2 | Tiers 1 and 3 | 1:1, yes | No |
| `achievementTimeAttackTier3` | none | `ui/achievement_attack_3.webp` | new | transparent | Same, target above 600 (Time Lord, 1,000) | 44 | Time Attack score tier 3 | Tiers 1 and 2 | 1:1, yes | No |
| `achievementThemes` | none | `ui/achievement_themes.webp` | new | transparent | Achievements, Collection group (5 and 15 themes) | 44 | Unlocking themes | `themesForever`, `achievementPathTips` | 1:1, yes | No |
| `achievementPathTips` | none | `ui/achievement_path_tips.webp` | new | transparent | Achievements, Collection group (1 to 18 path tips) | 44 | Collecting path tips | `pathTipsForever`, `achievementThemes` | 1:1, yes | No |
| `achievementCrates` | none | `ui/achievement_crates.webp` | new | transparent | Achievements, Supplies group (Legendary crates, 1 to 25) | 44 | Collecting Legendary supply crates | `supplyCrate` | 1:1, yes | No |

### Research items (13)

All 13 resolve to the transparent placeholder (`assets/placeholders/transparent.png`) and are NEW assets with no source file. Each is its own concept and must not borrow another feature's art. The Research list (`progression_view.dart`) draws a 44 px slot, 1:1, transparent, small variant no. Until art exists it shows a 32 px Flutter `Icon` from `_researchIcon`, a different glyph for each of the 13 items.

| ID | Source now | Final path | Action | Placeholder | Stopgap icon | Meaning (Research item) | Must differ from |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `researchMagnet` | none | `ui/research_magnet.webp` | new | transparent | `Icons.paid_outlined` | Coin Magnet: more level coins | `coin` |
| `researchGolden` | none | `ui/research_golden.webp` | new | transparent | `Icons.route_outlined` | Golden Route: hint-free clear coins | `check` |
| `researchFortune` | none | `ui/research_fortune.webp` | new | transparent | `Icons.event_available_outlined` | Daily Fortune: Daily clear coins | `dailyChallenge`, `fortuneWheel` |
| `researchMastery` | none | `ui/research_mastery.webp` | new | transparent | `Icons.military_tech_outlined` | Milestone Mastery: achievement coins | `achievementTrophy` |
| `researchHunter` | none | `ui/research_hunter.webp` | new | transparent | `Icons.inventory_2_outlined` | Treasure Hunter: shorter crate interval | `supplyCrate` |
| `researchCollector` | none | `ui/research_collector.webp` | new | transparent | `Icons.back_hand_outlined` | Crate Collector: extra seconds to catch flying crates | `treasureOpen`, `supplyCrate`, `researchHunter` |
| `researchEfficiency` | none | `ui/research_efficiency.webp` | new | transparent | `Icons.hourglass_bottom_rounded` | Boost Efficiency: longer boosts | `timeAttack`, `boostEndurance` |
| `researchSavings` | none | `ui/research_savings.webp` | new | transparent | `Icons.savings_outlined` | Smart Savings: consumable discount | `coinPackStarter` |
| `researchMomentum` | none | `ui/research_momentum.webp` | new | transparent | `Icons.trending_up_rounded` | Momentum: coins on every fifth first clear | `momentum`, `streakFlame`, `researchTuning` |
| `researchSpecialist` | none | `ui/research_specialist.webp` | new | transparent | `Icons.calendar_month_outlined` | Daily Specialist: seven-day streak coins | `coinPackSilver`, `streakFlame` |
| `researchTuning` | none | `ui/research_tuning.webp` | new | transparent | `Icons.tune_rounded` | Boost Tuning: boost duration | `boostGeneric`, the four boost icons |
| `researchProcurement` | none | `ui/research_procurement.webp` | new | transparent | `Icons.receipt_long_outlined` | Contract Supply: boost price discount | `store` |
| `researchScout` | none | `ui/research_scout.webp` | new | transparent | `Icons.local_shipping_outlined` | Supply Routes: shorter crate cooldowns | `supplyCrate`, `ui/compass.webp` (Journey tile) |


### Boosts (6)

| ID | Source now | Final path | Action | Placeholder | Screens and features | Size | Meaning | Must differ from | Aspect, alpha | Small variant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `boostQuickCharge` | `ui/boost_2x_fast.webp` | same | regenerate | none | Boosts tab list and active strip (`progression_view.dart`); discovery reveal cards (`journey_rewards.dart`, through `boostAssetPath`) | 44 in a 56 badge; 32 in a 44 badge; 52, 56, 112 | Quick Charge: 2x coins for 5 minutes | `boostEndurance` (same multiplier, shorter duration), `boostPowerSurge` | 1:1, yes | No |
| `boostEndurance` | `ui/boost_2x_long.webp` | same | regenerate | none | Same | Same | Endurance: 2x coins for 15 minutes | `boostQuickCharge`, `timeAttack` hourglass | 1:1, yes | No |
| `boostPowerSurge` | `ui/boost_3x.webp` | same | regenerate | none | Same | Same | Power Surge: 3x coins for 5 minutes | 2x and 4x art | 1:1, yes | No |
| `boostRoyalRush` | `ui/boost_4x.webp` | same | regenerate | none | Same | Same | Royal Rush: 4x coins for 3 minutes | `boostPowerSurge`, `premium` (Premium crown) | 1:1, yes | No |
| `boostGeneric` | `ui/boost.webp` | same | regenerate | none | ID unused; the Boosts-tab fallback is a vector bolt | none | Generic energy bolt | The four boost icons, `boostsNavigation` | 1:1, yes | No |
| `boostsNavigation` | none | `ui/boosts_nav.webp` | new | transparent | Home Boosts tile (shortcut to the Boosts tab) | 30 | The Boosts area as a whole | Every single boost icon, `boostGeneric`, `researchTuning` | 1:1, yes | No |

### Store, coin packs and permanent products (11)

The five permanent products are Premium, Complete Cosmetics, Remove Ads, Themes Forever and Path Tips Forever. Store is `store_view.dart`. Premium appears once as the hero; Complete Cosmetics appears once as a standalone offer; the three individual products appear once under individual upgrades. There is no product comparison matrix.

| ID | Source now | Final path | Action | Placeholder | Screens and features | Size | Meaning | Must differ from | Aspect, alpha | Small variant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `coinPackStarter` | `resources/coin_stack_1.webp` | same | regenerate | none | Store Coins tab, `pathwise_coins_500` tile | 56 (48 when wide) | Smallest coin pack | Stacks 2 to 5 (ascending size), `researchSavings` | 1:1, yes | No |
| `coinPackBronze` | `resources/coin_stack_2.webp` | same | regenerate | none | Store `pathwise_coins_1250` tile; "Not enough coins" dialog (`ArtKind.coinStack2`, 64) | 56 (48); 64 | Second coin pack | Stacks 1 and 3 | 1:1, yes | No |
| `coinPackSilver` | `resources/coin_stack_3.webp` | same | regenerate | none | Store `pathwise_coins_3000` tile; discovery cards for coin rewards (`ArtKind.coinStack3`, default 40) | 56 (48); 40 | Third coin pack | Stacks 2 and 4, `researchSpecialist` | 1:1, yes | No |
| `coinPackGold` | `resources/coin_stack_4.webp` | same | regenerate | none | Store `pathwise_coins_7500` tile | 56 (48) | Fourth coin pack | Stacks 3 and 5 | 1:1, yes | No |
| `coinPackDiamond` | `resources/coin_stack_5.webp` | same | regenerate | none | Store `pathwise_coins_18000` tile | 56 (48) | Largest coin pack | Stack 4 | 1:1, yes | No |
| `removeAds` | `ui/remove_ads.webp` | same | regenerate | none | Store Premium tab, Individual upgrades | 36 | Remove Ads: no banner or exit ads | `premium`, `completeCosmetics` | 1:1, yes | No |
| `themesForever` | `ui/themes_forever.webp` | same | regenerate | none | Store Premium tab, Individual upgrades; `ArtKind.brush` on Statistics "Collection" | 36; 22 | Themes Forever: every current and future theme | `pathTipsForever`, `completeCosmetics`, `achievementThemes` | 1:1, yes | Yes, 22 px |
| `pathTipsForever` | none | `ui/path_tips_forever.webp` | new | transparent | Store Premium tab, Individual upgrades | 36 | Path Tips Forever: every current and future path tip | `themesForever`, `completeCosmetics`, `achievementPathTips` | 1:1, yes | No |
| `completeCosmetics` | none | `ui/complete_cosmetics.webp` | new | transparent | Store Premium tab, standalone offer | 36 | Complete Cosmetics: every theme and path tip | `themesForever`, `pathTipsForever`, `premium` | 1:1, yes | No |
| `premium` | `ui/premium.webp` | same | regenerate | none | Store Premium tab, featured hero card | 64 | Premium: every current and future theme and path tip, no banner or exit ads; no coin bonus | `completeCosmetics`, `boostRoyalRush` (crown), `themesForever`, `removeAds` | 1:1, yes | No |
| `store` | `ui/store.webp` | same | regenerate | none | ID unused. File is drawn through `ArtKind.store` on the Home Store card (34) | 34 | Shop | `supplyCrate`, `researchProcurement` | 1:1, yes | No |

### Board mechanic emblems (4) and misc (2)

| ID | Source now | Final path | Action | Placeholder | Screens and features | Size | Meaning | Must differ from | Aspect, alpha | Small variant |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `mechanicWalls` | none | `ui/mechanic_walls.webp` | new | transparent | "How to play" mechanic list (`level_one_demo.dart`); mechanic tutorial header | 28; 40 | Walls block moves between tiles | Ice, gate, portal | 1:1, yes | Yes, 28 px |
| `mechanicIce` | none | `ui/mechanic_ice.webp` | new | transparent | Same | 28; 40 | Ice carries the path straight on until a normal tile | Walls, gate, portal | 1:1, yes | Yes, 28 px |
| `mechanicGate` | none | `ui/mechanic_gate.webp` | new | transparent | Same | 28; 40 | Key and gate: the gate opens once its key tile is visited | Walls, ice, portal | 1:1, yes | Yes, 28 px |
| `mechanicPortal` | none | `ui/mechanic_portal.webp` | new | transparent | Same | 28; 40 | Portal linking two tiles | Walls, ice, gate | 1:1, yes | Yes, 28 px |
| `lock` | `ui/lock.webp` | same | regenerate | none | ID unused; `ArtKind.lock` is also unused. The file is never drawn today | none | Locked content | `freeze`, `check` | 1:1, yes | Yes, 16 px (intended) |
| `check` | `ui/check.webp` | same | regenerate | none | Unlocked achievement banner; Store state badge | 28; 16 | Done or verified | `lock`, `videoReward`, `researchGolden` | 1:1, yes | Yes, 16 px |

## ArtKind illustrations (`GameArt`)

`ArtKind` is a second path into the same files. Each row reuses the file, action (`regenerate`, or `PRESERVE` for the chests), placeholder (`none`), aspect and alpha (1:1, yes) of its registry twin, and needs no extra art. `levels` has no twin: `ui/compass.webp` is the only file in use that is neither behind a `SemanticAsset` nor a tip or biome, so this row is its regeneration entry. Only the places and sizes are new information.

| ArtKind | File | Registry twin | Screens and sizes | Small variant |
| --- | --- | --- | --- | --- |
| `coin` | `resources/coin.webp` | `coin` | `CoinMark` (16 to 20, 40 fallback), `RewardAmount` 34, cloud save chip 16, chapter reward chip 18 | Yes |
| `coinStack2` | `resources/coin_stack_2.webp` | `coinPackBronze` | "Not enough coins" dialog 64 | No |
| `coinStack3` | `resources/coin_stack_3.webp` | `coinPackSilver` | Coin discovery cards 40 | No |
| `gift` | `ui/gift.webp` | `mysteryDiscovery` | Last stage of `ProgressPips` 26, never enabled today | No |
| `treasure` | `resources/chest_closed.webp` | `treasureClosed` | Journey 34 and 38, Home banner 32, chapter dialog 74 | No |
| `treasureOpen` | `resources/chest_open.webp` | `treasureOpen` | Journey, chapter dialog 74 | No |
| `hint` | `resources/hint.webp` | `hint` | Home hint chip 20, chapter chip 18, cloud save chip 16 | Yes |
| `flame` | `ui/flame.webp` | `streakFlame` | Home streak chip 20, streak recovery card 44 | Yes |
| `trophy` | `ui/trophy.webp` | `achievementTrophy` | Home Achievements tile 34, share celebration 38, cloud save chip 16 | Yes |
| `levels` | `ui/compass.webp` | none (no `SemanticAsset` uses this file) | Home Journey tile 32 (also loaded by path), restart dialog 56, Settings rows 28, Statistics Campaign 22, cloud save chip 16 | Yes |
| `research` | `ui/research.webp` | `achievementResearch` | Home Research tile 30 | No |
| `timer` | `ui/timer.webp` | `timeAttack` | Home Time Attack card 36, restart dialog 56, Statistics 22 | Yes |
| `calendar` | `ui/daily.webp` | `dailyChallenge` | Statistics 22 | Yes |
| `store` | `ui/store.webp` | `store` | Home Store card 34 | No |
| `brush` | `ui/themes_forever.webp` | `themesForever` | Statistics Collection 22 | Yes |

Unused `ArtKind` values (no call site): `coinStack1`, `coinStack4`, `coinStack5`, `crate`, `noAds`, `crown`, `bolt`, `freeze`, `lock`, `check`, `video`. They point at files that other IDs already cover.

## Path tips (19 files, `tips/<id>.webp`)

Tips are the equippable route markers. Source and final path: `tips/<id>.webp`. Action: regenerate. Placeholder: none (a missing file falls back to a vector painter). Aspect 1:1 at 192x192, transparency required.

Where each tip is shown: live on the board, centred on the path tip, about half a cell wide (radius 0.22 cell at scale 1.14 to 1.16; Classic 0.1685 cell), roughly 20 to 45 px; Home hero card (82); Store tip cards (card-wide square) and Store list (72); unlock dialog (96); discovery reveal (56, 52 and 112).

- Small in-game variant: yes, required for all 19. Board scale needs a thicker outline and less interior detail than the catalogue art.
- Stable anchor: the art is drawn into the whole 192x192 canvas and that canvas is centred on the path tip. Keep the subject horizontally centred, and keep its visible height inside the vertical bounds below. Discovery reveals each tip from bottom to top using those numbers, so if a new image changes the extent, update `tipVisibleVerticalBounds` in the same change.
- Silhouette: every tip must read as a single flat shape. The discovery card draws the undiscovered tip as one flat colour (`BlendMode.srcIn`).

| Tip | Visible vertical bounds (top to bottom) | Meaning | Must differ from |
| --- | --- | --- | --- |
| `classic` | 0.040 to 0.960 | Default plain marker, drawn smaller than the others | Every character tip |
| `crystal` | 0.010 to 0.990 | Crystal | `star` |
| `star` | 0.010 to 0.990 | Star path tip | `crystal`, the campaign rating star (vector `RatingStar`, not a file), `achievementStarTier1` to `3` |
| `cat` | 0.104 to 0.896 | Cat | `dog`, `fox`, `rabbit` |
| `dog` | 0.135 to 0.865 | Dog | `cat`, `fox`, `rabbit` |
| `rabbit` | 0.010 to 0.990 | Rabbit | `cat`, `dog`, `fox` |
| `fox` | 0.052 to 0.948 | Fox | `cat`, `dog`, `rabbit` |
| `panda` | 0.073 to 0.927 | Panda | `penguin`, `ghost` |
| `frog` | 0.047 to 0.953 | Frog | `turtle` |
| `penguin` | 0.036 to 0.964 | Penguin | `panda`, `ghost` |
| `turtle` | 0.010 to 0.990 | Turtle | `frog` |
| `bee` | 0.010 to 0.990 | Bee | Other small creatures |
| `ghost` | 0.010 to 0.990 | Ghost | `panda`, `penguin` |
| `robot` | 0.057 to 0.943 | Robot | `ufo`, `rocket` |
| `ufo` | 0.083 to 0.917 | UFO | `robot`, `rocket` |
| `flame` | 0.010 to 0.990 | Flame path tip | `streakFlame` (`ui/flame.webp`), `phoenix`, `dragon` |
| `rocket` | 0.010 to 0.990 | Rocket | `robot`, `ufo` |
| `dragon` | 0.042 to 0.958 | Dragon | `phoenix`, `flame` |
| `phoenix` | 0.010 to 0.990 | Phoenix | `dragon`, `flame` |

## Biomes (4 files, `biomes/<name>.webp`)

Action: regenerate. Placeholder: none. Aspect 2:1 at 640x320. Transparency not required (full-bleed). Small variant: no. Each is picked for a group of themes by `biomeForTheme`.

| Biome | Source and final path | Screens and features | Size | Meaning | Must differ from |
| --- | --- | --- | --- | --- | --- |
| ocean (6 themes) | `biomes/ocean.webp` | Home campaign hero backdrop; Statistics chapter summary backdrop at about 20% opacity | Hero about 498 x 112 or taller, cropped to fit (`BoxFit.cover`); Statistics card width | Water environment | Other biomes by dominant hue and landmark |
| forest (4 themes) | `biomes/forest.webp` | Same | Same | Woodland environment | Same |
| winter (6 themes) | `biomes/winter.webp` | Same | Same | Snow environment | Same |
| desert (7 themes) | `biomes/desert.webp` | Same | Same | Sand environment | Same |

The Home hero crops the 2:1 image to roughly 4:1 and lays a text scrim over the left side, so keep the left third low in detail and the focal point in the middle band.

There is no personal-best illustration. The Daily "Personal best" stat uses a vector icon (`Icons.emoji_events_outlined`), so nothing needs to be created for it.

## Known shared artwork

Only reuse that still exists in code. No two `SemanticAsset` entries share a file. The 13 research IDs, the achievement groups and tiers (except `achievementTrophy` and `achievementResearch`), `momentum`, `boostsNavigation`, the two store products and the four mechanics sit on the placeholder, not on another feature's file.

| File | Used by | Note |
| --- | --- | --- |
| `ui/compass.webp` | `ArtKind.levels`; direct path in `main_menu_view.dart` | One file serves several "levels" places: Home Journey tile, restart dialog, Settings rows, cloud save chip. No `SemanticAsset` points at it. |
| `resources/chest_closed.webp`, `resources/chest_open.webp` (PRESERVE) | `treasureClosed`, `treasureOpen`; `ArtKind.treasure`, `ArtKind.treasureOpen` | Journey chapter treasure, also the Home banner and chapter reward dialog. |
| `resources/coin.webp` | `coin`; `ArtKind.coin`; direct paths in `fortune_view.dart` and `GameAssetCache.preloadAll` | Same concept: the currency. |
| `resources/coin_stack_2.webp`, `resources/coin_stack_3.webp` | `coinPackBronze`, `coinPackSilver`; `ArtKind.coinStack2`, `ArtKind.coinStack3` | Same concept: pack art also appears in the "Not enough coins" dialog and coin discovery cards. |
| `ui/wheel_ticket.webp` | `SemanticAsset.fortuneWheel` in Home and Fortune Wheel | One semantic lookup is used in both locations. |
| `ui/boost_2x_fast.webp`, `boost_2x_long.webp`, `boost_3x.webp`, `boost_4x.webp` | `boostQuickCharge`, `boostEndurance`, `boostPowerSurge`, `boostRoyalRush`; `boostAssetPath` | Same concept: one boost per file, reached by two lookups. |
| `ui/flame.webp`, `trophy.webp`, `research.webp`, `daily.webp`, `timer.webp`, `store.webp`, `themes_forever.webp`, `hint.webp`, `gift.webp` | The matching `SemanticAsset` plus an `ArtKind` twin (see the ArtKind table) | Same concept through two lookups. `ui/research.webp` serves `achievementResearch` and `ArtKind.research`. |

## Entries with no screen yet

These `SemanticAsset` IDs are not read by any screen or lookup. Regenerate or create them last. `momentum` is the only one backed by a placeholder.

`momentum`, `treasureClosed`, `treasureOpen`, `mysteryDiscovery`, `boostGeneric`, `store`, `lock`.

The files behind most of these are still drawn through `ArtKind` or a direct path (see the ArtKind table). `ui/lock.webp` is never drawn by any code path, and `ui/gift.webp` is drawn only by a branch of `ProgressPips` that no caller enables.

## Where paths are written in code

Replacing a file in place needs no code change. Renaming or adding a file means editing every place that spells the path:

- `SemanticAsset` enum and `boostAssetPath`, `biomeAssetPath`, `tipAssetPath` in `lib/ui/art/game_assets.dart`.
- `ArtKind` in `lib/ui/game_art.dart` (`_rasterAsset`).
- Direct paths: `compass.webp` and `wheel_ticket.webp` in `lib/views/main_menu_view.dart`, `wheel_ticket.webp` and `coin.webp` in `lib/views/fortune_view.dart`, `coin.webp` in `GameAssetCache.preloadAll`.
- `assets/art/ui/`, `resources/`, `tips/` and `biomes/` are already listed in `pubspec.yaml`, so new files in those folders need no manifest change.
