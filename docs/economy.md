# Economy

The authoritative values are in `lib/model/economy.dart` (`EconomyRules`, tips, themes, achievements, mystery weights) and `lib/model/progression.dart` (Research, Boosts, crates). This file explains how they fit together. When you change a value, change the code, this file and the affected tests together. Do not rebalance as a side effect of other work.

All coins live in one local ledger (`Wallet`). Every credit and debit has a stable ID, so a reward or purchase applies once. See [cloud-saves.md](cloud-saves.md) for how the economy syncs.

## Direct hint purchases

The [Play catalogue](billing-product-handoff.md) offers 12, 32 and 80 hints alongside coin packs worth 10, 25 and 60 hints at 50 coins each. These grant hints directly without crediting coins or counting toward coin earnings. Each verified receipt is recorded once in hintEvents.

## Earning

Chapter numbers in the UI start at 1. Let C be the displayed chapter minus one and J be the integer part of the square root of (C / 9). Campaign clears and treasure use the chapter played. Daily and Time Attack use the highest unlocked campaign chapter. The curve continues across every 10,000-level pack. No purchase or research rank is required to progress.

| Chapter | First level | Chest coins | Base per campaign clear | Daily addition | Coins per eligible Attack solve |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1 | 25 | 5 | 0 | 3 |
| 10 | 226 | 50 | 6 | 5 | 4 |
| 100 | 2,476 | 110 | 8 | 15 | 6 |
| 1,000 | 24,976 | 295 | 15 | 50 | 13 |
| 4,000 | 99,976 | 570 | 26 | 105 | 24 |


| Source | Amount |
| --- | --- |
| New profile | 50 coins and 3 hints |
| First campaign clear | `(5 + J + stars) × boost multiplier`, plus Research bonuses |
| First Daily Challenge clear | 10 × boost, plus 5 × J, streak, Daily experience and Research |
| Time Attack | Fewer than two solves pay zero. Otherwise the first eight solves each pay 3 + J coins |
| Coin video | 25 coins each, up to 150 per local day |
| Completion video (campaign) | The difference up to the chosen 2×/3×/4× on the clear's earned coins, once per level |
| Chapter treasure | 25 + 5 × floor(sqrt(3 × C)) coins and 1 hint, free |
| Mystery reward | Every 10th first campaign clear: coins (35–150), a boost, a tip or a theme; claimed with a video |
| Supply crate | 30, 45, 65, 90 or 125 coins (35/30/20/10/5 %); see below |
| Fortune Wheel | 10, 15, 25, 40, 60 or 125 coins (30/25/20/15/8/2 %); one free spin per 24 h, plus video spins |
| Daily streak | Each five completed days through day 30 raises the next reward by 5 coins. After that, every 30 completed days adds 5. Freeze days do not increase the count. Missed challenges completed during recovery pay no coins; only today’s challenge pays its reward once the streak is restored |
| Daily experience | Add 5 × floor(sqrt(prior qualifying Dailies / 10)) coins. Increases land at 10, 40, 90, 160 and subsequent square milestones. Uses the Daily achievement counter, including its date and 20-hour elapsed-time protections. A streak break leaves this bonus intact. |
| Achievements | 14 automatic achievements pay 20–750 coins each. Each local achievement offers a separate one-time claim. Rewards start at 10 coins per achievement type and rise by 20, then 30, then 40 and so on for later milestones in the same family. Tip collection counts owned tips other than the starter tip, including discoveries and purchases. |
| Coin and hint packs | Real-money purchases through Google Play ([monetization.md](monetization.md)) |

The boost multiplier applies to the 10-coin Daily base and the base and star part of a campaign clear. Streak tier coins are added separately. Research bonuses are added after and are not multiplied. Campaign replays pay only for newly improved stars, one coin per additional star times the active boost.

