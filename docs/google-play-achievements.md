# Google Play Games achievements

## Overview

The Android bridge uses Play Games Services v2 with optional sign-in, native achievement and leaderboard views, and 80 achievements, with incremental progress where supported. Eligibility is recorded in the local save and synchronized when Play Games is available. Native leaderboards open as read-only views when configured. There is no score submission or ranking.

## Publisher configuration

1. In Play Console open **Grow users → Play Games Services → Setup and management → Configuration**. Create or select the Play Games Services project for Pathwise. Associate `com.shenmareparas.pathwise` with an Android OAuth credential. Enter the SHA-1 for the app signing certificate in **Test and release → Setup → App integrity**. Register a second Android credential with the SHA-1 of the relevant debug or sideload signing certificate for those builds. Link the same OAuth project. Use the numeric Play Games project ID as the `PATHWISE_GAMES_PROJECT_ID` build environment variable. [Official Play Games Services v2 setup](https://developer.android.com/games/pgs/console/setup)
2. Make the achievement definitions in **Play Games Services → Setup and management → Achievements**. For a new project, use **Import → Bulk import** with the ZIP below. Google creates the resource IDs. The catalog assigns 20 points per definition. Standard entries have no step count. In a project with development achievements, reuse IDs only where the name, type, initial state, step total, and unlock criterion all match. [Official achievement setup and import](https://developer.android.com/games/pgs/integrate-achievements)
3. Copy [the ID template](../config/play-games-achievements.example.json) outside the repository. Replace each placeholder with the generated resource ID from the achievement's details. Use one distinct ID per key. Place the compact JSON map as a **string** in the external Dart configuration field `PATHWISE_GAMES_ACHIEVEMENTS`. Set `PATHWISE_GAMES_ENABLED` to true in that config. The commands below assume `jq` and the paths from [setup.md](development.md).

```sh
jq -e '[.[] | startswith("REPLACE_")] | any | not' /secure/pathwise-achievement-ids.json
jq --arg ids "$(jq -c . /secure/pathwise-achievement-ids.json)" \
  '.PATHWISE_GAMES_ENABLED = "true" | .PATHWISE_GAMES_ACHIEVEMENTS = $ids' \
  /secure/pathwise-production.json > /secure/pathwise-production.next.json &&
  mv /secure/pathwise-production.next.json /secure/pathwise-production.json
```

4. In **Play Games Services → Setup and management → Testers**, add the Google accounts or enable the app's internal test track. Use the corresponding tester account in Play Games on a Play-certified phone. Install the matching signed build. The Android credential suffices for basic achievements. Online account linking uses the separate server OAuth configuration described in [setup.md](development.md).
5. Open **Settings → Google Play Achievements → Open Google Play Achievements**. Complete sign-in if prompted. With a fresh save and test account, solve Level 1 and confirm First Steps in Google's native activity. Complete more fresh boards and confirm Getting Started tracks their number. Complete an unplayed board offline, restart offline, verify the local or pending status, reconnect, and verify the remote step count increases exactly once. Verify an unfinished Hidden achievement does not expose its description. Switch the game's account in Play Games settings, return to Pathwise, and verify status for the previous account disappears. On a second device using the same test account, confirm the unlock appears without adding coins. The catalog lists the eligibility to exercise each definition.
6. Publish the Play Games Services configuration after internal testing. Publishing this configuration and rolling out the Android listing are separate Play Console actions.

### Import archive and icons

```sh
dart run tool/export_play_games_achievements.dart /secure/pathwise-pgs-import
(cd /secure/pathwise-pgs-import && zip /secure/pathwise-pgs-achievements.zip *.csv *.png)
```

The archive has the two headerless Console CSV files and seven original 512×512 PNG category icons. Goals above 10,000 use standard Google Play achievements because incremental achievements support at most 10,000 steps; the local screen still shows their progress. Google derives the grayscale/revealed treatment from the unlocked image and masks its outer corners in native toasts. For manual entry, choose the matching icon from [the PNG directory](media/play-games). These publisher assets are outside the Android bundle. [Google icon specifications](https://developer.android.com/games/pgs/integrate-achievements#icon-guidelines)

## Eligibility and synchronization

Progression puzzle counters use unique Levels and Daily results. Time Attack achievements use finished runs at 100 points per solve, so the 300-, 600- and 1,000-point achievements need three, six and ten solves in one run (1, 3 or 5 minutes). Automated tests exercise the scoring with fixed fixtures. Human performance on generated boards has not been measured.

Three-star milestones count unique campaign levels whose best recorded star rating is three. Replays can improve a level’s rating and each level counts once. Precision requires a first clear without Clear or hints. Research counts recorded rank purchases, and the theme metric counts individual theme ownership. The starter palettes, All Themes Forever, and Premium add no steps directly. Tip milestones count owned path tips other than the starter, whether purchased or discovered. Legendary crate milestones require collecting the crates. Achievements grant no hints. Each locally earned achievement offers a one-time coin claim that increases with each higher milestone in its category from the achievements screen. Google Play confirmation alone does not grant a claim. Claims use separate wallet transaction IDs and are saved locally. Internal automatic coin achievements retain their existing rewards.

Native Daily milestones: Dates must advance and at least 20 hours of monotonic Android time must separate qualifying records. Across a reboot, current uptime must itself prove that interval. A backward clock or rapid future-date changes cannot manufacture a series of eligible solves. This conservative rule can skip valid Daily solves less than 20 hours apart or soon after a reboot. The native catalog uses cumulative Daily counts, with no clock-only streak achievement.

The local versioned snapshot records progress and recent account-specific confirmations. The SDK checks the active player before and after reads and before updates. The view labels confirmation after a fresh, non-stale Google response. Standard achievements use `unlockImmediate`. Incremental achievements use absolute `setStepsImmediate`, capped at the Console step count. Higher remote progress wins. Hidden incremental entries send the full step target at eligibility to keep them secret until earned. The app skips missing, duplicate or incompatible IDs. Pending progress is retried on resume, when qualifying counters change, and periodically in the foreground. Drawing a route can defer synchronization.

The local save is installation-wide. The first Play Games account to reconcile eligible records claims this save's achievement progress. Switching to another account still opens its native achievements. Return to the linked account to send this save's pending progress. The app refreshes account state before labeling an achievement confirmed. Google account achievements can appear on another device. Puzzle progress, coins and other save data require separate synchronization. This integration provides neither server proof for offline achievements nor ranked leaderboard submission. Time Attack result sharing omits rankings. Runtime tests on signed, publisher-configured Android builds remain required.

## Achievement inventory

Each row supplies the Console display name, description, type, initial state, steps for incremental entries, and icon. Use the configuration key to enter the resource ID assigned by Google.
| Configuration key | Achievement | Description and unlock condition | Type | Initial state | Console steps | Icon | Google ID |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `firstSteps` | First Steps | Solve your first campaign or Daily puzzle | Standard | Revealed | — | progression.png | Publisher ID pending |
| `gettingStarted` | Getting Started | Solve 10 campaign or Daily puzzles | Incremental | Revealed | 10 | progression.png | Publisher ID pending |
| `apprentice` | Puzzle Apprentice | Solve 50 campaign or Daily puzzles | Incremental | Revealed | 50 | progression.png | Publisher ID pending |
| `enthusiast` | Puzzle Enthusiast | Solve 100 campaign or Daily puzzles | Incremental | Revealed | 100 | progression.png | Publisher ID pending |
| `expert` | Puzzle Expert | Solve 500 campaign or Daily puzzles | Incremental | Revealed | 500 | progression.png | Publisher ID pending |
| `master` | Puzzle Master | Solve 1,000 campaign or Daily puzzles | Incremental | Revealed | 1000 | progression.png | Publisher ID pending |
| `legend` | Puzzle Legend | Solve 5,000 campaign or Daily puzzles | Incremental | Revealed | 5000 | progression.png | Publisher ID pending |
| `immortal` | Puzzle Immortal | Solve 10,000 campaign or Daily puzzles | Incremental | Hidden | 10000 | progression.png | Publisher ID pending |
| `starFive` | Rising Star | Earn three stars on 5 campaign levels | Incremental | Revealed | 5 | progression.png | Publisher ID pending |
| `starTen` | Star Collector | Earn three stars on 10 campaign levels | Incremental | Revealed | 10 | progression.png | Publisher ID pending |
| `starTwenty` | Star Pathfinder | Earn three stars on 20 campaign levels | Incremental | Revealed | 20 | progression.png | Publisher ID pending |
| `starFifty` | Star Explorer | Earn three stars on 50 campaign levels | Incremental | Revealed | 50 | progression.png | Publisher ID pending |
| `starHundred` | Star Expert | Earn three stars on 100 campaign levels | Incremental | Revealed | 100 | progression.png | Publisher ID pending |
| `starFiveHundred` | Star Master | Earn three stars on 500 campaign levels | Incremental | Revealed | 500 | progression.png | Publisher ID pending |
| `independent` | Independent Thinker | Solve a campaign or Daily puzzle without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `cleanSweep` | Clean Sweep | Solve 25 campaign or Daily puzzles without hints | Incremental | Revealed | 25 | skill.png | Publisher ID pending |
| `untouchable` | Untouchable | Solve 100 campaign or Daily puzzles without hints | Incremental | Revealed | 100 | skill.png | Publisher ID pending |
| `pureLogic` | Pure Logic | Solve 500 campaign or Daily puzzles without hints | Incremental | Revealed | 500 | skill.png | Publisher ID pending |
| `firstTry` | First-Try Genius | Solve a campaign or Daily puzzle on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precision` | Perfect Precision | Solve 100 campaign or Daily puzzles on the first try without Clear or hints | Incremental | Revealed | 100 | skill.png | Publisher ID pending |
| `dailyDiscovery` | Daily Discovery | Solve your first Daily Challenge | Standard | Revealed | — | daily.png | Publisher ID pending |
| `dailyRoutine` | Daily Routine | Solve 7 Daily Challenges that count toward achievements | Incremental | Revealed | 7 | daily.png | Publisher ID pending |
| `dailyDevotion` | Daily Devotion | Solve 30 Daily Challenges that count toward achievements | Incremental | Revealed | 30 | daily.png | Publisher ID pending |
| `dailyVeteran` | Daily Veteran | Solve 100 Daily Challenges that count toward achievements | Incremental | Revealed | 100 | daily.png | Publisher ID pending |
| `dailyLegend` | Daily Legend | Solve 365 Daily Challenges that count toward achievements | Incremental | Hidden | 365 | daily.png | Publisher ID pending |
| `againstTheClock` | Against the Clock | Finish a Time Attack session with at least one solve | Standard | Revealed | — | attack.png | Publisher ID pending |
| `quickDraw` | Quick Draw | Score 300 points in one Time Attack session | Standard | Revealed | — | attack.png | Publisher ID pending |
| `speedSolver` | Speed Solver | Score 600 points in one Time Attack session | Standard | Revealed | — | attack.png | Publisher ID pending |
| `timeLord` | Time Lord | Score 1,000 points in one Time Attack session | Standard | Hidden | — | attack.png | Publisher ID pending |
| `firstInvestment` | First Investment | Purchase your first Research rank | Standard | Revealed | — | research.png | Publisher ID pending |
| `researcher` | Researcher | Purchase 25 Research ranks | Incremental | Revealed | 25 | research.png | Publisher ID pending |
| `masterResearcher` | Master Researcher | Purchase 100 Research ranks | Incremental | Revealed | 100 | research.png | Publisher ID pending |
| `themeCollector` | Theme Collector | Unlock 5 themes individually | Incremental | Revealed | 5 | themes.png | Publisher ID pending |
| `styleMaster` | Style Master | Unlock 15 themes individually | Incremental | Revealed | 15 | themes.png | Publisher ID pending |
| `luckyFind` | Lucky Find | Collect a Legendary supply crate | Standard | Hidden | — | crates.png | Publisher ID pending |
| `solvesMilestone25000` | Wayfinder | Solve 25,000 campaign or Daily puzzles | Standard | Revealed | — | progression.png | Publisher ID pending |
| `solvesMilestone50000` | Pathfinder | Solve 50,000 campaign or Daily puzzles | Standard | Revealed | — | progression.png | Publisher ID pending |
| `solvesMilestone100000` | Trail Legend | Solve 100,000 campaign or Daily puzzles | Standard | Revealed | — | progression.png | Publisher ID pending |
| `solvesMilestone250000` | Endless Explorer | Solve 250,000 campaign or Daily puzzles | Standard | Revealed | — | progression.png | Publisher ID pending |
| `solvesMilestone500000` | Trailblazing Legend | Solve 500,000 campaign or Daily puzzles | Standard | Revealed | — | progression.png | Publisher ID pending |
| `solvesMilestone1000000` | Million Paths | Solve 1,000,000 campaign or Daily puzzles | Standard | Revealed | — | progression.png | Publisher ID pending |
| `threeStarMilestone1000` | Star Navigator | Earn three stars on 1,000 campaign levels | Incremental | Revealed | 1000 | progression.png | Publisher ID pending |
| `threeStarMilestone5000` | Star Voyager | Earn three stars on 5,000 campaign levels | Incremental | Revealed | 5000 | progression.png | Publisher ID pending |
| `threeStarMilestone10000` | Star Legend | Earn three stars on 10,000 campaign levels | Incremental | Revealed | 10000 | progression.png | Publisher ID pending |
| `threeStarMilestone25000` | Star Trailblazer | Earn three stars on 25,000 campaign levels | Standard | Revealed | — | progression.png | Publisher ID pending |
| `threeStarMilestone50000` | Star Champion | Earn three stars on 50,000 campaign levels | Standard | Revealed | — | progression.png | Publisher ID pending |
| `threeStarMilestone100000` | Star Luminary | Earn three stars on 100,000 campaign levels | Standard | Revealed | — | progression.png | Publisher ID pending |
| `threeStarMilestone250000` | Star Constellation | Earn three stars on 250,000 campaign levels | Standard | Revealed | — | progression.png | Publisher ID pending |
| `threeStarMilestone500000` | Star Galaxy | Earn three stars on 500,000 campaign levels | Standard | Revealed | — | progression.png | Publisher ID pending |
| `threeStarMilestone1000000` | Star Universe | Earn three stars on 1,000,000 campaign levels | Standard | Revealed | — | progression.png | Publisher ID pending |
| `hintFreeMilestone1000` | Clear Thinking | Solve 1,000 campaign or Daily puzzles without hints | Incremental | Revealed | 1000 | skill.png | Publisher ID pending |
| `hintFreeMilestone5000` | Logic Explorer | Solve 5,000 campaign or Daily puzzles without hints | Incremental | Revealed | 5000 | skill.png | Publisher ID pending |
| `hintFreeMilestone10000` | Logic Legend | Solve 10,000 campaign or Daily puzzles without hints | Incremental | Revealed | 10000 | skill.png | Publisher ID pending |
| `hintFreeMilestone25000` | Logic Pathfinder | Solve 25,000 campaign or Daily puzzles without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `hintFreeMilestone50000` | Logic Champion | Solve 50,000 campaign or Daily puzzles without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `hintFreeMilestone100000` | Logic Luminary | Solve 100,000 campaign or Daily puzzles without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `hintFreeMilestone250000` | Logic Voyager | Solve 250,000 campaign or Daily puzzles without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `hintFreeMilestone500000` | Logic Trailblazer | Solve 500,000 campaign or Daily puzzles without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `hintFreeMilestone1000000` | Logic Immortal | Solve 1,000,000 campaign or Daily puzzles without hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precisionMilestone500` | Careful Explorer | Solve 500 campaign or Daily puzzles on the first try without Clear or hints | Incremental | Revealed | 500 | skill.png | Publisher ID pending |
| `precisionMilestone1000` | Steady Hand | Solve 1,000 campaign or Daily puzzles on the first try without Clear or hints | Incremental | Revealed | 1000 | skill.png | Publisher ID pending |
| `precisionMilestone5000` | Precision Pathfinder | Solve 5,000 campaign or Daily puzzles on the first try without Clear or hints | Incremental | Revealed | 5000 | skill.png | Publisher ID pending |
| `precisionMilestone10000` | Precision Legend | Solve 10,000 campaign or Daily puzzles on the first try without Clear or hints | Incremental | Revealed | 10000 | skill.png | Publisher ID pending |
| `precisionMilestone25000` | Precision Champion | Solve 25,000 campaign or Daily puzzles on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precisionMilestone50000` | Precision Luminary | Solve 50,000 campaign or Daily puzzles on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precisionMilestone100000` | Precision Voyager | Solve 100,000 campaign or Daily puzzles on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precisionMilestone250000` | Precision Trailblazer | Solve 250,000 campaign or Daily puzzles on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precisionMilestone500000` | Precision Immortal | Solve 500,000 campaign or Daily puzzles on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `precisionMilestone1000000` | Perfect Million | Solve 1,000,000 campaign or Daily puzzles on the first try without Clear or hints | Standard | Revealed | — | skill.png | Publisher ID pending |
| `dailyMilestone730` | Daily Explorer | Solve 730 Daily Challenges that count toward achievements | Incremental | Revealed | 730 | daily.png | Publisher ID pending |
| `dailyMilestone1825` | Daily Champion | Solve 1,825 Daily Challenges that count toward achievements | Incremental | Revealed | 1825 | daily.png | Publisher ID pending |
| `dailyMilestone3650` | Daily Luminary | Solve 3,650 Daily Challenges that count toward achievements | Incremental | Revealed | 3650 | daily.png | Publisher ID pending |
| `tipsMilestone1` | First Companion | Collect a path tip other than the starter tip | Standard | Revealed | — | progression.png | Publisher ID pending |
| `tipsMilestone3` | Companion Collector | Collect 3 path tips other than the starter tip | Incremental | Revealed | 3 | progression.png | Publisher ID pending |
| `tipsMilestone5` | Companion Explorer | Collect 5 path tips other than the starter tip | Incremental | Revealed | 5 | progression.png | Publisher ID pending |
| `tipsMilestone10` | Companion Keeper | Collect 10 path tips other than the starter tip | Incremental | Revealed | 10 | progression.png | Publisher ID pending |
| `tipsMilestone18` | Companion Curator | Collect 18 path tips other than the starter tip | Incremental | Revealed | 18 | progression.png | Publisher ID pending |
| `cratesMilestone5` | Legendary Collector | Collect 5 Legendary supply crates | Incremental | Revealed | 5 | crates.png | Publisher ID pending |
| `cratesMilestone10` | Legendary Explorer | Collect 10 Legendary supply crates | Incremental | Revealed | 10 | crates.png | Publisher ID pending |
| `cratesMilestone25` | Legendary Keeper | Collect 25 Legendary supply crates | Incremental | Revealed | 25 | crates.png | Publisher ID pending |
