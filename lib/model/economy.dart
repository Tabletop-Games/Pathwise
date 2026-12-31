import 'dart:math' as math;

import '../persistence/save_pages.dart';
import 'game_state.dart';
import 'native_achievements.dart';
import 'user_preferences.dart';

/// Stable cosmetic identifiers with rarity-tiered Economy 2.0 pricing.
enum PathTip {
  classic('Classic', 0),
  crystal('Crystal', 200),
  star('Star', 125),
  cat('Cat', 600),
  dog('Dog', 750),
  rabbit('Rabbit', 900),
  fox('Fox', 450),
  panda('Panda', 1100),
  frog('Frog', 350),
  penguin('Penguin', 1800),
  turtle('Turtle', 2400),
  bee('Bee', 1500),
  ghost('Ghost', 300),
  robot('Robot', 3200),
  ufo('UFO', 4000),
  flame('Flame', 1250),
  rocket('Rocket', 2700),
  dragon('Dragon', 6500),
  phoenix('Phoenix', 8000);

  const PathTip(this.label, this.price);
  final String label;
  final int price;

  static final byPrice = List<PathTip>.unmodifiable(
    values.toList()..sort((a, b) => a.price.compareTo(b.price)),
  );

  static PathTip? fromId(Object? id) {
    for (final tip in values) {
      if (tip.name == id) return tip;
    }
    return null;
  }
}

/// Both amounts are fixed before showing a consumable offer.
typedef RewardChoice = ({bool hints, int free, int enhanced});

const hintChoice = (hints: true, free: 1, enhanced: 3);
RewardChoice coinChoice(int coins) => (hints: false, free: 10, enhanced: coins);

const economy = EconomyRules();

class EconomyRules {
  const EconomyRules();

  int get starterCoins => 50;
  // Early five-day rewards, then a gentler monthly increase.
  int streakInterval(int completed) => completed < 30 ? 5 : 30;
  int dailyStreakReward(int day) {
    final completed = day < 1 ? 0 : day - 1;
    return clearReward(PlayMode.daily) +
        (completed < 30
            ? 5 * (completed ~/ 5)
            : 30 + 5 * ((completed - 30) ~/ 30));
  }

  /// Chapter 1 starts at five. The first increase lands at chapter 10.
  int journeyBonus(int chapter) => math.sqrt(chapter ~/ 9).floor();
  int campaignBase(int chapter) =>
      clearReward(PlayMode.levels) + journeyBonus(chapter);
  int dailyJourneyBonus(int chapter) => 5 * journeyBonus(chapter);
  int dailyExperience(int priorEligibleDays) =>
      5 * math.sqrt(math.max(0, priorEligibleDays ~/ 10)).floor();

  static const automaticAdGap = Duration(minutes: 3);
  Duration get afterRewardedGap => const Duration(minutes: 1);
  int get exitsPerInterstitial => 5;
  int get rewardedAdCoins => 25;
  int nativeAchievementCoins(NativeAchievement item) {
    final family = nativeAchievements
        .where((other) => other.metric == item.metric)
        .toList();
    final position = family.indexOf(item);
    if (position < 0) return 10;
    return 10 + 5 * position * (position + 3);
  }

  int playGamesAchievementXp(NativeAchievement item) {
    final totalXp = nativeAchievements.fold<int>(
      0,
      (total, achievement) => total + _baseAchievementXp(achievement),
    );
    final scale = 1950 / totalXp;
    return (_baseAchievementXp(item) * scale / 5).round().clamp(1, 40) * 5;
  }

  int _baseAchievementXp(NativeAchievement item) {
    final family = nativeAchievements
        .where((other) => other.metric == item.metric)
        .toList();
    final position = family.indexOf(item);
    return position < 0 ? 5 : 5 + position * 5;
  }

  int get rewardedAdsPerDay => 6;
  int get starterHints => 3;
  int get hintPrice => 50;
  int get coinAdMilestone => 4;
  int get cratesPerWindow => 8;
  int attackReward(int solves, {int chapter = 0}) =>
      solves < 2 ? 0 : (solves < 8 ? solves : 8) * (3 + journeyBonus(chapter));
  int get freezePrice => 150;
  int get maxFreezes => 2;
  int clearReward(PlayMode mode) => switch (mode) {
    PlayMode.levels => 5,
    PlayMode.daily => 7,
    PlayMode.attack => 0,
  };