Rewarded video limits are intentionally few. The only per-day cap is 6 coin videos. Hint videos, boost videos and wheel video spins have no local daily cap, so Google's own ad availability and the reward-day anti-rollback check limit them. The 3× Power Surge boost video unlocks once per day after the fourth coin video. Every rewarded payout requires the SDK's earned callback, applies once per reward instance, and is persisted before the player sees it.

## Spending

| Item | Price |
| --- | --- |
| Hint | 50 coins, or one rewarded video |
| Streak Freeze | 150 coins, inventory limit 2 |
| Themes | Free: Field, Blackwater, Terracotta, High Contrast. Others 125–16,000 coins by tier (see `EconomyRules.themePrice`). "Themes Forever" unlocks all. |
| Tips | Classic is free. Common 125–450, Uncommon 600–1,500, Rare 1,800–4,000, Epic 6,500–8,000 coins (see the `PathTip` enum). |
| Research | `base × (rank + 2) × (rank + 3) ÷ 6` per standard core rank outside the four recurring branches. Advanced specialties use a fixed multiplier table. Mastery prices follow the formulas below. |
| Boosts | 25–65 coins before Research discounts. |

Previewing never purchases or equips. Buying a theme or tip writes the debit, ownership and equipped choice in one save. Owned cosmetics can be applied separately.

## Research

Ranks are permanent and bought with coins. Research purchases, boost purchases and boost activation are saved as one change and rolled back if the write fails. Prices follow the curve above with each family's `base`; the three specialties require rank 3 of a prerequisite.

| Research | Effect per core rank | Core ranks |
| --- | --- | ---: |
| Coin Magnet | +1 coin on a first level clear | 10 |
| Golden Route | +1 coin on a hint-free first clear | 8 |
| Daily Fortune | +2 coins on a first daily clear | 8 |
| Milestone Mastery | +3 coins on new automatic achievements | 6 |
| Treasure Hunter | −3 s between crate offers | 8 |
| Crate Collector | +1 s crate flight time | 9 |
| Boost Efficiency | +2 % boost duration | 8 |
| Smart Savings | +1 % boost price discount | 6 |
| Momentum | +2 coins at every fifth first clear | 8 |
| Daily Specialist | +5 coins on every seventh completed streak day | 6 |
| Boost Tuning (needs Boost Efficiency) | +1 % duration | 8 |
| Contract Supply (needs Smart Savings) | +1 % discount | 8 |
| Supply Routes (needs Treasure Hunter) | −2 s between crate offers | 8 |

### Optional mastery

Core research costs 65,376 coins across 101 ranks. Each branch can enter mastery immediately after its own core ranks. The header tracks the core first. Each mastery row tracks a set of ten ranks. Every tenth mastery purchase doubles that rank’s normal increase. This improves the recurring payout permanently without changing the active boost multiplier. For n mastery ranks already purchased in that branch, the next rank costs the following amount.

| Branch | Extra ranks | Next price |
| --- | ---: | --- |
| Coin Magnet and Momentum | 50 each | 150 + 3n |
| Golden Route | 50 | 125 + 3n |
| Daily Fortune | 20 | 150 + 6n |

Coin Magnet and Golden Route core costs start at 40 and 45 and rise by 10 per rank. Momentum and Daily Fortune start at 55 and 60 and rise by 12. Their mastery increases are 1, 1, 5 and 10 coins respectively. The first mastery rank follows the core. After n mastery ranks, the next needs 50n(n + 1) total campaign clears or, for Daily Fortune, 5n(n + 5) qualifying Dailies. Past progress counts. No rank blocks play. All 271 ranks cost 101,791 coins. The maximum payback is 294 first clears for Magnet, 269 hint-free clears for Golden Route, 59 fifth-clear payments for Momentum and 26 Daily rewards for Fortune.

Monthly release planning uses one theme at 3,600 and two tips at 450 and 1,500. The simulator records month-end balances after reserving two hints and a freeze in monthly.csv. Future drops are a budget scenario only. Long-term players can earn far more than the shop costs.

