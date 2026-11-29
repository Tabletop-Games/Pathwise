# UI overhaul audit

Pathwise uses the Journey as its visual anchor: illustrated objects carry meaning, theme palettes govern surfaces, and the next action has priority over supporting numbers. Home leads with the campaign. Results group the celebration and performance. The marketplace has a featured permanent bundle and a separate, compact set of individual upgrades.

This is a source review. **Reviewed** means the relevant interaction and composition were personally evaluated. **Partial** means specific paths were read and reviewed, with the named paths still open. **Open** means a file was inventoried only. A format-only diff does not count as a redesign.

| File | Purpose and finding | Review and decision | Remaining |
| --- | --- | --- | --- |
| `lib/main.dart` | Save startup, theme, services, first route | Partial. Retained Android startup and provider ownership. Formatting-only diff. | Cold start, save recovery and every launch state |
| `lib/model/app_themes.dart` | Palette and typography | Partial. Use the existing AppBar title style in Settings and Fortune. | Full palette and semantic role sweep |
| `lib/ui/game_ui.dart` | Tokens, surfaces, controls and dialogs | Partial. Retained the theme lookup, typography and low-level primitives. | Consolidate overlapping old and new button families |
| `lib/ui/game_components.dart` | Shared page, result, cosmetic and progress widgets | Partial. Kept the existing contracts, grouped result content above its actions, and let long labels grow or wrap. | Review every control and state |
| `lib/ui/game_art.dart` | Shared illustration rendering | Reviewed. Wheel artwork has one semantic reference. Retained display-size decoding. | Remaining ArtKind aliases can be evaluated individually |
| `lib/ui/art/game_assets.dart` | Asset registry and painter cache | Reviewed. Removed the obsolete Complete Premium entry and reused semantic wheel and Daily artwork. | Replace placeholders after Hydrogen delivery |
| `lib/ui/art/control_art.dart` | Functional control glyphs | Reviewed. Retained the compiled functional glyphs. | Local touch-target walkthrough |
| `lib/ui/art/vector_path.dart` | Vector commands used by functional artwork | Reviewed. Retained the restricted parser and compiled-path contract. | — |
| `lib/viewmodels/home_viewmodel.dart` | Home status and puzzle entry | Reviewed. Kept puzzle loading and ad lifecycle coordination. Formatting-only diff. | — |
| `lib/viewmodels/streak_viewmodel.dart` | Calendar and recovery labels | Reviewed. Retained the rolling history and recovery target. Formatting-only diff. | — |
| `lib/viewmodels/statistics_viewmodel.dart` | Personal records | Reviewed. Chapter progress counts actual solves, including when debug unlocks are on. | — |
| `lib/viewmodels/crate_viewmodel.dart` | Crate video and reward coordination | Reviewed. The claim outcome still comes from the saved reward transaction. | — |
| `lib/viewmodels/time_attack_viewmodel.dart` | Mode selection and run records | Partial. Existing three durations and record calculations retained. | Review restart and rank eligibility presentation |
| `lib/views/main_menu_view.dart` | Campaign, Daily, shortcuts and pending rewards | Reviewed. Campaign precedes shortcuts, Journey summary omits the repeated level, and the Journey entry guards against a second navigation. | Local check of text scaling and the two-column shortcuts |
| `lib/views/campaign_journey_view.dart` | Lazy map, jumps and pending treasures | Reviewed. One recenter control, chapter-based prefetch, direct claim for one chest. | Local jump and navigation behavior |
| `lib/views/journey_landscape.dart` | Terrain, crossings, trails and props | Partial. Preserved the established artwork and viewport painter. | Review raster work within all painter layers |
| `lib/views/journey_rewards.dart` | Discovery and completion multiplier | Partial. Retained the compact reveal, multiplier eligibility and credited amount. | Detailed discovery masking, ad and theme-state sweep |
| `lib/views/components/chapter_reward_dialog.dart` | Treasure claim and confirmation | Reviewed. Home and Journey enter the same dialog. Retained actual persisted rewards. | — |
| `lib/views/puzzle_view.dart` | Game HUD, timers, mode results and hint dialog | Partial. Used Daily semantic art and separated already-collected rewards from a failed save. Campaign, Daily and Time Attack inherit the grouped result composition. | Full HUD, hints, loading, and per-mode result polish |
| `lib/views/components/puzzle_board.dart` | Board layers, route and collision feedback | Partial. Read the rendering split and wall feedback inputs. Retained gameplay and geometry. | Full pointer and painter review |
| `lib/views/level_one_demo.dart` | First interactive route | Reviewed. Shortened the first instruction and completion label. Retained the stable board area. | Local tutorial walkthrough |
| `lib/views/mechanic_tutorial_view.dart` | Walls, ice, keys and portals | Reviewed. Shortened success prompts after each mechanic is demonstrated. | Local tutorial walkthrough |
| `lib/views/streak_view.dart` | Current streak, history and freezes | Reviewed. Removed the duplicate freeze price. The purchase action still carries price and accessibility text. | Local calendar and recovery walkthrough |
| `lib/views/falling_crate.dart` | Falling overlay and reward dialog | Reviewed. Kept the flight state and made the watch-to-earn instruction concise. | Local transition and ad-state walkthrough |
| `lib/views/fortune_view.dart` | Wheel, cooldown and reward settlement | Reviewed. Removed the duplicate spin target, reused wheel artwork and surfaced a save retry. | Local motion, cooldown and ad walkthrough |
| `lib/views/play_games_view.dart` | Achievement filtering, claims and sharing | Reviewed. Added category fallback glyphs, a wrapping overview and sharing after claims. Kept lazy rows and completion ordering. | Local review with enlarged text and account sync states |
| `lib/views/progression_view.dart` | Research, boost inventory and shop | Partial. Reviewed the delegated layout changes and existing single selector. Trimmed the summary and corrected boost units. | Full review of each research rank and boost state |
| `lib/views/store_view.dart` | Cosmetics, coins and permanent products | Reviewed. Removed the Premium comparison matrix and duplicate offers, kept localized prices, and made inactive tabs lazy. Retained shared cosmetic tiles, atomic equip, and the optional coin video. | Local large-text and billing walkthrough |
| `lib/views/settings_view.dart` | Preferences and Statistics | Partial. Used the shared AppBar title style and corrected calculated chapter progress. | Full utility and personal-record composition pass |
| `lib/views/cloud_save_section.dart` | Cloud status, conflicts and backup recovery | Partial. Removed a duplicate title. Existing confirmation prompts remain. | Full conflict and recovery audit |
| `lib/views/share_view.dart` | Android share actions and preview helpers | Reviewed. Production share opens the system chooser. Retained the preview helper pending a separate decision on its test-only route. | Consistency sweep of generated platform copy |
| `lib/views/developer_view.dart` | Debug dashboard, puzzle tools and diagnostic routes | Partial. Inspected the dashboard entry and overview. Retained debug gating. | Review diagnostic subroutes individually |
| `lib/views/connection_view.dart` | Once-per-session offline notice | Reviewed. Retained the one-notice lifecycle and nonblocking offline play policy. | Local connection-flapping walkthrough |
| `lib/views/components/ad_banner.dart` | Adaptive ad slot | Reviewed. Retained request identity, disposal and ad-free handling. | Local check of measured slot behavior during crate transitions |
| `lib/views/components/brand_mark.dart` | Functional Pathwise route mark | Reviewed. Retained the existing route shape and theme colors. | — |
| `lib/views/components/economy_navigation.dart` | Coin shortfall flow | Reviewed. Kept the exact shortfall and store handoff with no automatic spend. | — |
| `lib/views/components/tip_art.dart` | Equipped tip and cosmetic preview | Reviewed. Retained the contrast halo and cached image used by the board. | — |
| `lib/model/app_model.dart` | UI-visible save and economy state | Partial. Reviewed the billing diff, preserved clean Daily checkpoint eligibility and restored a Fortune prize on a failed settlement save. | Full model-to-UI state audit |
| `lib/model/native_achievements.dart` | Achievement titles, descriptions and conditions | Partial. Checked the first-try metrics against actual Daily completion. | Proofread all definitions and confirm remaining metrics |
| `lib/model/product_catalog.dart` | Paid product catalogue | Reviewed. Personally checked Luna’s mapping of exactly five permanent products and unchanged coin packs. | Verify old ownership history before rollout |
| `lib/model/entitlements.dart` | Capability union and overlap status | Reviewed. Personally checked Luna’s composition and store status changes. | Verify on the Play internal track |
| `lib/logic/billing_service.dart` | Billing status, verification and restore | Reviewed for the catalogue change. Existing service queries the catalogue and dispatches verified product IDs. | Play Console and license-tester verification |
| `lib/logic/achievement_sync.dart` | Play Games status and confirmed progress | Partial. Reviewed the consumer's local fallback and claim status. | Service status and account-switch paths |
| `lib/logic/social_sharing.dart` | Platform sharing and share text | Partial. Reviewed how the existing share consumers select content and channels. | Copy and platform destination sweep |
| `lib/logic/notification_service.dart` | Daily and streak reminders | Partial. Made Daily completion explicit in reminder copy. | Invite, permission and delivery states |
| `lib/logic/update_service.dart` | Update availability | Reviewed. Retained Android-only update requests and existing failure outcomes. | Local Play update check |
| `lib/cloud/cloud_save_format.dart` | Cloud data and conflict digest | Reviewed for billing. Digest covers current entitlement keys without a separate fixed whitelist. | — |

The Android launch style resources and drawable backgrounds were reviewed together. Both Android splash paths already use the same black background and route launcher, so they were retained. The rest of the native bridge and some service message sources still need a separate inventory and source pass. The ledger is not a completed app-wide audit. No runtime, build, test, static analysis or performance checks were executed.
