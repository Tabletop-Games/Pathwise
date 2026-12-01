# UI overhaul audit

Pathwise uses the Journey as its visual anchor: illustrated objects carry meaning, theme palettes govern surfaces, and the next action has priority over supporting numbers. Home leads with the campaign. Results group the celebration and performance. The marketplace has a featured permanent bundle and a separate, compact set of individual upgrades.

This inventory carries forward the source review from `87e6570` through `1d12a55` and records the final refinement against that checkpoint. It covers 87 files (68 Dart and 19 Android). The final refinement changes 18 inventoried files and retains 69. Test and documentation changes are counted separately. The last column records runtime, rollout or artwork follow-up. This is source review. Tests, static analysis, builds, emulator use, runtime visuals and final artwork generation were excluded.

Store Themes, Path tips and both previews are protected. The Daily flame, seven-day calendar and Journey landscape art are also protected. Existing review notes for unchanged files describe decisions carried forward from the checkpoint.

| File | Purpose and finding | Review and decision | Remaining |
| --- | --- | --- | --- |
| `lib/main.dart` | Save startup, theme, services, first route | Reviewed. One startup path shows the saved theme while the local catalogue and clock initialize, offers retry on initialization errors and attaches the protected recovery model on a failed save read. | Cold start and recovery walkthrough |
| `lib/model/app_themes.dart` | Palette and typography | Reviewed. Reviewed all palette roles, shared type, Android AppBar defaults and light/dark surfaces. Retained palette values. Shared reward text now chooses a stronger contrasting ink. | Inspect each theme at runtime |
| `lib/ui/game_ui.dart` | Tokens, surfaces, controls and dialogs | Consolidate. Added a themed, safe-area and keyboard-aware sheet entry and a shared numeric input for chapter and level navigation. | Large-text walkthrough |
| `lib/ui/game_components.dart` | Shared page, result, cosmetic and progress widgets | Consolidate. Replaced unused locked and reward variants of the result achievement banner with a single tappable unlock presentation. | Large-text walkthrough |
| `lib/ui/game_art.dart` | Shared illustration rendering | Reviewed. Wheel artwork has one semantic reference. Retained display-size decoding. | Remaining ArtKind aliases can be evaluated individually |
| `lib/ui/art/game_assets.dart` | Asset registry and painter cache | Refine. Registered campaign mastery and two new Daily badge tiers with dedicated artwork requirements and a common placeholder. | Replace placeholders after Hydrogen delivery |
| `lib/ui/art/control_art.dart` | Functional control glyphs | Reviewed. Retained the compiled functional glyphs. | Local touch-target walkthrough |
| `lib/ui/art/vector_path.dart` | Vector commands used by functional artwork | Reviewed. Retained the restricted parser and compiled-path contract. | — |
| `lib/viewmodels/home_viewmodel.dart` | Home status and puzzle entry | Reviewed. Kept puzzle loading and ad lifecycle coordination. Formatting-only diff. | — |
| `lib/viewmodels/streak_viewmodel.dart` | Calendar and recovery labels | Reviewed. Retained the rolling history and recovery target. Formatting-only diff. | — |
| `lib/viewmodels/statistics_viewmodel.dart` | Personal records | Reviewed. Chapter progress counts actual solves, including when debug unlocks are on. | — |
| `lib/viewmodels/crate_viewmodel.dart` | Crate video and reward coordination | Reviewed. The claim outcome still comes from the saved reward transaction. | — |
| `lib/viewmodels/time_attack_viewmodel.dart` | Mode selection and run records | Reviewed. Retained duration and ranked-score rules. The result headline represents a completed run without assuming how it ended. | Ranked submission walkthrough |
| `lib/views/main_menu_view.dart` | Campaign, Daily, shortcuts and pending rewards | Refine. Campaign precedes shortcuts and labels the level it will actually open. The wheel shortcut shows a paused free spin when the clock is unavailable. | Local check of text scaling and the two-column shortcuts |
| `lib/views/campaign_journey_view.dart` | Lazy map, jumps and pending treasures | Redesign the chapter chooser with existing biome art, counts and a bounded window led by the current chapter. Consolidate numeric jumps and treasure modals. Remove the icon competing with the current level number. | Local jump and navigation behavior |
| `lib/views/journey_landscape.dart` | Terrain, crossings, trails and props | Reviewed. Reviewed biome fills, scene blending, crossings, spline, bridges and landmark layers. Skips scene bands outside the viewport before accessing art. Kept all Journey textures. | Compare map rendering and scrolling on Android |
| `lib/views/journey_rewards.dart` | Discovery and completion multiplier | Reviewed. Reviewed reveal mask, reward presentation, multiplier selection, ad retry and reduced-motion mode. Guards duplicate multiplier claims and keeps retry wording concise. | Reward and ad walkthrough |
| `lib/views/components/chapter_reward_dialog.dart` | Treasure claim and confirmation | Consolidate. Common dialog route with actual persisted rewards. Home opens the first available chest directly; the next chest remains available after Done. | — |
| `lib/views/puzzle_view.dart` | Game HUD, timers, mode results and hint dialog | Refine. Quiet Journey navigation, visible earned reward components, one achievement callout and applicable Time Attack stats. Retained the protected Daily celebration and calendar. | Per-mode walkthrough |
| `lib/views/components/puzzle_board.dart` | Board layers, route and collision feedback | Reviewed. Reviewed pointer sampling, portal boundaries, rejected moves, route trimming and paint layers. Clears stale drag and spring state on board replacement. Retained wall geometry and rules. | Pointer and reduced-motion walkthrough |
| `lib/views/level_one_demo.dart` | First interactive route | Reviewed. Shortened the first instruction and completion label. Retained the stable board area. | Local tutorial walkthrough |
| `lib/views/mechanic_tutorial_view.dart` | Walls, ice, keys and portals | Reviewed. Shortened success prompts after each mechanic is demonstrated. | Local tutorial walkthrough |
| `lib/views/streak_view.dart` | Current streak, history and freezes | Reviewed. Removed the duplicate freeze price. The purchase action still carries price and accessibility text. | Local calendar and recovery walkthrough |
| `lib/views/falling_crate.dart` | Falling overlay and reward dialog | Refine. Preserve the vertical trajectory during banner height changes. Retain collection, flight timing and reward eligibility. | Local transition and ad-state walkthrough |
| `lib/views/fortune_view.dart` | Wheel, cooldown and reward settlement | Refine. Remove the idle result gap, add on-demand rewarded video and retry, and maintain the free-spin guard through cooldown expiry. | Local motion, cooldown and ad walkthrough |
| `lib/views/play_games_view.dart` | Achievement filtering, claims and sharing | Refine. Retain one segment selector and lazy list. Differentiate badge tiers, quiet the claimed share action and consolidate the filter sheet. | Local review with enlarged text and account sync states |
| `lib/views/progression_view.dart` | Research, boost inventory and shop | Consolidate inventory and shop into one Boost listing per type, with a separate active countdown. Refine Research with current and next cumulative effects. | Purchase and ad walkthrough |
| `lib/views/store_view.dart` | Cosmetics, coins and permanent products | Refine Coins and Premium. Equal coin tiles, one billing status and clearer entitlement summary. Protect Themes, Path tips and their previews. | Local large-text and billing walkthrough |
| `lib/views/settings_view.dart` | Preferences and Statistics | Refine inline audio, Settings icons and Statistics chapter hierarchy. Recent Time Attack runs show recency, duration, clears and score from distinct saved sessions. | Android reminders and large-text walkthrough |
| `lib/views/cloud_save_section.dart` | Cloud status, conflicts and backup recovery | Consolidate. Fixed a shared-dialog call for cloud conflict recovery. | Play Games walkthrough |
| `lib/views/share_view.dart` | Android share actions and preview helpers | Remove redundant implementation. Removed test-only preview and celebration widgets. Retain the Android share control. | Consistency sweep of generated platform copy |
| `lib/views/developer_view.dart` | Debug dashboard, puzzle tools and diagnostic routes | Reviewed. Reviewed dashboard, certified solution preview, sound and haptic playback and reminder diagnostics. Reviewed Luna’s status and accessibility changes; all routes remain debug-only. | Debug-only walkthrough |
| `lib/views/connection_view.dart` | Once-per-session offline notice | Reviewed. Retained the one-notice lifecycle and nonblocking offline play policy. | Local connection-flapping walkthrough |
| `lib/views/components/ad_banner.dart` | Adaptive ad slot | Reviewed. Retained request identity, disposal and ad-free handling. | Local check of measured slot behavior during crate transitions |
| `lib/views/components/brand_mark.dart` | Functional Pathwise route mark | Reviewed. Retained the existing route shape and theme colors. | — |
| `lib/views/components/economy_navigation.dart` | Coin shortfall flow | Reviewed. Kept the exact shortfall and store handoff with no automatic spend. | — |
| `lib/views/components/tip_art.dart` | Equipped tip and cosmetic preview | Reviewed. Retained the contrast halo and cached image used by the board. | — |
| `lib/model/app_model.dart` | UI-visible save and economy state | Refine. Serialize coin cosmetic mutations across themes and tips. Notify listeners after restoring prior state on a failed save. | Regression verification |
| `lib/model/native_achievements.dart` | Achievement titles, descriptions and conditions | Refine Daily achievement descriptions. Preserve identifiers, eligibility and reward amounts. | Play Games catalogue setup |
| `lib/model/product_catalog.dart` | Paid product catalogue | Reviewed. Personally checked Luna’s mapping of exactly five permanent products and unchanged coin packs. | Configure current IDs in Play Console |
| `lib/model/entitlements.dart` | Capability union and overlap status | Reviewed. Personally checked Luna’s composition and store status changes. | Verify on the Play internal track |
| `lib/logic/billing_service.dart` | Billing status, verification and restore | Reviewed. Existing service queries the catalogue and dispatches verified product IDs. | Play Console and license-tester verification |
| `lib/logic/achievement_sync.dart` | Play Games status and confirmed progress | Reviewed. Reviewed foreground, account changes, configured IDs, save confirmation and service failures. Exceptions report the unavailable state without preventing local progress. | Account-switch walkthrough |
| `lib/logic/social_sharing.dart` | Platform sharing and share text | Reviewed. Reviewed Android chooser, optional platforms, clipboard and result templates. Reviewed Luna’s copy and bounded X text including long headings. | Android and partner-app walkthrough |
| `lib/logic/notification_service.dart` | Daily and streak reminders | Reviewed. Reviewed permission, quiet hours, scheduling priority, invites, streaks, daily reminders and debug delivery. Reviewed Luna’s copy and used calendar dates for next-day scheduling. | Android permission and delivery walkthrough |
| `lib/logic/update_service.dart` | Update availability | Reviewed. Retained Android-only update requests and existing failure outcomes. | Local Play update check |
| `lib/cloud/cloud_save_format.dart` | Cloud data and conflict digest | Reviewed. Digest covers current entitlement keys without a separate fixed whitelist. | — |