  /// Centralized Economy 2.0 campaign first-clear payout:
  /// timed boosts multiply `(baseReward + stars)`; research bonuses are additive.
  int campaignClearCoins({
    required int multiplier,
    required int magnetBonus,
    required int goldenBonus,
    required int momentumBonus,
    int stars = 0,
    int chapter = 0,
  }) =>
      (campaignBase(chapter) + stars) * multiplier +
      magnetBonus +
      goldenBonus +
      momentumBonus;

  /// Centralized Economy 2.0 daily challenge first-clear payout:
  /// timed boosts multiply only the base reward; research bonuses are additive.
  int dailyClearCoins({
    required int multiplier,
    int chapter = 0,
    int priorEligibleDays = 0,
    required int fortuneBonus,
    required int goldenBonus,
  }) =>
      clearReward(PlayMode.daily) * multiplier +
      dailyJourneyBonus(chapter) +
      dailyExperience(priorEligibleDays) +
      fortuneBonus +
      goldenBonus;

  /// Post-completion rewarded video bonus on campaign first clears.
  /// Multiplies the full earned completion reward (`coins * (multiplier - 1)`).
  int completionBonusCoins(int multiplier, {int coins = 0}) =>
      coins * (multiplier - 1);

  String tipRarity(PathTip tip) => switch (tip.price) {
    <= 0 => 'Starter',
    <= 450 => 'Common',
    <= 1500 => 'Uncommon',
    <= 4000 => 'Rare',
    _ => 'Epic',
  };

  int themePrice(PathwiseTheme theme) => switch (theme) {
    PathwiseTheme.field ||
    PathwiseTheme.blackwater ||
    PathwiseTheme.terracotta ||
    PathwiseTheme.signal => 0,
    PathwiseTheme.chalk => 125,
    PathwiseTheme.forestMint => 150,
    PathwiseTheme.amoledCarbon => 300,
    PathwiseTheme.canyon => 500,
    PathwiseTheme.highPass => 750,
    PathwiseTheme.oceanicBreeze => 900,
    PathwiseTheme.glacier => 1200,
    PathwiseTheme.midnightSlate => 1500,
    PathwiseTheme.citrusGrove => 1800,
    PathwiseTheme.basinGold => 2200,
    PathwiseTheme.violet => 2500,
    PathwiseTheme.koi => 3000,
    PathwiseTheme.parchment => 3600,
    PathwiseTheme.emberGlow => 4200,
    PathwiseTheme.sakura => 4800,
    PathwiseTheme.warmWalnut => 5500,
    PathwiseTheme.tidal => 6500,
    PathwiseTheme.crt => 7500,
    PathwiseTheme.orchidNight => 8500,
    PathwiseTheme.royalVelvet => 10000,
    PathwiseTheme.copperSky => 12000,
    PathwiseTheme.neon => 14000,
    PathwiseTheme.gilded => 16000,
  };
}

enum Achievement {
  trailhead('Trailhead', 'Complete a level', 20),
  trailblazer('Trailblazer', 'Complete 12 levels', 40),
  pathfinder('Pathfinder', 'Complete 50 levels', 80),
  dailyHabit('Daily habit', 'Reach a 3-day streak', 25),
  weeklyRitual('Weekly ritual', 'Reach a 7-day streak', 45),
  unaided('Unaided', 'Solve 10 puzzles without hints', 35),
  collector('Collector', 'Own 6 themes', 30),
  timeTrial('Time trial', 'Solve 3 puzzles in one Time Attack', 25),
  twentyFive('Surveyor', 'Clear 25 levels', 50),
  hundred('Cartographer', 'Clear 100 levels', 100),
  fiveHundred('Navigator', 'Clear 500 levels', 350),
  thousand('Trail legend', 'Clear 1,000 levels', 750),
  researcher('Applied research', 'Buy 10 research ranks', 50),
  legendaryCrate('Legendary supply', 'Collect a legendary crate', 60);

  const Achievement(this.title, this.description, this.coins);
  final String title;
  final String description;
  final int coins;
}

final class CoinTransaction {
  const CoinTransaction(this.id, this.label, this.amount, this.date);

  final String id;
  final String label;
  final int amount;
  final DateTime date;

  Map<String, Object> toJson() => {
    'id': id,
    'label': label,
    'amount': amount,
    'at': date.toUtc().toIso8601String(),
  };
}

typedef WalletSnapshot = ({
  Map<String, CoinTransaction> history,
  int earned,
  int spent,
  int archivedCoins,
  List<String> recentRewardIds,
  PageTable archive,
  List<String> campaignIds,
});

