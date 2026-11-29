# Design system

The rules for how Pathwise looks and behaves live in the repository skill [`.agents/skills/pathwise-design`](../.agents/skills/pathwise-design/SKILL.md). Load it before substantial UI work. This page records what exists in the code so the skill and the code stay aligned.

## Identity in one paragraph

A polished, illustrated mobile puzzle game: a large board and a campaign path in front, quiet flat surfaces behind, and dimensional collectible and scenery artwork carrying the colour. Bricolage Grotesque is the only typeface. Every colour comes from the equipped theme.

## Where things are

| Concern | Location |
| --- | --- |
| Palettes and themes (23, including AMOLED and High Contrast) | `lib/model/app_themes.dart`, `lib/model/user_preferences.dart` (`PathwiseTheme`) |
| Tokens, low-level widgets, dialog frame | `lib/ui/game_ui.dart` (`GameTokens`, `GameText`, `GameCard`, `PricePill`, `ActionPill`, `GameSegmented`, `GameBar`, `ProgressPips`, `RatingStar`, `BalanceChip`, `RewardAmount`, `InfoChip`, `GameDialog`) |
| Screen-level shared components | `lib/ui/game_components.dart` (see below) |
| Illustration lookup and image cache | `lib/ui/art/game_assets.dart` (`SemanticAsset` registry), `lib/ui/game_art.dart` (`GameArt`, `SemanticAssetImage`) |
| Control glyphs | `lib/ui/art/control_art.dart` |
| Tip artwork and board tip rendering | `lib/views/components/tip_art.dart`, `lib/views/components/puzzle_board.dart` |
| Tip tracking | `lib/logic/tip_tracker.dart` |
| Journey scenery | `lib/views/journey_landscape.dart`, `lib/views/campaign_journey_view.dart` |
| Bundled artwork | `assets/art/` (tips, resources, ui, biomes, journey) |
| Google Play listing art (not bundled) | `docs/media/pathwise-feature-graphic.png`, `docs/media/pathwise-play-icon.png`, `docs/media/play-games/` |
| Sound effects | `assets/audio/`, `lib/logic/sound_service.dart` |
| Haptics | `lib/logic/haptic_service.dart` |

The home screen places the Fortune Wheel beside streak and hint controls, then groups campaign, Daily Challenge and Time Attack before progress shortcuts and other destinations.

Journey prepares scenery for the current and neighbouring chapters while Home is visible, and prepares the platform images used by the widget image cache before navigation. Scenery is fetched as the player scrolls; the finite set of Journey textures is retained for subsequent visits.

## Tokens

`GameTokens` holds the spacing scale (`space2xs` 4, `spaceXs` 8, `spaceSm` 12, `spaceMd` 16, `spaceLg` 24, `spaceXl` 32), radii (`smallRadius` 12, `cardRadius` 20, `dialogRadius` 26, `pillRadius`), `buttonHeight` 52, `minTouch` 48 and `contentWidth` 560. `GameText` is the type scale (`display` 34, `title` 22, `heading` 17, `body` 15, `label` 14, `caption` 12.5), all in Bricolage Grotesque and all taking a `BoardPalette`. Wrap any style in `GameText.numeric` for tabular figures; do this for balances, prices, timers and counters. Use tokens instead of literal numbers in new code.

## Semantic assets

Screens ask for a meaning, never a file. `SemanticAsset` in `lib/ui/art/game_assets.dart` has one ID per concept: `streakFlame` and `momentum` (distinct), `freeze`, `fortuneWheel`, `supplyCrate`, `mysteryDiscovery`, the achievement categories, one ID per research item, one per boost, one per coin pack, `premium`, `themesForever`, `removeAds`, and the mechanic emblems. Lookups: `semanticAssetForResearch`, `semanticAssetForBoost`, `semanticAssetForMechanic`, `semanticAssetForCoinPack(productId)`, `semanticAssetForAchievement` (via `AchievementCategory`), and `tipAssetPath(tip)` for tip variants.

An ID points at existing art when that art means the same thing, and otherwise at the shared transparent placeholder `assets/placeholders/transparent.png` (`transparentPlaceholderPath`). It is the only placeholder file; do not add others. `SemanticAsset.isPlaceholder` tells you which IDs still need artwork. Every research item and boost has its own ID and its own image (Momentum is a placeholder and needs a vector fallback); some achievement categories still share a glyph; replacing a path in the enum updates every screen.

