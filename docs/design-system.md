# Design system

The rules for how Pathwise looks and behaves live in the repository skill [`.agents/skills/pathwise-design`](../.agents/skills/pathwise-design/SKILL.md). Load it before substantial UI work. This page records what exists in the code so the skill and the code stay aligned.

## Identity in one paragraph

A polished, illustrated mobile puzzle game: a large board and a campaign path in front, quiet flat surfaces behind, and dimensional collectible and scenery artwork carrying the colour. Bricolage Grotesque is the only typeface. Every colour comes from the equipped theme.

Achievements, Research and Boosts establish the illustration standard. Their existing badges and artwork are approved. Other objects use natural shading and material-specific edges. Path tips use more vivid colours and expressive silhouettes and must read clearly at the board tip’s actual size. Journey retains its illustrated environmental identity. Functional icons follow the equipped palette.

## Where things are

| Concern | Location |
| --- | --- |
| Palettes and themes (27, including AMOLED and High Contrast) | `lib/model/app_themes.dart`, `lib/model/user_preferences.dart` (`PathwiseTheme`) |
| Tokens, low-level widgets, dialog frame | `lib/ui/game_ui.dart` (`GameTokens`, `GameText`, `GameCard`, `PricePill`, `ActionPill`, `GameSegmented`, `GameBar`, `ProgressPips`, `RatingStar`, `BalanceChip`, `RewardAmount`, `InfoChip`, `GameDialog`, `showGameSheet`, `GameNumberField`) |
| Screen-level shared components | `lib/ui/game_components.dart` (see below) |
| Illustration lookup and image cache | `lib/ui/art/game_assets.dart` (`SemanticAsset` registry), `lib/ui/game_art.dart` (`SemanticAssetImage`) |
| Control glyphs | Flutter Material icons colored by the active theme |
| Tip artwork and board tip rendering | `lib/views/components/tip_art.dart`, `lib/views/components/puzzle_board.dart` |
| Tip tracking | `lib/logic/tip_tracker.dart` |
| Journey scenery | `lib/views/journey_landscape.dart`, `lib/views/campaign_journey_view.dart` |
| Bundled artwork | `assets/art/` (tips, resources, ui, biomes, journey) |
| Google Play listing art (not bundled) | `docs/media/pathwise-feature-graphic.png`, `docs/media/pathwise-play-icon.png`, `docs/media/play-games/` |
| Sound effects | `assets/audio/`, `lib/logic/sound_service.dart` |
| Haptics | `lib/logic/haptic_service.dart` |

The home screen places the Fortune Wheel beside streak and hint controls, then groups campaign, Daily Challenge and Time Attack before progress shortcuts and other destinations.

Journey prepares scenery for the current and neighbouring chapters while Home is visible, and warms the platform image cache in the background. Returning from campaign results preloads the current chapter before the transition. A level launched from Home replaces its results with Journey directly. A level launched from Journey reveals the existing map. The laid-out scroll position reflects the newly unlocked level on its first visible frame. Scenery is fetched as the player scrolls; the finite set of Journey textures is retained for subsequent visits. Journey is continuously browsable and automatically positions the current campaign level; the map keeps chapter landmarks and treasures visible without a chapter picker or manual jump controls. The current tile leaves its number unobstructed.

## Tokens

`GameTokens` holds the spacing scale (`space2xs` 4, `spaceXs` 8, `spaceSm` 12, `spaceMd` 16, `spaceLg` 24, `spaceXl` 32), radii (`smallRadius` 12, `cardRadius` 20, `dialogRadius` 26, `pillRadius`), `buttonHeight` 52, `minTouch` 48 and `contentWidth` 560. `GameText` is the type scale (`display` 34, `title` 22, `heading` 17, `body` 15, `label` 14, `caption` 12.5), all in Bricolage Grotesque and all taking a `BoardPalette`. Wrap any style in `GameText.numeric` for tabular figures; do this for balances, prices, timers and counters. Use tokens instead of literal numbers in new code.

## Semantic assets

Screens ask for a meaning, never a file. `SemanticAsset` in `lib/ui/art/game_assets.dart` has one ID per concept: `streakFlame`, `freeze`, `fortuneWheel`, `supplyCrate`, `mysteryDiscovery`, the achievement groups and tiers, one ID per research item, one per boost, one per coin pack, `premium`, `themesForever`, `removeAds`, `pathTipsForever`, `completeCosmetics`, `boostsNavigation`, and the mechanic emblems. Lookups: `semanticAssetForResearch`, `semanticAssetForBoost`, `semanticAssetForMechanic`, `semanticAssetForCoinPack(productId)`, `semanticAssetForNativeAchievement` (group and tier art for the Achievements screen), and `tipAssetPath(tip)` for tip variants.

