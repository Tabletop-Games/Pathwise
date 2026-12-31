import 'dart:math';

import '../persistence/theme_mastery_save.dart';
import 'economy.dart';
import 'time_attack.dart';

enum Research {
  magnet('Coin Magnet', 'Level coins', 40, 10, 1),
  golden('Golden Route', 'Hint-free clear coins', 45, 8, 1),
  fortune('Daily Fortune', 'Daily clear coins', 60, 8, 2),
  mastery('Milestone Mastery', 'Achievement coins', 140, 6, 3),
  hunter('Treasure Hunter', 'Crate interval reduction', 100, 8, 3),
  collector(
    'Crate Collector',
    'Extra seconds to catch flying crates',
    80,
    9,
    1,
  ),
  efficiency('Boost Efficiency', 'Boost duration percent', 140, 8, 2),
  savings('Smart Savings', 'Consumable discount percent', 120, 6, 1),
  momentum('Momentum', 'Coins every fifth first clear', 55, 8, 2),
  specialist('Daily Specialist', 'Seven-day streak coins', 160, 6, 5),
  tuning('Boost Tuning', 'Boost duration percentage points', 180, 8, 1, true),
  procurement(
    'Contract Supply',
    'Boost price discount percentage points',
    160,
    8,
    1,
    true,
  ),
  scout(
    'Supply Routes',
    'Seconds removed from crate cooldowns',
    180,
    8,
    2,
    true,
  );

  const Research(
    this.title,
    this.benefit,
    this.base,
    this.coreLimit,
    this.increment, [
    this.advanced = false,
  ]);
  final String title, benefit;
  final int base, coreLimit, increment;

  // Extra ranks only for recurring income. Discounts, timers and one-time
  // payouts retain their original ceilings.
  int get limit =>
      coreLimit +
      switch (this) {
        magnet || golden || momentum => 50,
        fortune => 20,
        _ => 0,
      };
  static const masterySet = 10;
  final bool advanced;
  int get masteryIncrement => switch (this) {
    magnet => 1,
    golden => 1,
    momentum => 5,
    fortune => 10,
    _ => 0,
  };

  // Only purchases are gated. Existing ranks always keep their benefits.
  int requiredClears(int rank) {
    final n = max(0, rank - coreLimit);
    return this == fortune
        ? 30 * n + 5 * n * (n - 1)
        : 100 * n + 50 * n * (n - 1);
  }

  int remainingClears(int rank, int campaign, int daily) =>
      max(0, requiredClears(rank) - (this == fortune ? daily : campaign));

  int effectAt(int rank) {
    final owned = rank < 0
        ? 0
        : rank > limit
        ? limit
        : rank;
    // The last rank in each mastery set pays twice the normal increase.
    final sets = max(0, owned - coreLimit) ~/ masterySet;
    return min(owned, coreLimit) * increment +
        (max(0, owned - coreLimit) + sets) * masteryIncrement;
  }

  Research? get prerequisite => switch (this) {
    tuning => efficiency,
    procurement => savings,
    scout => hunter,
    _ => null,
  };
  int price(int rank) {
    RangeError.checkValueInInterval(rank, 0, limit - 1);
    if (rank >= coreLimit) {
      final n = rank - coreLimit;
      return switch (this) {
        magnet => 150 + 3 * n,
        golden => 125 + 3 * n,
        momentum => 150 + 3 * n,
        fortune => 150 + 6 * n,
        _ => throw StateError('No mastery for $name'),
      };
    }
    // Recurring branches lead into short-payback mastery.
    if (masteryIncrement > 0) {
      return switch (this) {
        magnet || golden => base + 10 * rank,
        momentum || fortune => base + 12 * rank,
        _ => throw StateError('No mastery for $name'),
      };
    }
    return advanced
        ? base * [1, 2, 3, 5, 7, 10, 14, 19][rank]
        : base * (rank + 2) * (rank + 3) ~/ 6;
  }
}

enum Boost {
  doubleTen('Quick Charge', 5, 25, 2),
  doubleSixty('Endurance', 15, 65, 2),
  tripleFifteen('Power Surge', 5, 50, 3),
  quadrupleTen('Royal Rush', 3, 45, 4);

  const Boost(this.title, this.minutes, this.price, this.multiplier);
  final String title;
  final int minutes, price, multiplier;
}

typedef Crate = ({String id, RewardChoice reward});

const crateTopPrize = 125;