Show semantic art with `SemanticAssetImage(asset, size:, fallback:)` (or `SemanticAssetImage.path(path)` for tip art). It never shows a broken-image glyph: a placeholder ID or a failed load renders `fallback`, or nothing. Give placeholder-backed IDs (mechanic emblems, `momentum`) a vector fallback such as an `Icon`. `GameArt` and `ArtKind` remain for the older call sites.

## Shared components

All in `lib/ui/game_components.dart`, theme-aware, 48dp touch targets, and safe at large text scales.

| Component | Use |
| --- | --- |
| `GamePageHeader` (`GameHeaderVariant.standard/hero/compact`) | In-body page title with optional subtitle, leading and trailing (usually `CurrencyBalance`) |
| `CurrencyBalance(amount, asset, unitLabel)` | Balance for any resource; coins keep using `BalanceChip` |
| `GameButton` (`GameButtonVariant.primary/secondary/rewarded/tertiary/purchase`) | Full-width action. One primary per section. `purchase` takes `price`; an unaffordable purchase stays tappable so the caller can explain. `rewarded` is for watching a video. Pass `expand: false` inside a `Row`, `Wrap` or dialog |
| `GameCard` | Existing flat card, `selected` for an active state |
| `GameProgressBar(value, label, valueLabel)` | Labelled `GameBar` |
| `StatTile(value, label, asset)` | Value-over-label tile for results and summaries |
| `AchievementBanner` | Achievement row with category art, reward and progress |
| `ResultsScaffold(title, hero, stats, rewards, actions)` | End-of-round layout, primary action first, pinned at the bottom |
| `WeeklyCalendarCell` (`WeeklyCellState`) | Day in the weekly streak row (done, frozen, recovered, today, missed, upcoming) |
| `CheckpointIndicator` (`CheckpointState`) | Numbered checkpoint dot (reached, current, upcoming) |
| `GameStatePanel.empty/loading/error` | Non-content states, error offers a retry action |
| `showStandardDialog` | Confirm and cancel on top of `GameDialog`, resolves to a `bool` |

New screens use these instead of private copies. If a screen needs a variation, extend the shared component.

## Screen rules in use

