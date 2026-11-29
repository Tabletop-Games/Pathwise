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

Screens ask for a meaning, never a file. `SemanticAsset` in `lib/ui/art/game_assets.dart` has one ID per concept: `streakFlame` and `momentum` (distinct), `freeze`, `fortuneWheel`, `supplyCrate`, `mysteryDiscovery`, the achievement categories, one ID per research item, one per boost, one per coin pack, `premium`, `themesForever`, `removeAds`, `pathTipsForever`, `completeCosmetics`, `completePremium`, `boostsNavigation`, and the mechanic emblems. Lookups: `semanticAssetForResearch`, `semanticAssetForBoost`, `semanticAssetForMechanic`, `semanticAssetForCoinPack(productId)`, `semanticAssetForAchievement` (via `AchievementCategory`), `semanticAssetForNativeAchievement` (group and tier art for the Achievements screen), and `tipAssetPath(tip)` for tip variants.

An ID points at existing art when that art means the same thing, and otherwise at the shared transparent placeholder `assets/placeholders/transparent.png` (`transparentPlaceholderPath`). It is the only placeholder file; do not add others. `SemanticAsset.isPlaceholder` tells you which IDs still need artwork. Every research item and boost has its own ID and its own image (Momentum is a placeholder and needs a vector fallback); some achievement categories still share a glyph; replacing a path in the enum updates every screen.

Show semantic art with `SemanticAssetImage(asset, size:, fallback:)` (or `SemanticAssetImage.path(path)` for tip art). It never shows a broken-image glyph: a placeholder ID or a failed load renders `fallback`, or nothing. Give placeholder-backed IDs (mechanic emblems, `momentum`) a vector fallback such as an `Icon`. `GameArt` and `ArtKind` remain for the older call sites.

## Shared components

All in `lib/ui/game_components.dart`, theme-aware, 48dp touch targets, and safe at large text scales.

| Component | Use |
| --- | --- |
| `GamePageHeader` (`GameHeaderVariant.standard/hero/compact`) | In-body page title with optional subtitle, leading and trailing (usually `CurrencyBalance`) |
| `CurrencyBalance(amount, asset, unitLabel)` | Balance for any resource; coins keep using `BalanceChip` |
| `GameButton` (`GameButtonVariant.primary/secondary/rewarded/tertiary/purchase`) | Full-width action. One primary per section. `purchase` takes `price`; an unaffordable purchase stays tappable so the caller can explain. `rewarded` is for watching a video. Pass `expand: false` inside a `Row`, `Wrap` or dialog. `compact: true` draws a 40dp pill inside a 48dp tappable area for dense rows and cards; an empty label with a `purchase` price shows only the coin and amount |
| `GameCard` | Existing flat card, `selected` for an active state |
| `GameProgressBar(value, label, valueLabel)` | Labelled `GameBar` |
| `SegmentIndicator(filled, total)` | Discrete progress (research ranks, the 4-step Power Surge unlock, the fourth-video bonus); falls back to a bar above 12 segments |
| `StatGroupCard(items: [StatItem])` | One horizontal card of two to four values separated by dividers, for results and profile summaries. Replaces separate stat tiles |
| `AchievementBanner` | Achievement row with category art, reward and progress |
| `ResultsScaffold(title, hero, summary, rewards, navigation)` | End-of-round layout: scrolling content and a pinned `ResultNavigation` |
| `ResultNavigation(primary, secondary)` | One full-width primary action and compact secondary actions two per line (one per line at very large text). Shared by Campaign, Daily and Time Attack |
| `CosmeticGridCard` (`CosmeticStatus`) | The one card for Themes and Path tips: preview (tap previews, never equips), name, optional meta and one compact control (price, Equip or Equipped). `cosmeticColumns` gives three columns at ordinary phone width and default text scale and two otherwise; `cosmeticExtent` grows the row height with the text scale |
| `WeeklyCalendarCell` (`WeeklyCellState`) | Day in the weekly streak row (done keeps the date number and adds a check, frozen, recovered, today, missed, upcoming) |
| `CheckpointIndicator` (`CheckpointState`) | Numbered checkpoint dot (reached, current, upcoming) |
| `GameStatePanel.empty/loading/error` | Non-content states, error offers a retry action |
| `showStandardDialog` | Confirm and cancel on top of `GameDialog`, resolves to a `bool` |

