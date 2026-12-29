import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/journey.dart';
import 'package:pathwise/model/progression.dart';
import 'package:pathwise/model/user_preferences.dart';

void main() {
  test('free access and discovery odds follow the complete catalogue', () {
    final themes = PathwiseTheme.values.toList()
      ..sort((a, b) => economy.themePrice(a).compareTo(economy.themePrice(b)));
    expect(
      themes.where((t) => economy.themePrice(t) == 0),
      unorderedEquals([
        PathwiseTheme.field,
        PathwiseTheme.signal,
        PathwiseTheme.terracotta,
        PathwiseTheme.blackwater,
      ]),
    );
    expect(themes.map(economy.themePrice).reduce((a, b) => a + b), 107525);
    expect(PathTip.byPrice.map((t) => t.price).reduce((a, b) => a + b), 36125);
    for (final weights in [
      themes.skip(4).map(mysteryThemeWeight),
      PathTip.byPrice.skip(1).map(mysteryTipWeight),
    ]) {
      expect(weights, everyElement(isPositive));
      expect(
        weights,
        orderedEquals(weights.toList()..sort((a, b) => b.compareTo(a))),
      );
    }
  });

  test('chapter rewards use the chapter being played, with no pack reset', () {
    expect(
      [
        for (final c in [1, 10, 100, 1000, 4000]) chapterRewardCoins(c - 1),
      ],
      [25, 50, 110, 295, 570],
    );
    for (var chapter = 0; chapter < 100000; chapter++) {
      expect(
        chapterRewardCoins(chapter + 1) >= chapterRewardCoins(chapter),
        isTrue,
      );
    }
    expect(economy.campaignBase(chapterFor(225)), 5);
    expect(economy.campaignBase(chapterFor(226)), 6);
    expect(
      economy.campaignBase(chapterFor(10001)),
      economy.campaignBase(chapterFor(10000)),
    );
    expect(
      economy.campaignClearCoins(
        chapter: 9,
        multiplier: 3,
        stars: 2,
        magnetBonus: 1,
        goldenBonus: 2,
        momentumBonus: 0,
      ),
      27,
    );
    expect(
      economy.dailyClearCoins(
        chapter: 9,
        multiplier: 3,
        fortuneBonus: 2,
        goldenBonus: 1,
      ),
      38,
    );
    expect(economy.attackReward(1, chapter: 9), 0);
    expect(economy.attackReward(9, chapter: 9), 32);
  });

  test(
    'past qualifying Dailies add income independently of a streak or boost',
    () {
      expect(economy.dailyExperience(9), 0);
      expect(economy.dailyExperience(10), 5);
      expect(
        economy.dailyClearCoins(
          priorEligibleDays: 100,
          multiplier: 4,
          fortuneBonus: 0,
          goldenBonus: 0,
        ),
        55,
      );
    },
  );

  test('daily tiers slow after the first month', () {
    expect([30, 31, 60, 61, 91].map(economy.dailyStreakReward), [
      35,
      40,
      40,
      45,
      50,
    ]);
    expect(economy.streakInterval(29), 5);
    expect(economy.streakInterval(30), 30);
  });

  test('core ranks stay available and mastery pays twice every ten ranks', () {
    final core = Research.values.expand(
      (r) => List.generate(r.coreLimit, r.price),
    );
    expect(core.length, 101);
    expect(core.reduce((a, b) => a + b), 65376);
    for (final r in Research.values.where((r) => r.limit > r.coreLimit)) {
      final start = r.coreLimit;
      expect(r.remainingClears(start, 0, 0), 0);
      expect(
        r.remainingClears(start + 1, 0, 0),
        r == Research.fortune ? 30 : 100,
      );
      for (var i = start; i < r.limit; i++) {
        final delta = r.effectAt(i + 1) - r.effectAt(i);
        final period = r == Research.momentum ? 5 : 1;
        expect(
          r.price(i) * period,
          lessThanOrEqualTo(delta * (r == Research.fortune ? 27 : 300)),
        );
      }
      expect(r.effectAt(start), start * r.increment);
      expect(
        r.effectAt(start + 10) - r.effectAt(start + 9),
        2 * r.masteryIncrement,
      );
      expect(
        r.effectAt(start + 11) - r.effectAt(start + 10),
        r.masteryIncrement,
      );
      expect(r.effectAt(r.limit + 1), r.effectAt(r.limit));
    }
  });

  test('Daily streak rewards increase every five completed days', () {
    expect(
      [for (var day = 1; day <= 15; day++) economy.dailyStreakReward(day)],
      [10, 10, 10, 10, 10, 15, 15, 15, 15, 15, 20, 20, 20, 20, 20],
    );
  });

  test('Economy 2.0 does not compound research bonuses with timed boosts', () {
    expect(
      economy.campaignClearCoins(
        multiplier: 4,
        magnetBonus: 10,
        goldenBonus: 8,
        momentumBonus: 0,
      ),
      38,
    );
    expect(
      economy.campaignClearCoins(
        multiplier: 4,
        magnetBonus: 10,
        goldenBonus: 8,
        momentumBonus: 16,
      ),
      54,
    );
    expect(
      economy.dailyClearCoins(multiplier: 4, fortuneBonus: 16, goldenBonus: 8),
      64,
    );
  });

  test('advanced cost and benefit bounds and single-slot boost caps hold', () {
    final progress = Progression({
      'ranks': {for (final item in Research.values) item.name: item.limit + 5},
      'inventory': {for (final boost in Boost.values) boost.name: 1},
    });
    for (final item in Research.values) {
      final costs = List.generate(item.limit, item.price);
      expect(costs, everyElement(greaterThan(0)));
      expect(costs.take(item.coreLimit + 300), everyElement(lessThan(200000)));

      for (var i = 1; i < costs.length; i++) {
        expect(costs[i], greaterThanOrEqualTo(costs[i - 1]));
        expect(item.effectAt(i + 1), greaterThan(item.effectAt(i)));
      }
      expect(progress.rank(item), item.limit);
      expect(() => item.price(item.limit), throwsRangeError);
    }
    expect(progress.durationBonus, 24);
    expect(progress.discount(100), 86);
    progress.activate(Boost.quadrupleTen, 1);
    expect(progress.canActivate(Boost.doubleTen, 2), false);
    expect(progress.multiplier(2), 4);
    expect(progress.multiplier(2), 4);
  });
}