Every semantic ID resolves to a distinct bundled illustration. Keep the ID-to-path mapping in `lib/ui/art/game_assets.dart`; screens never name files directly. Add an ID and its finished artwork together, use a distinct illustration for each research item and achievement group or tier, and validate that every registered file exists and contains visible pixels with `test/architecture/asset_validation_test.dart`.

Show semantic art with `SemanticAssetImage(asset, size:)`. Render tip variants and chapter landmarks through `SemanticAssetImage.path`. Functional controls use Material glyphs in the theme’s foreground color.

## Shared components

All in `lib/ui/game_components.dart`, theme-aware, 48dp touch targets, and safe at large text scales.

| Component | Use |
| --- | --- |
| `GamePageHeader` (`GameHeaderVariant.standard/hero/compact`) | In-body page title with optional subtitle, leading and trailing (usually `BalanceChip`) |
| `BalanceChip(coins, onTap)` | Shared coin balance for Home, Store and other pages; a credited Store ad reward counts the balance upward and briefly floats `+N` above the chip |
| `GameButton` (`GameButtonVariant.primary/secondary/rewarded/tertiary/purchase`) | Full-width action. One primary per section. `purchase` takes `price`; an unaffordable purchase stays tappable so the caller can explain. `rewarded` is for watching a video. Pass `expand: false` inside a `Row`, `Wrap` or dialog. `compact: true` draws a 40dp pill inside a 48dp tappable area for dense rows and cards; an empty label with a `purchase` price shows only the coin and amount |
| `GameCard` | Existing flat card, `selected` for an active state |
| `GameProgressBar(value, label, valueLabel)` | Labelled `GameBar` |
| `SegmentIndicator(filled, total)` | Discrete progress (research ranks, the 4-step Power Surge unlock, the fourth-video bonus); falls back to a bar above 12 segments |
| `StatGroupCard(items: [StatItem])` | One horizontal card of two to four values separated by dividers, for results and profile summaries. Replaces separate stat tiles |
| `AchievementBanner` | Achievement row with category art, reward and progress |
| `ResultsScaffold(title, subtitle, hero, summary, rewards, navigation)` | End-of-round layout. Campaign results show the current chapter’s Journey landmark above the earned stars. The celebration group (hero, title, subtitle) and the results group (summary, rewards) are grouped in the space above a pinned `ResultNavigation`, so the screen is balanced rather than top-heavy; the content scrolls when it does not fit |
| `ResultNavigation(primary, secondary)` | One full-width primary action and compact secondary actions two per line (one per line at very large text). Shared by Campaign, Daily and Time Attack |
| `CosmeticGridCard` (`CosmeticStatus`) | The one card for Themes and Path tips: preview (tap previews, never equips), name, optional meta and one compact control (price, Equip or Equipped). `cosmeticColumns` gives three columns above 450dp at the default text scale and two otherwise; `cosmeticExtent` grows the row height with the text scale |
| `WeeklyCalendarCell` (`WeeklyCellState`) | Day in the weekly streak row. Completed days retain their number and show a check. Each accessibility label includes the full date, whether it is today, and the recorded status. |
| `CheckpointIndicator` (`CheckpointState`) | Numbered checkpoint dot (reached, current, upcoming) |
| `GameStatePanel.empty/loading/error` | Non-content states, error offers a retry action |
| `showStandardDialog` | Confirm and cancel on top of `GameDialog`, resolves to a `bool` |

Page titles match everywhere: `GamePageHeader` and the theme's `AppBarTheme.titleTextStyle` both use the `GameText.title` size and weight (22, w800). New screens use these instead of private copies. If a screen needs a variation, extend the shared component.

## Screen rules in use