/// Stable event IDs make retries idempotent. Archived credits remain part of the balance.
final class Wallet {
  Wallet(Object? saved, DateTime now, {int archivedCoins = 0})
    : _earned = archivedCoins,
      _archivedCoins = archivedCoins {
    if (saved is List) {
      for (final row in saved) {
        if (row is! Map)
          throw const FormatException('Invalid coin transaction');
        final id = row['id'];
        final label = row['label'];
        final amount = row['amount'];
        final at = row['at'];
        if (id is! String ||
            label is! String ||
            amount is! int ||
            at is! String) {
          throw const FormatException('Invalid coin transaction');
        }
        final date = DateTime.tryParse(at);
        if (date == null || !add(id, label, amount, date)) {
          throw const FormatException('Invalid coin ledger');
        }
      }
    } else if (saved == null) {
      add('starter', 'Welcome coins', economy.starterCoins, now);
    } else {
      throw const FormatException('Invalid coin ledger');
    }
  }

  // Stable campaign reward IDs occupy distinct bits, even after their
  // transaction rows leave the recent activity list.
  PageTable archive = PageTable('credits', 32768);
  final _campaignIds = <String>[];
  static (int, int)? _position(String id) {
    final fields = id.split('/');
    final n = fields.length >= 3 ? int.tryParse(fields[2]) : null;
    if (n == null || n < 0 || n > 100000000 || fields[2] != n.toString())
      return null;
    return switch (fields) {
      ['clear', 'levels', _] => (n, 1),
      ['star', 'levels', _, '1'] => (n, 2),
      ['star', 'levels', _, '2'] => (n, 4),
      ['star', 'levels', _, '3'] => (n, 8),
      ['journey', 'multiplier', _] => (n, 16),
      ['journey', 'chapter', _] => (n * 25, 32),
      ['journey', 'mystery', _] => (n * 10, 64),
      _ => null,
    };
  }

  bool _archived(String id) {
    final pos = _position(id);
    if (pos == null) return false;
    final (n, bit) = pos;
    return (archive.read(n ~/ 32768)?[n % 32768] ?? 0) & bit != 0;
  }

  final _history = <String, CoinTransaction>{};
  int _earned;
  int _archivedCoins;
  int get archivedCoins => _archivedCoins;
  final _recentRewardIds = <String>[];
  int _spent = 0;
  int get earned => _earned;
  int get spent => _spent;
  int get balance => earned - spent;
  Iterable<CoinTransaction> get history => _history.values;
  bool contains(String id) => _history.containsKey(id) || _archived(id);
  int amountOf(String id) => _history[id]?.amount ?? 0;

  bool add(String id, String label, int amount, DateTime date) {
    if (contains(id) || balance + amount < 0 || amount == 0) return false;
    _history[id] = CoinTransaction(id, label, amount, date);
    if (amount > 0 && _position(id) != null) {
      _campaignIds.add(id);
      if (_campaignIds.length > 512) {
        final removed = _history.remove(_campaignIds.removeAt(0))!;
        final (n, bit) = _position(removed.id)!;
        archive.edit(n ~/ 32768)[n % 32768] |= bit;
        _archivedCoins += removed.amount;
      }
    }
    if ((id.startsWith('trail/') ||
            id.startsWith('wheel/') ||
            id.startsWith('notes/')) &&
        amount > 0) {
      _recentRewardIds.add(id);
      if (_recentRewardIds.length > 32) {
        final removed = _history.remove(_recentRewardIds.removeAt(0))!;
        _archivedCoins += removed.amount;
      }
    }
    if (amount > 0) {
      _earned += amount;
    } else {
      _spent -= amount;
    }
    return true;
  }

  WalletSnapshot snapshot() => (
    history: Map<String, CoinTransaction>.of(_history),
    earned: _earned,
    spent: _spent,
    archivedCoins: _archivedCoins,
    archive: archive.copy(),
    campaignIds: List.of(_campaignIds),
    recentRewardIds: List<String>.of(_recentRewardIds),
  );

  void restore(WalletSnapshot snap) {
    _history
      ..clear()
      ..addAll(snap.history);
    archive = snap.archive;
    _campaignIds
      ..clear()
      ..addAll(snap.campaignIds);
    _earned = snap.earned;
    _spent = snap.spent;
    _archivedCoins = snap.archivedCoins;
    _recentRewardIds
      ..clear()
      ..addAll(snap.recentRewardIds);
  }

  List<Map<String, Object>> toJson() => [
    for (final transaction in history) transaction.toJson(),
  ];
}