- Results (campaign level, Daily checkpoint) use `ResultsScaffold`: earned rewards first, then the mystery discovery, then the optional multiplier bonus labelled "Optional bonus", then the achievement banner. Actions in order: Next level, Replay, Share, Return to Journey (tertiary). Navigation never waits for an ad.
- Home: one primary action (Continue · Level N) in the campaign hero with chapter progress. The Daily card states its status in text (Not started, In progress, Completed) with `CheckpointIndicator`s. The Fortune Wheel shortcut shows free spin, a countdown or Unavailable. Progress and Explore cards are tappable over their whole surface and carry a spoken label.
- Gameplay: the hint message and board-rules button sit in a fixed-height status line so the board never moves. Timers and counters use tabular figures.
- Onboarding and mechanic tutorials keep a reserved text area above the board; Restart is secondary and always present (disabled until it applies); Skip has a 48dp target. `MechanicEmblem` shows the mechanic with a vector fallback.
- Daily and streak: the Daily streak screen shows the flame hero, a seven-day `WeeklyCalendarCell` row built from stored history (`StreakViewModel.week`), the next Daily reward and Streak Freeze cost and capacity, and one action: Start Daily, Resume Daily, Recover streak or View today's Daily. In play, a Daily shows "Checkpoint X of Y" and the readable date. The final Daily result shows the streak (animated only when this completion raised it, never under reduced motion), the week, a freeze note when a freeze saved the streak, Time and Best time tiles with a New personal best line, and the reward breakdown. Actions: Done (primary), Share result, Replay.
- Time Attack: the selection screen lists 1, 3 and 5 minute cards with the best score or "No record yet" and a single "Start N-minute challenge" button (`TimeAttackViewModel`). The HUD shows time (heavier and in the route colour under 10 seconds, no flashing), Score and Solved; internal layout names are never shown. Results (`TimeAttackResults`) use `ResultsScaffold` with Puzzles solved, Coins earned, Average puzzle, Fastest puzzle and Previous best (best before this run for the same duration). Actions: Play again, Submit to Play Games when ranked, Share score, Return Home. Time Attack never shows a streak.
- Achievements (`PlayGamesView`): a summary card (earned of total, ready to claim), then Ready to claim, In progress and Completed rows with category art from `semanticAssetForAchievementMetric`. Claiming is guarded against a second tap while one claim is in flight; the wallet ledger stays the source of truth. Claimed rows keep the direct share button. Google Play actions sit below the list. Statistics shows a compact Achievements card that opens this screen. The Pathwise milestones list on Statistics (`Achievement`) is a separate system and is not merged.
- Statistics: chapter summary, large key stats (Puzzles solved, Solved without hints, Campaign stars, Day streak, Best day streak, Play time), star distribution, Daily (Consecutive Dailies, Most in a row, Best time) and Time Attack (best per duration, "No record yet" when none, Most solved in a run). Day streak is the play streak; Consecutive Dailies counts back-to-back Daily solves.
- Settings: sections with header semantics, a Version row, the volume slider labelled "Sound off" when sound is disabled, reminders that say whether notifications are blocked in Android, and cloud save statuses that say whether progress is only on this device ("Not signed in. Saved on this device", "Offline. Will sync later").
- Fortune Wheel: the result ("Coins added to your balance") appears only after the prize is credited and saved; while saving it says "Adding your coins…". Spin and ad buttons are `GameButton`s that keep their size across states.
- Hint dialog (`showHintShop`): shows the hint inventory, a rewarded "Watch a video for 1 hint" button with a state line (unavailable, daily limit, preparing, retry), and a purchase button with the price and the coin shortfall. Supply crate dialog: the crate is an optional bonus ("You only earn the coins after the video finishes"), with `SemanticAsset.supplyCrate`.
- Store: tabs Themes, Path tips, Coins and Premium. Theme and tip cards are a fixed-height grid (two columns on phones, three on wide screens) with a preview on tap and one `GameButton` per card: "Buy & equip" with the coin price (narrow cards say "Buy"), Apply when owned, Equipped when active. Buying a theme or tip equips it in the same atomic save, and the preview says so. Scroll positions are kept per tab, so previews and purchases never jump the list. Coins shows the free offer with "N of 6 rewards claimed today" (rewarded coin videos granted today against `economy.rewardedAdsPerDay`), the milestone bonus line, a reason when the video cannot start, then packs with their own art and only the localized Google Play price ("Price unavailable" otherwise). Premium lists verified benefits per upgrade; Themes Forever and Remove Ads read "In Premium" once Premium is owned. `_BillingStatus` is the single billing-unavailable message for both tabs.
- Research and Boosts (`ProgressionView`): each research card says what it does in plain words, "Now" and "Next" effect, "Rank x / y" or "Max rank", and, when locked, the real prerequisite ("Reach rank 3 in X to unlock", with its current rank). Purchases are guarded against a second tap on the same frame. Boost rows show the effective duration (research included) and discounted price, the inventory has an empty state, and a one-line note explains why a video is unavailable (build, saving, daily limit, coin-video milestone) or that a boost has ended. Only one boost can be active at a time.
- Rewarded actions (crate, mystery discovery, multiplier bonus) use `GameButtonVariant.rewarded`; the alternative is always a visible tertiary or secondary action.

## Themes and accessibility

`test/model/theme_contrast_test.dart` checks every palette in `PathwiseTheme.values`. Text must reach 4.5:1 and meaningful graphics 3:1 against the colour actually behind them. Cosmetic artwork in the Store is shown as it is; only the tip on the board gets a contrast halo, and only on the High Contrast and AMOLED themes.

## Visual regression

`test/widgets/ui_captures_test.dart` renders the main screens on six reference themes and at several viewports and text scales, and fails on overflow. Run it with `PATHWISE_CAPTURE_DIR=/path flutter test test/widgets/ui_captures_test.dart` to write PNGs, then look at them. Artwork transparency and references are checked by `test/architecture/asset_validation_test.dart`.

## Attribution

The Bricolage Grotesque font keeps its SIL Open Font License notice (`assets/fonts/OFL.txt`), registered in `lib/main.dart`. The project is distributed under GPL-3.0 and adapts structure from [shenmareparas/Chess](https://github.com/shenmareparas/Chess); keep the attribution in the README.