- Results (campaign level, Daily, Time Attack) use `ResultsScaffold` with a `ResultNavigation`. Campaign: one `StatGroupCard` (coins earned | time), a concise line for credited milestone coins and any included wheel bonus, a compact horizontal `MysteryDiscoveryCard`, the compact multiplier card (heading and Optional, the track, Stop, one explanation line; stopped in the same footprint with "Watch ad · +N coins"; collected as one line "3× bonus collected! N extra coins added.") and an achievement banner only when something unlocked. The campaign earned total stays unchanged while the rewarded ad is covering the screen, then counts up from its prior value after the ad flow returns. The actual extra amount animates inline beside the coin stat. Navigation uses Next level as the primary, with equal-width borderless Replay and Journey actions below it. Share milestone is centered on its own row when offered. Return to Journey is the primary when there is no next level. Continue is never blocked by an ad state. Results scroll on smaller screens and at larger text sizes.
- Home: one primary action (Continue · Level N) in the campaign hero with chapter progress, before the streak, hints and Fortune Wheel shortcuts. The Daily card states its status in text (Not started, In progress, Completed) with `CheckpointIndicator`s. The Fortune Wheel shortcut shows free spin, a countdown or Unavailable. Progress and Explore cards are tappable over their whole surface and carry a spoken label.
- Gameplay: the hint message and board-rules button sit in a fixed-height status line so the board never moves. Timers and counters use tabular figures. The app bar and banner slot remain mounted during a crate flight through completion. The crate keeps the same vertical trajectory if the banner height changes.
- Onboarding and mechanic tutorials keep a reserved text area above the board; Restart is secondary and always present (disabled until it applies); Skip has a 48dp target. Practice boards use gameplay feedback for accepted moves, mechanic transitions, rejections and completed routes. `MechanicEmblem` shows its dedicated mechanic illustration.
- Daily and streak: the Daily streak screen shows the flame hero, a seven-day `WeeklyCalendarCell` row built from stored history (`StreakViewModel.week`), the next Daily reward and Streak Freeze cost and capacity, and one action: Start Daily, Resume Daily, Recover streak or View today's Daily. In play, a Daily shows "Checkpoint X of Y" and the readable date. The final Daily result shows the streak (animated only when this completion raised it, never under reduced motion), the week, a freeze note when a freeze saved the streak, one stat card with Completion time, Personal best (route colour when new) and hints used ("1 hint used", "2 hints used"), and the coins actually granted; on a repeat completion it says today's reward is already collected. Actions: Done (primary, full width), Share result and Replay side by side. Streak rules are unchanged.
- Time Attack: the selection screen lists 1, 3 and 5 minute cards with the best score or "No record yet" and a single "Start N-minute challenge" button (`TimeAttackViewModel`). The HUD shows time (heavier and in the route colour under 10 seconds, no flashing), Score and Solved; internal layout names are never shown. Results (`TimeAttackResults`) use `ResultsScaffold` with earned coins and solve-time records shown only when present. Actions: Play again (primary) with Submit score when ranked, Share score and Home as compact actions. Time Attack never shows a streak.
- Achievements (`PlayGamesView`): `GamePageHeader` with a filter icon and `BalanceChip`; one slim overview row (N of total earned, rewards ready, bar); exactly one selector, In progress | Earned, which opens on Earned when a reward is waiting so pending rewards come first. Earned lists everything unlocked, with a 'Ready to claim · N' section on top and then 'Claimed'. Category filtering is a bottom sheet behind the filter icon (only groups that exist) with one dismissible chip while active. Rows are flat and about 64–72dp: a claimable row has a warm tint and a compact Claim with the coin amount, an in-progress row has a 6dp bar with 'x of y' and the reward on one baseline, a claimed row has a quieter direct share control. One lazy `SliverList`; claiming is guarded against a second tap, rolls back on failure and keeps the row in place until the tab or category changes. Sync status is a quiet footer; a real sync failure adds one line near the top. Art comes from `semanticAssetForNativeAchievement`, including distinct long-term Campaign and Daily tiers. Completion banners offer sharing according to the player preference. Statistics shows one compact Achievements card that opens this screen.
- Statistics: a chapter summary ("Chapter 1 · First Light", "4 of 25 puzzles complete", "Next level · 5"), one overview card (Puzzles solved, Hint-free solves, Play time), then single Campaign (levels completed, stars, Fastest clear only when recorded, star distribution), Daily (Completed, Current streak, Best streak, Best completion time, "1 day" or "N days"), Time Attack (1, 3 and 5 minute bests or "Not played" and "Most puzzles in one run", followed by recent runs labelled by recency, duration, clears, and score) and Collection sections (themes and path tips counted with any entitlements) and one Achievements summary card. Streaks are the play streak that the Daily result shows.
- Settings: About & support includes the configured public privacy policy. Sections with header semantics, a Version row, an inline volume slider shown while sound effects are enabled, reminders that say whether notifications are blocked in Android, and cloud save statuses that say whether progress is only on this device ("Not signed in. Saved on this device", "Offline. Will sync later").
- Fortune Wheel: the result ("Coins added to your balance") appears only after the prize is credited and saved; while saving it says "Adding your coins…". The wheel stays close to its actions before a result. The ad button prepares and watches in one tap, with a bounded load wait, an offline hint and a retry state. The free-spin control uses the same busy guard through countdown expiry.
- Hint dialog (`showHintShop`): shows the hint inventory, a rewarded "Watch a video for 1 hint" button with a state line for an unsuccessful video attempt and a confirmation after the hint is saved, and a purchase button with the price and the coin shortfall. Supply crate dialog: the crate shows the coin amount and explains that the player earns it by finishing the video, with `SemanticAsset.supplyCrate`.
- Store: tabs Themes, Path tips, Coins and Premium under a `GamePageHeader` with `BalanceChip`. Themes and Path tips use `CosmeticGridCard` (preview on tap that never equips, name and one compact control: price, Equip or Equipped), then a full-width collection progress and share footer; previews contain no per-item share action or redundant ownership/price copy. Buying equips in the same atomic save; only the selected tab builds, and each tab restores its scroll position. Coins: a Free coins banner (one coin illustration, '+20 coins', 'N of 6 claimed today', one 'Watch ad' button that prepares and plays the video in one tap, a segmented fourth-video bonus). Once an ad reward is saved, the header balance counts upward from its prior value and a short `+N` tag floats above the balance using the actual credited amount. The tab also has a two-column family of equal pack tiles, each with a route-coloured price strip fused to the bottom (the fifth pack is centered at the same width); when Google Play has no prices, one shared status line replaces per-tile messages. Premium: one Premium hero, then one Complete Cosmetics offer and three individual upgrades (Remove Ads, Themes Forever, Path Tips Forever). Each of the five products appears exactly once; there is no comparison matrix. Capabilities come from `productCapabilities`; product status reflects overlapping ownership (Owned, Included with your purchase, Already covered, Pending, Unavailable or a localized price). Premium lists themes, path tips and banner/exit ad removal on its featured offer. Never show an invented discount or coin bonus.
- Research and Boosts (`ProgressionView`): Research | Boosts is the only selector. Research: a slim summary row (ranks purchased of total and a bar) and flat rows under 'Coin earnings', 'Supply crates' and 'Boost upgrades': distinct semantic artwork, name, one benefit line, compact coin-price button, then 'Rank n / max', a `SegmentIndicator` and the effect. Ranks show current and next cumulative effects, including prerequisites where locked. A maxed row shows its current effect and omits the next rank and price. Boosts has one management row per type showing the multiplier, effective duration, reserve count, and applicable Activate, Buy and Watch ad actions. The active countdown and confirmed early stop stay in a separate summary. Stopping a boost consumes its remaining time. Power Surge shows 'Free boost unlock · 0/4' as four segments; its coin purchase never looks locked. Only one boost can be active at a time; Research purchases, boost purchases and boost activation wait for the save. A failed save rolls back the balance and progression; controls guard against duplicate taps.
- Rewarded actions (crate, mystery discovery, multiplier bonus) use `GameButtonVariant.rewarded`; the alternative is always a visible tertiary or secondary action.

## Themes and accessibility

`test/model/theme_contrast_test.dart` checks every palette in `PathwiseTheme.values`. Text must reach 4.5:1 and meaningful graphics 3:1 against the colour actually behind them. Cosmetic artwork in the Store is shown as it is; only the tip on the board gets a contrast halo, and only on the High Contrast and AMOLED themes.

Applying a theme swaps the full palette immediately. It does not crossfade colors, avoiding flashes that pair foregrounds with the wrong surfaces.

## Visual regression

`test/widgets/ui_captures_test.dart` renders the main screens on six reference themes and at several viewports and text scales, and fails on overflow. Run it with `PATHWISE_CAPTURE_DIR=/path flutter test test/widgets/ui_captures_test.dart` to write PNGs, then look at them. Artwork transparency and references are checked by `test/architecture/asset_validation_test.dart`.

## Attribution

The Bricolage Grotesque font keeps its SIL Open Font License notice (`assets/fonts/OFL.txt`), registered in `lib/main.dart`. The project is distributed under GPL-3.0 and adapts structure from [shenmareparas/Chess](https://github.com/shenmareparas/Chess); keep the attribution in the README.