## Boosts

One coin multiplier can be active at a time. Durations are extended by Research. Boosts are bought with coins or earned, enter the inventory, and are activated from the Boosts screen. Only puzzle-clear earnings are multiplied.

| Boost | Effect | Minutes | Coins | Video |
| --- | --- | ---: | ---: | --- |
| Quick Charge | 2× | 5 | 25 | Yes |
| Endurance | 2× | 15 | 65 | — |
| Power Surge | 3× | 5 | 50 | Once per day after four coin videos |
| Royal Rush | 4× | 3 | 45 | — |

Mystery rewards can also grant Quick Charge, Endurance, Power Surge or Royal Rush.

## Supply crates

Campaign and Daily play offer a falling crate after 45 s of foreground play and then roughly every 150 s (reduced by Research), with at most 8 offers per rolling 24 hours. The prize is fixed when the crate spawns and the crate disappears if missed. Tapping opens a reward dialog; claiming needs one rewarded video, and dismissing forfeits the crate.

## Fortune Wheel

Six equal wedges. The weighted prize is chosen locally with secure randomness, the cooldown and prize are persisted before the animation starts, and the wallet is credited when the wheel stops. Reopening resumes an interrupted spin with the same prize. The free spin refreshes every 24 hours on the elapsed-time clock.

## Ads

| Format | Rule |
| --- | --- |
| Banner | Standard puzzle only, adaptive, hidden when Remove Ads or Premium is owned |
| Interstitial | After 5 completed exits from a campaign or Daily puzzle, at least 3 minutes apart and 1 minute after a rewarded ad, never during play |
| Rewarded | Hint, coins, boost, crate, wheel, completion multiplier, mystery reward |

Optional rewarded videos remain available to ad-free players.

## Simulation

Run `dart run tool/economy_simulation.dart` for 24 seeds per profile over 7,300 days. The default assumes more packs arrive before the player runs out. Offline play stops at the bundled levels. Add `--live` for a stress test capped at the manifest total or `--quick` for three seeds. Reports go to build/economy_reports or build/economy_live. In careers.csv a zero event day means it did not occur. The two preloaded stress profiles already own their specified inventory on entry.

Session budgets reserve 30 seconds per planned video and four seconds between boards. Three boards make one Daily. Players claim eligible achievements, spin once per attended day and prefer inexpensive upgrades and cosmetics. Strategic players also buy freezes and use boosts. A missed hint purchase assumes the player solves unaided. The model approximates difficulty, precision, replay improvements, ad availability and daily qualification. It does not predict churn or guarantee that a player stays for twenty years. Track actual clear pace, hint shortages, time between upgrades and pack exhaustion before adjusting prices. The journey_economy.dart tool isolates first-chapter examples.

### Theme mastery

Each theme includes its own landscape. The four visual stages in lib/model/theme_mastery.dart are optional permanent coin purchases on owned themes. They never affect play, earnings, or access to puzzles. Each stage requires the previous stage on that theme. The first purchase of each stage anywhere costs one tenth of the standard price. There is no expiry. The first four purchases on a single favourite total 2,350 coins. Each additional fully upgraded theme costs 23,500. All 27 cost 613,350 together.

| Visual stage | First unlock | Later themes |
| --- | ---: | ---: |
| Living scenery | 50 | 500 |
| Inlaid tiles | 200 | 2,000 |
| Weather | 600 | 6,000 |
| Day and night | 1,500 | 15,000 |

Passes grant base theme access. A lapse in access suspends the look without erasing coin upgrades. Selection and purchases are persisted per theme. Returning to a lower stage is free.

The simulation defaults to collectors, with --favorite for one theme and --skip-themes for no purchases. The first stage gets priority once the wallet covers two additional hints. Later stages use funds after shopping while reserving two hints and a freeze. The all_purchases_day column tracks the base shop independently of theme_end. Compare both for completion. The 27-theme model excludes future releases.