| `lib/cloud/cloud_sync_service.dart` | Sync and recovery outcomes | Reviewed. Blocks automatic uploads from an unreadable save, serializes conflict choices and reports a corrupt backup. | — |
| `lib/cloud/cloud_save_provider.dart` | Native and debug cloud outcomes | Reviewed. Retained Android sign-in, error mapping, conflict handling and debug separation. | — |
| `lib/logic/game_state_storage.dart` | Save read and recovery boundary | Reviewed. Preserves unreadable raw data before an explicit validated replacement. | — |
| `lib/logic/catalogue_runtime.dart` | Unavailable campaign state | Reviewed. Retained strict signed production fallback and offline catalogue behavior. | — |
| `lib/logic/ad_service.dart` | Video availability, privacy and reward state | Consolidate. Share one bounded rewarded-video load wait across Coins and the Fortune Wheel. | — |
| `lib/logic/connectivity_service.dart` | Online, checking and offline signals | Reviewed. Retained shared probing, confirmation and retry. No screen adds its own probe. | — |
| `lib/logic/play_games.dart` | Play Games sign-in, scores and leaderboard entry | Reviewed. Retained Android bridge and unavailable fallback. | — |
| `lib/logic/mechanic_tutorials.dart` | Tutorial selection and sequencing | Reviewed. Retained the deterministic order and explicit finish or skip policy. | — |
| `lib/model/game_state.dart` | Mode and puzzle titles | Reviewed. Standardized the Daily Challenge title. Puzzle identifiers and scheduling are retained. | — |
| `lib/model/economy_activity.dart` | Diagnostic economy event names and wallet bands | Reviewed. Retained diagnostic events, their labels and existing save keys. | — |
| `lib/model/economy.dart` | Tip names, rarities and ledger labels | Reviewed. Reviewed presentation labels and wallet use. Retained prices, rewards and tiers. | — |
| `lib/model/progression.dart` | Research and Boost names, effects and states | Reviewed. Reviewed visible rank, eligibility, multiplier and effective duration inputs. Retained domain values. | — |
| `lib/model/journey.dart` | Chapter names and discovery presentation inputs | Reviewed. Reviewed deterministic title and reward selection, chapter counts, and multiplier regions. Retained ordering and values. | — |
| `lib/model/time_attack.dart` | Run stats and ranking eligibility | Reviewed. Reviewed duration, score, averages, personal records and ranked eligibility used in results. | — |
| `lib/model/user_preferences.dart` | Theme labels and preference defaults | Reviewed. Reviewed theme names and fallback behavior for saved settings. | — |
| `lib/model/notification_preferences.dart` | Reminder options and time bounds | Reviewed. Reviewed stored defaults and settings input ranges. | — |
| `lib/model/fortune.dart` | Prize labels and cooldown state | Reviewed. Reviewed result display inputs, fixed prize artwork order and clock states. | — |
| `lib/model/play_streak.dart` | Calendar and recovery state | Reviewed. Checked protected, recovered, missed and completed days and their streak-count behavior. Retained recovery rules. | — |
| `lib/logic/sound_service.dart` | Audible action and diagnostic feedback | Reviewed. Retained volume, preview, lifecycle and native fallback contracts. | Android audio walkthrough |
| `lib/logic/haptic_service.dart` | Tactile action and diagnostic feedback | Reviewed. Retained deduplication and lifecycle suppression. | Android haptics walkthrough |
| `lib/logic/tip_tracker.dart` | Transient drag visuals | Reviewed. Retained pointer interpolation, legal steps, portal jumps and resting positions. | Pointer walkthrough |