RewardChoice crateReward(int roll) =>
    switch (RangeError.checkValueInInterval(roll, 0, 99)) {
      < 35 => coinChoice(30),
      < 60 => coinChoice(45),
      < 65 => hintChoice,
      < 85 => coinChoice(65),
      < 95 => coinChoice(90),
      _ => coinChoice(crateTopPrize),
    };

final class Progression {
  Progression(Map<String, dynamic> data)
    : themeRanks = readMastery(data, 'themeRanks'),
      themeStyles = readMastery(data, 'themeStyles'),
      ranks = Map<String, int>.from(data['ranks'] as Map? ?? {}),
      inventory = Map<String, int>.from(data['inventory'] as Map? ?? {}),
      active = Map<String, int>.from(data['active'] as Map? ?? {}),
      serial = data['serial'] as int? ?? 0,
      crateWait = (data['crateWait'] as int? ?? 45000).clamp(0, 150000),
      legendary = data['legendary'] as int? ?? 0 {
    for (final stamp in (data['crateDrops'] as List? ?? []).whereType<List>()) {
      if (stamp.length == 2 && stamp[0] is int && stamp[1] is int) {
        crateDrops.add((boot: stamp[0] as int, milliseconds: stamp[1] as int));
      }
    }
  }

  final Map<String, int> themeRanks, themeStyles;
  final Map<String, int> ranks, inventory, active;
  final crateDrops = <BootTime>[];
  int serial, crateWait, legendary;

  Duration get crateFlightTime =>
      Duration(seconds: 8 + effect(Research.collector));
  void accrueCrateTime(int elapsed) {
    crateWait = max(0, crateWait - max(0, elapsed));
  }

  int rank(Research item) => (ranks[item.name] ?? 0).clamp(0, item.limit);
  int effect(Research item) => item.effectAt(rank(item));
  int discount(int price) =>
      (price * (100 - effect(Research.savings) - effect(Research.procurement)) +
          99) ~/
      100;
  bool unlocked(Research item) =>
      item.prerequisite == null || rank(item.prerequisite!) >= 3;
  int get durationBonus =>
      effect(Research.efficiency) + effect(Research.tuning);
  int remaining(Boost boost, int now) {
    final left = (active[boost.name] ?? 0) - now;
    return left > 0 && left <= boostDurationMs(boost) ? left : 0;
  }

  /// Drops timestamps that cannot represent a currently running boost.
  bool sanitizeActive(int now) {
    var changed = false;
    for (final boost in Boost.values) {
      final end = active[boost.name];
      if (end == null) continue;
      final maxEnd = now + boostDurationMs(boost);
      if (end <= now || end > maxEnd) {
        active.remove(boost.name);
        changed = true;
      }
    }
    return changed;
  }

  bool canActivate(Boost boost, int now) =>
      (inventory[boost.name] ?? 0) > 0 &&
      !Boost.values.any((other) => remaining(other, now) > 0);
  int multiplier(int now) => Boost.values.fold(
    1,
    (value, boost) =>
        remaining(boost, now) > 0 ? max(value, boost.multiplier) : value,
  );

  int boostDurationMs(Boost boost) =>
      boost.minutes * 600 * (100 + durationBonus);

  void activate(Boost boost, int now) {
    inventory[boost.name] = inventory[boost.name]! - 1;
    active[boost.name] = now + boostDurationMs(boost);
  }

  void resetCrateWait() {
    crateWait = (150 - effect(Research.hunter) - effect(Research.scout)) * 1000;
  }

  Crate? considerCrate(BootTime now, int Function() roll) {
    if (crateWait > 0) return null;
    crateDrops.removeWhere((stamp) {
      if (now.boot < stamp.boot) return false;
      final elapsed = now.boot == stamp.boot
          ? now.milliseconds - stamp.milliseconds
          : now.milliseconds;
      return elapsed >= const Duration(hours: 24).inMilliseconds;
    });
    if (crateDrops.length >= economy.cratesPerWindow) return null;
    final crate = (id: 'crate/${serial++}', reward: crateReward(roll()));
    resetCrateWait();
    crateDrops.add(now);
    return crate;
  }

  Map<String, Object?> toJson() => {
    if (themeRanks.isNotEmpty || themeStyles.isNotEmpty)
      'themeMasteryVersion': masteryVersion,
    if (themeRanks.isNotEmpty) 'themeRanks': themeRanks,
    if (themeStyles.isNotEmpty) 'themeStyles': themeStyles,
    'ranks': ranks,
    'inventory': inventory,
    'active': active,
    'serial': serial,
    'crateWait': crateWait,
    'crateDrops': [
      for (final drop in crateDrops) [drop.boot, drop.milliseconds],
    ],
    'legendary': legendary,
  };
}
