# Gameplay

This is the canonical description of how Pathwise plays. Economy numbers are in [economy.md](economy.md). If the code and this file disagree, fix whichever is wrong in the same change.

## Rules

- The only legal edges join two orthogonally adjacent cells. Every grid cell is playable.
- The route starts at checkpoint 1, visits each cell exactly once, visits consecutive checkpoints in order, and ends at the highest checkpoint.
- The highest checkpoint opens only when it is the last cell left. A locally legal route can still strand cells; the player backtracks to recover.
- Start or resume a stroke at the route tip. Drag backwards along the route to retract one step at a time, press an earlier route cell to truncate there, or tap a legal neighbour.
- Movement is cardinal. The cosmetic tip follows the finger along one axis and never moves diagonally ([tip tracker](../lib/logic/tip_tracker.dart)).
- **Undo** reverts the last completed input action, including a retraction. **Clear** returns the route to checkpoint 1 and can itself be undone. Neither stops the attempt clock.
- **Hint** follows the unique verified solution. It keeps the correct prefix, retracts a divergent tail, and highlights a progressively longer correct segment. Repeating Hint while a highlight is visible reuses it. The final move is always the player's.
- Completion needs full coverage and the final checkpoint in the same accepted move. The result, rewards and any advancement are saved in one snapshot.
- Puzzles are generated on the device from their identity. Every board has exactly one solution, proved by an exact solver, and can be solved by logic without guessing. A search timeout does not count as proof. How boards are built and rated is in [puzzle-engine.md](puzzle-engine.md).

The Level 1 demo outlines one tile at a time to guide the route. Start at 1 and drag to the outlined tile.

## Mechanics

Mechanics are introduced one at a time, practised, then combined. Entering a mechanic's first board opens a short practice tutorial on an isolated board; it never grants campaign rewards or advances progression, and it can be skipped, interrupted, and replayed from Settings → Demo.

| Mechanic | Rule |
| --- | --- |
| Walls | A wall blocks the connection between two adjacent cells. On collision, the blocked segment and every segment joined to it through shared wall endpoints briefly glow red. |
| Ice | The route passes straight through an ice tile: it leaves in the direction it entered, and keeps going through further ice. |
| Keys and gates | The gate cell cannot be entered until the key cell has been visited. |
| Portals | A pair of rings. Entering either ring comes out of the other, so the route always uses the link. Which way round is part of the puzzle. |

Mechanic tiles are never checkpoints and never overlap. The solver, the logic engine, the gesture controller, restore and hint routing share one set of movement rules in `lib/logic/puzzle.dart`.

## Modes

| Mode | Description |
| --- | --- |
| **Campaign** | A campaign of up to a million certified levels, produced ahead of time ([catalogue production](catalogue-production.md)). The first 10,000 ship with the app; the rest arrive as downloads of 10,000 levels, fetched in the background before you reach them and kept for good. Offline you can play every level you have; reaching one that has not been downloaded says that the next levels need a connection, and the other modes keep working. A level is the same board for every player, on every device and after a reinstall. Levels 1–20 are open boards that teach checkpoint order. Walls arrive at level 21, ice at 61, gates at 101 and portals at 141. Each starts alone on a small guided board and is practised alone for nine levels. From level 181 mechanics combine. Difficulty rises, then holds in waves, with an easier board in every block of ten, and boards range from 4×4 to 7×7. Structure matters more than size: small boards can be hard. |
| **Daily Challenge** | Three deterministic boards for the device's local calendar day: a 4×4 and a 5×5 warm-up, then a 6×6 board whose theme changes with the day (corridors, chambers, ice, a key and gate, a portal, a bottleneck, or walls with ice). The timer carries the accumulated playing time into each stage. |
| **Time Attack** | Solve as many boards as possible in 1, 3 or 5 minutes, growing from 4×4 to 7×7 with a stable seed per run. The next board is prepared while the current one is played, and any time the player still waits for a board is given back to the run and to that board's solve time. Deadlines use Android elapsed time and boot identity, so changing the wall clock does not extend a run. Stop and Restart discard the active run. Best scores are kept per duration. |

Time Attack stays quick to read: open boards and a few simple walls, with no ice, gates or portals.

## Time and stars