### Android presentation surfaces

The launcher variants, their vector layers, splash resources and notification icon are intentionally retained. The native Google screens remain owned by Google Play; this audit covers Pathwise’s entry and outcome handling.

| File under `android/app/` | Review and decision |
| --- | --- |
| `build.gradle` | Reviewed. Retained the production and debug launcher labels, versions and application identities. |
| `src/main/AndroidManifest.xml` | Reviewed. Reviewed app label, launcher and activity theme selection, receiver registration and notification permission. |
| `src/main/java/com/shenmareparas/pathwise/MainActivity.java` | Reviewed. Reviewed Android chooser title and platform share destinations, Play Games presentation and Android notification prompts. |
| `src/main/java/com/shenmareparas/pathwise/CloudSaveChannel.java` | Reviewed. Reviewed native sign-in, conflict and failure results. Flutter converts bridge errors to player-facing states. |
| `src/main/java/com/shenmareparas/pathwise/NotificationHelper.java` | Reviewed. Reviewed channel names, permission gating, device settings link and notification display. |
| `src/main/java/com/shenmareparas/pathwise/NotificationReceiver.java` | Reviewed. Reviewed scheduled delivery, reboot/timezone recovery and fallback notification copy. |
| `src/main/res/drawable/launch_background.xml` | Reviewed. Retained black fallback canvas with centred route launcher. |
| `src/main/res/drawable-v21/launch_background.xml` | Reviewed. Retained matching fallback canvas and launcher. |
| `src/main/res/values/styles.xml` | Reviewed. Retained matching base launch and normal window backgrounds. |
| `src/main/res/values-night/styles.xml` | Reviewed. Retained matching night launch and normal window backgrounds. |
| `src/main/res/values-v31/styles.xml` | Reviewed. Retained Android 12+ splash background and launcher reference. |
| `src/main/res/values-night-v31/styles.xml` | Reviewed. Retained matching night splash reference. |
| `src/main/res/drawable/ic_notification.xml` | Reviewed. Retained the monochrome notification glyph. |
| `src/main/res/drawable/pathwise_background.xml` | Reviewed. Retained the launcher’s Field green background. |
| `src/main/res/drawable/pathwise_foreground.xml` | Reviewed. Retained the route foreground and insets. |
| `src/main/res/drawable/pathwise_monochrome.xml` | Reviewed. Retained the themed launcher silhouette. |
| `src/main/res/mipmap-anydpi/pathwise_route_launcher.xml` | Reviewed. Retained the fallback vector launcher. |
| `src/main/res/mipmap-anydpi-v26/pathwise_route_launcher.xml` | Reviewed. Retained adaptive foreground and background. |
| `src/main/res/mipmap-anydpi-v33/pathwise_route_launcher.xml` | Reviewed. Retained adaptive, themed and monochrome layers. |

The remaining inventoried surfaces retain their checkpoint disposition. The native monotonic clock bridge and the engine’s text board renderer were checked for scope. The former exposes no screen and the latter serves logs and tooling. No additional Android presentation sources were identified.

The reported white control beside Journey’s numeric dialog has no matching Journey route or widget in the source. Its origin needs the device or screenshot. No Journey performance timings were gathered in this source-only pass.

Play Console registration and license-tester validation remain rollout work. The artwork handoff tracks the placeholder assets for Hydrogen.