New screens use these instead of private copies. If a screen needs a variation, extend the shared component.

## Screen rules in use

- Results (campaign level, Daily, Time Attack) use `ResultsScaffold` with a `ResultNavigation`. Campaign: one `StatGroupCard` (coins earned | time), a one-line breakdown ("8 level reward + 16 bonus coins" only after a credited ad), a compact horizontal `MysteryDiscoveryCard`, the compact multiplier card (heading and Optional, the track, Stop, one explanation line; stopped in the same footprint with "Watch ad · +N coins"; collected as one line "3× bonus collected! N extra coins added.") and an achievement banner only when something unlocked. The earned total counts up only after the reward is saved. Navigation: Next level (primary) with Replay and Journey side by side; Return to Journey is the primary when there is no next level. Continue is never blocked by an ad state. The screen fits a Pixel 8 viewport at the default text scale and scrolls otherwise.
- Home: one primary action (Continue · Level N) in the campaign hero with chapter progress. The Daily card states its status in text (Not started, In progress, Completed) with `CheckpointIndicator`s. The Fortune Wheel shortcut shows free spin, a countdown or Unavailable. Progress and Explore cards are tappable over their whole surface and carry a spoken label.
- Gameplay: the hint message and board-rules button sit in a fixed-height status line so the board never moves. Timers and counters use tabular figures.
- Onboarding and mechanic tutorials keep a reserved text area above the board; Restart is secondary and always present (disabled until it applies); Skip has a 48dp target. `MechanicEmblem` shows the mechanic with a vector fallback.
- Daily and streak: the Daily streak screen shows the flame hero, a seven-day `WeeklyCalendarCell` row built from stored history (`StreakViewModel.week`), the next Daily reward and Streak Freeze cost and capacity, and one action: Start Daily, Resume Daily, Recover streak or View today's Daily. In play, a Daily shows "Checkpoint X of Y" and the readable date. The final Daily result shows the streak (animated only when this completion raised it, never under reduced motion), the week, a freeze note when a freeze saved the streak, one stat card with Completion time, Personal best (route colour when new) and hints used ("1 hint used", "2 hints used"), and the coins actually granted; on a repeat completion it says today's reward is already collected. Actions: Done (primary, full width), Share result and Replay side by side. Streak rules are unchanged.
- Time Attack: the selection screen lists 1, 3 and 5 minute cards with the best score or "No record yet" and a single "Start N-minute challenge" button (`TimeAttackViewModel`). The HUD shows time (heavier and in the route colour under 10 seconds, no flashing), Score and Solved; internal layout names are never shown. Results (`TimeAttackResults`) use `ResultsScaffold` with two `StatGroupCard`s: Puzzles solved and Coins earned, then Average puzzle, Fastest puzzle and Previous best. Actions: Play again (primary) with Submit score when ranked, Share score and Home as compact actions. Time Attack never shows a streak.
- Achievements (`PlayGamesView`): `GamePageHeader` with `CurrencyBalance`, a compact overview (N of total earned, rewards ready, progress bar), filters All, Ready to claim, In progress and Earned (unlocked, claimed or not) and a category filter built only from groups that exist. The default order is claimable first, then nearest completion. Cards are compact: a claimable card has a warm surface and a right-aligned compact Claim with the coin amount, an in-progress card has a bar with "3 of 5" and the reward on one baseline, and an earned card has a direct share button. The list is a lazy `SliverList`. Claiming is guarded against a second tap and rolls back on failure; a claimed card keeps its place until the filter changes. Sync status and Google Play actions are a quiet footer, and a real sync failure also shows one line near the top. Art comes from `semanticAssetForNativeAchievement`. Statistics shows one compact Achievements card that opens this screen.
- Statistics: a chapter summary ("Chapter 1 · First Light", "4 of 25 puzzles complete", "Next: Level 5"), one overview card (Puzzles solved, Hint-free solves, Play time), then single Campaign (levels completed, stars, Fastest clear only when recorded, star distribution), Daily (Completed, Current streak, Best streak, Best completion time, "1 day" or "N days"), Time Attack (1, 3 and 5 minute bests or "Not played" and "Most puzzles in one run") and Collection sections (themes and path tips counted with any entitlements) and one Achievements summary card. Streaks are the play streak that the Daily result shows.
- Settings: sections with header semantics, a Version row, the volume slider labelled "Sound off" when sound is disabled, reminders that say whether notifications are blocked in Android, and cloud save statuses that say whether progress is only on this device ("Not signed in. Saved on this device", "Offline. Will sync later").
- Fortune Wheel: the result ("Coins added to your balance") appears only after the prize is credited and saved; while saving it says "Adding your coins…". Spin and ad buttons are `GameButton`s that keep their size across states.
- Hint dialog (`showHintShop`): shows the hint inventory, a rewarded "Watch a video for 1 hint" button with a state line (unavailable, daily limit, preparing, retry), and a purchase button with the price and the coin shortfall. Supply crate dialog: the crate is an optional bonus ("You only earn the coins after the video finishes"), with `SemanticAsset.supplyCrate`.
- Store: tabs Themes, Path tips, Coins and Premium. Themes and Path tips use `CosmeticGridCard` (preview on tap that never equips, one compact control: price, Equip or Equipped). Buying a theme or tip equips it in the same atomic save. Scroll positions are kept per tab. Coins shows a compact Free coins card ("+20 coins", "0 of 6 claimed today", a segmented "Fourth video bonus · +40 coins" and a compact Watch ad button), then every coin pack with the localized Google Play price; a pack without a price shows no button and `_BillingStatus` gives the one shared message. An odd last pack spans the full width. Premium shows the featured Complete Premium card, the individual upgrades Remove Ads, Themes Forever and Path Tips Forever, then Complete Cosmetics and Premium. Each card shows Owned, Included with your purchase, Already covered, Pending, Unavailable or a price, plus a note naming what a bundle overlaps; it never shows an invented discount.
- Research and Boosts (`ProgressionView`): a compact Research Lab summary (ranks purchased of total, bar, Permanent upgrades) and compact rows: art, name, one benefit line, a compact Upgrade with the coin price (disabled look when unaffordable), then Rank n/max, a `SegmentIndicator` and the current cumulative effect ("+1 coin", "+3 coins"). Locked rows say "Requires Boost Efficiency · Rank 3"; a maxed row says Max rank, shows every segment filled and no price. Boosts have an Inventory (n) and Boost Shop selector. The inventory empty state says "Your inventory is empty" with Browse boosts; items show quantity, multiplier, duration and Activate. Shop cards show a large multiplier, the effective duration (research included), a compact Buy price and an optional Watch ad. Power Surge shows "Free boost unlock · 0/4" as four segments and distinguishes the prerequisite, the daily limit, an unavailable ad and ready; buying it stays available. The active boost card shows art, name, multiplier, remaining time and a countdown bar. Purchases are guarded against a second tap on the same frame. Only one boost can be active at a time.
- Rewarded actions (crate, mystery discovery, multiplier bonus) use `GameButtonVariant.rewarded`; the alternative is always a visible tertiary or secondary action.

## Themes and accessibility

`test/model/theme_contrast_test.dart` checks every palette in `PathwiseTheme.values`. Text must reach 4.5:1 and meaningful graphics 3:1 against the colour actually behind them. Cosmetic artwork in the Store is shown as it is; only the tip on the board gets a contrast halo, and only on the High Contrast and AMOLED themes.

## Visual regression

`test/widgets/ui_captures_test.dart` renders the main screens on six reference themes and at several viewports and text scales, and fails on overflow. Run it with `PATHWISE_CAPTURE_DIR=/path flutter test test/widgets/ui_captures_test.dart` to write PNGs, then look at them. Artwork transparency and references are checked by `test/architecture/asset_validation_test.dart`.

## Attribution

The Bricolage Grotesque font keeps its SIL Open Font License notice (`assets/fonts/OFL.txt`), registered in `lib/main.dart`. The project is distributed under GPL-3.0 and adapts structure from [shenmareparas/Chess](https://github.com/shenmareparas/Chess); keep the attribution in the README.