- The attempt clock starts when the playable board is displayed. It does not wait for the first move and does not run while a mechanic tutorial is open or while the app is in the background. It stops at completion.
- Every campaign board has deterministic, replay-stable star thresholds derived from the board's expected solve time (`lib/logic/star_rating.dart`). `StarThresholds.rate` returns 3, 2, 1 or 0 stars. The baseline three-, two- and one-star times (10, 20 and 30 seconds) are scaled by a bounded multiplier from 1.0× to 4.0× taken from the expected time of the board's profile. The expected time is a model estimate and has not been calibrated against players.
- The gameplay star bar starts full and shrinks with elapsed time. The three stars sit on the bar, and each star loses its earnable appearance when its threshold passes. There are no threshold labels. The completion card shows the stars earned, the time and the next action.
- A replay can improve the saved best time and stars. It does not repeat first-clear rewards.

## Journey and rewards

The home screen opens Achievements, where players can claim earned rewards and see remaining milestones sorted by completion percentage. Long-term milestones include campaign, three-star, hint-free, first-try, Daily and collectible tip goals. Owned themes and tips can be equipped from the Store.

For first-try achievements, a Daily counts once when all of its checkpoints are cleared without hints or Clear. Each finished checkpoint records its eligibility so leaving the app between stages does not reset it. A saved checkpoint without that record cannot establish a first-try clear.

- Journey shows the campaign bottom to top as a lazy path of isometric platforms. It opens at the current level, supports jumping to a level or chapter, and opens a replay from any completed platform. Chapters are 25 levels.
- **Chapter treasure.** Clearing all 25 levels of a chapter makes its treasure claimable from the level results, Home or Journey. Home opens the first pending treasure directly. Journey opens a single pending treasure directly or lets the player pick from multiple chests. The results screen opens a claim popup, and dismissed rewards remain available in Journey. Return to Journey opens Journey. Claiming is local and ad-free and grants chapter-scaled coins (25 in Chapter 1 and 50 in Chapter 10) and one hint exactly once (one ledger entry and the hint in the same save).
- The campaign result and the Level 1 tutorial confirmation appear after local storage saves the solve. If a write fails, the game keeps the completed route on screen and offers a retry. A retry grants the clear reward once.
- **Completion multiplier.** After a first campaign clear, the player may stop a moving 2×/3×/4× marker (3× only when reduced motion is on). A rewarded video then grants the difference on the clear's earned coins, once per level, only after the SDK earned callback. Nothing about the clear depends on ads or the network.
- **Mystery reward.** Every tenth first campaign clear produces a mystery reward (coins, a boost, a tip or a theme) chosen deterministically from what the player does not already own. It is revealed on the results screen, claimed with a rewarded video, and can be skipped, which discards it. A claim is applied once. Items the player acquires in the meantime are replaced by a deterministic alternative.

## Daily streak

Completing today’s Daily Challenge for the first time extends the daily streak. Campaign and Time Attack do not extend it. Streak Freezes (maximum two) automatically preserve continuity over a missed day without increasing the count. Without a freeze, a missed day can be recovered until the end of the second day after it. The player must finish every Daily in order from the missed day through today. A freeze purchased during recovery can protect a later missed day and extends the recovery deadline by one day. Already missed days still need to be completed. Partial recovery never restores the streak. Recovered past days restore continuity without increasing its count; only today adds one day. Missed Daily challenges completed during recovery grant no completion reward; today’s challenge pays normally. After the deadline, the streak resets. Daily rewards grow with Journey progress, qualifying lifetime Dailies and streak tiers, as described in [economy.md](economy.md).

Daily results show a streak celebration, the last seven days of recorded completions and freezes, the run time and the saved best for that Daily. Replays start at the first Daily checkpoint and can improve the best without advancing the streak or repeating first-clear rewards. The reward breakdown appears once the completion save succeeds.

## Hints

New profiles start with three hints. The wallet is global across modes and survives new puzzles, Replay, Clear and Time Attack restarts. Hints are bought with coins or earned from a rewarded video. Per-attempt usage is kept for statistics.

## Notifications

Optional local notifications (off by default, permission requested on opt-in): a Daily Challenge reminder, a streak reminder and an invitation reminder. Timing adapts to when the player usually plays, within quiet hours (22:00–08:00 by default). Notifications are scheduled on the device and need no network.

## Sharing

Text-only results can be shared for Daily Challenge, Time Attack, campaign milestones, achievements and research milestones, through the Android share sheet. Sharing is a suggestion that can be turned off in Settings. See [social-sharing.md](social-sharing.md).
