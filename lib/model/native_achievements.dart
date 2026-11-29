enum AchievementMetric {
  solves,
  threeStar,
  hintFree,
  precision,
  daily,
  attackFinished,
  attackScore,
  research,
  themes,
  tips,
  crates,
}

final class NativeAchievement {
  const NativeAchievement(
    this.id,
    this.name,
    this.description,
    this.metric,
    this.target, {
    this.incremental = false,
    this.hidden = false,
  });

  final String id, name, description;
  final AchievementMetric metric;
  final int target;
  final bool incremental, hidden;

  int progress(Map<AchievementMetric, int> counters) =>
      (counters[metric] ?? 0).clamp(0, target);
  bool earned(Map<AchievementMetric, int> counters) =>
      progress(counters) == target;
}

const nativeAchievements = [
  NativeAchievement(
    'firstSteps',
    'First Steps',
    'Solve your first campaign or Daily puzzle',
    AchievementMetric.solves,
    1,
  ),
  NativeAchievement(
    'gettingStarted',
    'Getting Started',
    'Solve 10 campaign or Daily puzzles',
    AchievementMetric.solves,
    10,
    incremental: true,
  ),
  NativeAchievement(
    'apprentice',
    'Puzzle Apprentice',
    'Solve 50 campaign or Daily puzzles',
    AchievementMetric.solves,
    50,
    incremental: true,
  ),
  NativeAchievement(
    'enthusiast',
    'Puzzle Enthusiast',
    'Solve 100 campaign or Daily puzzles',
    AchievementMetric.solves,
    100,
    incremental: true,
  ),
  NativeAchievement(
    'expert',
    'Puzzle Expert',
    'Solve 500 campaign or Daily puzzles',
    AchievementMetric.solves,
    500,
    incremental: true,
  ),
  NativeAchievement(
    'master',
    'Puzzle Master',
    'Solve 1,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    1000,
    incremental: true,
  ),
  NativeAchievement(
    'legend',
    'Puzzle Legend',
    'Solve 5,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    5000,
    incremental: true,
  ),
  NativeAchievement(
    'immortal',
    'Puzzle Immortal',
    'Solve 10,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    10000,
    incremental: true,
    hidden: true,
  ),
  NativeAchievement(
    'starFive',
    'Rising Star',
    'Earn three stars on 5 campaign levels',
    AchievementMetric.threeStar,
    5,
    incremental: true,
  ),
  NativeAchievement(
    'starTen',
    'Star Collector',
    'Earn three stars on 10 campaign levels',
    AchievementMetric.threeStar,
    10,
    incremental: true,
  ),
  NativeAchievement(
    'starTwenty',
    'Star Pathfinder',
    'Earn three stars on 20 campaign levels',
    AchievementMetric.threeStar,
    20,
    incremental: true,
  ),
  NativeAchievement(
    'starFifty',
    'Star Explorer',
    'Earn three stars on 50 campaign levels',
    AchievementMetric.threeStar,
    50,
    incremental: true,
  ),
  NativeAchievement(
    'starHundred',
    'Star Expert',
    'Earn three stars on 100 campaign levels',
    AchievementMetric.threeStar,
    100,
    incremental: true,
  ),
  NativeAchievement(
    'starFiveHundred',
    'Star Master',
    'Earn three stars on 500 campaign levels',
    AchievementMetric.threeStar,
    500,
    incremental: true,
  ),
  NativeAchievement(
    'independent',
    'Independent Thinker',
    'Solve a campaign or Daily puzzle without hints',
    AchievementMetric.hintFree,
    1,
  ),
  NativeAchievement(
    'cleanSweep',
    'Clean Sweep',
    'Solve 25 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    25,
    incremental: true,
  ),
  NativeAchievement(
    'untouchable',
    'Untouchable',
    'Solve 100 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    100,
    incremental: true,
  ),
  NativeAchievement(
    'pureLogic',
    'Pure Logic',
    'Solve 500 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    500,
    incremental: true,
  ),
  NativeAchievement(
    'firstTry',
    'First-Try Genius',
    'Solve a campaign or Daily puzzle on the first try without Clear or hints',
    AchievementMetric.precision,
    1,
  ),
  NativeAchievement(
    'precision',
    'Perfect Precision',
    'Solve 100 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    100,
    incremental: true,
  ),
  NativeAchievement(
    'dailyDiscovery',
    'Daily Discovery',
    'Solve your first Daily Challenge',
    AchievementMetric.daily,
    1,
  ),
  NativeAchievement(
    'dailyRoutine',
    'Daily Routine',
    'Solve 7 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    7,
    incremental: true,
  ),
  NativeAchievement(
    'dailyDevotion',
    'Daily Devotion',
    'Solve 30 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    30,
    incremental: true,
  ),
  NativeAchievement(
    'dailyVeteran',
    'Daily Veteran',
    'Solve 100 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    100,
    incremental: true,
  ),
  NativeAchievement(
    'dailyLegend',
    'Daily Legend',
    'Solve 365 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    365,
    incremental: true,
    hidden: true,
  ),
  NativeAchievement(
    'againstTheClock',
    'Against the Clock',
    'Finish a Time Attack session with at least one solve',
    AchievementMetric.attackFinished,
    1,
  ),
  NativeAchievement(
    'quickDraw',
    'Quick Draw',
    'Score 300 points in one Time Attack session',
    AchievementMetric.attackScore,
    300,
  ),
  NativeAchievement(
    'speedSolver',
    'Speed Solver',
    'Score 600 points in one Time Attack session',
    AchievementMetric.attackScore,
    600,
  ),
  NativeAchievement(
    'timeLord',
    'Time Lord',
    'Score 1,000 points in one Time Attack session',
    AchievementMetric.attackScore,
    1000,
    hidden: true,
  ),
  NativeAchievement(
    'firstInvestment',
    'First Investment',
    'Purchase your first Research rank',
    AchievementMetric.research,
    1,
  ),
  NativeAchievement(
    'researcher',
    'Researcher',
    'Purchase 25 Research ranks',
    AchievementMetric.research,
    25,
    incremental: true,
  ),
  NativeAchievement(
    'masterResearcher',
    'Master Researcher',
    'Purchase 100 Research ranks',
    AchievementMetric.research,
    100,
    incremental: true,
  ),
  NativeAchievement(
    'themeCollector',
    'Theme Collector',
    'Unlock 5 themes individually',
    AchievementMetric.themes,
    5,
    incremental: true,
  ),
  NativeAchievement(
    'styleMaster',
    'Style Master',
    'Unlock 15 themes individually',
    AchievementMetric.themes,
    15,
    incremental: true,
  ),
  NativeAchievement(
    'luckyFind',
    'Lucky Find',
    'Collect a Legendary supply crate',
    AchievementMetric.crates,
    1,
    hidden: true,
  ),
  NativeAchievement(
    'solvesMilestone25000',
    'Wayfinder',
    'Solve 25,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    25000,
  ),
  NativeAchievement(
    'solvesMilestone50000',
    'Pathfinder',
    'Solve 50,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    50000,
  ),
  NativeAchievement(
    'solvesMilestone100000',
    'Trail Legend',
    'Solve 100,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    100000,
  ),
  NativeAchievement(
    'solvesMilestone250000',
    'Endless Explorer',
    'Solve 250,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    250000,
  ),
  NativeAchievement(
    'solvesMilestone500000',
    'Trailblazing Legend',
    'Solve 500,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    500000,
  ),
  NativeAchievement(
    'solvesMilestone1000000',
    'Million Paths',
    'Solve 1,000,000 campaign or Daily puzzles',
    AchievementMetric.solves,
    1000000,
  ),
  NativeAchievement(
    'threeStarMilestone1000',
    'Star Navigator',
    'Earn three stars on 1,000 campaign levels',
    AchievementMetric.threeStar,
    1000,
    incremental: true,
  ),
  NativeAchievement(
    'threeStarMilestone5000',
    'Star Voyager',
    'Earn three stars on 5,000 campaign levels',
    AchievementMetric.threeStar,
    5000,
    incremental: true,
  ),
  NativeAchievement(
    'threeStarMilestone10000',
    'Star Legend',
    'Earn three stars on 10,000 campaign levels',
    AchievementMetric.threeStar,
    10000,
    incremental: true,
  ),
  NativeAchievement(
    'threeStarMilestone25000',
    'Star Trailblazer',
    'Earn three stars on 25,000 campaign levels',
    AchievementMetric.threeStar,
    25000,
  ),
  NativeAchievement(
    'threeStarMilestone50000',
    'Star Champion',
    'Earn three stars on 50,000 campaign levels',
    AchievementMetric.threeStar,
    50000,
  ),
  NativeAchievement(
    'threeStarMilestone100000',
    'Star Luminary',
    'Earn three stars on 100,000 campaign levels',
    AchievementMetric.threeStar,
    100000,
  ),
  NativeAchievement(
    'threeStarMilestone250000',
    'Star Constellation',
    'Earn three stars on 250,000 campaign levels',
    AchievementMetric.threeStar,
    250000,
  ),
  NativeAchievement(
    'threeStarMilestone500000',
    'Star Galaxy',
    'Earn three stars on 500,000 campaign levels',
    AchievementMetric.threeStar,
    500000,
  ),
  NativeAchievement(
    'threeStarMilestone1000000',
    'Star Universe',
    'Earn three stars on 1,000,000 campaign levels',
    AchievementMetric.threeStar,
    1000000,
  ),
  NativeAchievement(
    'hintFreeMilestone1000',
    'Clear Thinking',
    'Solve 1,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    1000,
    incremental: true,
  ),
  NativeAchievement(
    'hintFreeMilestone5000',
    'Logic Explorer',
    'Solve 5,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    5000,
    incremental: true,
  ),
  NativeAchievement(
    'hintFreeMilestone10000',
    'Logic Legend',
    'Solve 10,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    10000,
    incremental: true,
  ),
  NativeAchievement(
    'hintFreeMilestone25000',
    'Logic Pathfinder',
    'Solve 25,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    25000,
  ),
  NativeAchievement(
    'hintFreeMilestone50000',
    'Logic Champion',
    'Solve 50,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    50000,
  ),
  NativeAchievement(
    'hintFreeMilestone100000',
    'Logic Luminary',
    'Solve 100,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    100000,
  ),
  NativeAchievement(
    'hintFreeMilestone250000',
    'Logic Voyager',
    'Solve 250,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    250000,
  ),
  NativeAchievement(
    'hintFreeMilestone500000',
    'Logic Trailblazer',
    'Solve 500,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    500000,
  ),
  NativeAchievement(
    'hintFreeMilestone1000000',
    'Logic Immortal',
    'Solve 1,000,000 campaign or Daily puzzles without hints',
    AchievementMetric.hintFree,
    1000000,
  ),
  NativeAchievement(
    'precisionMilestone500',
    'Careful Explorer',
    'Solve 500 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    500,
    incremental: true,
  ),
  NativeAchievement(
    'precisionMilestone1000',
    'Steady Hand',
    'Solve 1,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    1000,
    incremental: true,
  ),
  NativeAchievement(
    'precisionMilestone5000',
    'Precision Pathfinder',
    'Solve 5,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    5000,
    incremental: true,
  ),
  NativeAchievement(
    'precisionMilestone10000',
    'Precision Legend',
    'Solve 10,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    10000,
    incremental: true,
  ),
  NativeAchievement(
    'precisionMilestone25000',
    'Precision Champion',
    'Solve 25,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    25000,
  ),
  NativeAchievement(
    'precisionMilestone50000',
    'Precision Luminary',
    'Solve 50,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    50000,
  ),
  NativeAchievement(
    'precisionMilestone100000',
    'Precision Voyager',
    'Solve 100,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    100000,
  ),
  NativeAchievement(
    'precisionMilestone250000',
    'Precision Trailblazer',
    'Solve 250,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    250000,
  ),
  NativeAchievement(
    'precisionMilestone500000',
    'Precision Immortal',
    'Solve 500,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    500000,
  ),
  NativeAchievement(
    'precisionMilestone1000000',
    'Perfect Million',
    'Solve 1,000,000 campaign or Daily puzzles on the first try without Clear or hints',
    AchievementMetric.precision,
    1000000,
  ),
  NativeAchievement(
    'dailyMilestone730',
    'Daily Explorer',
    'Solve 730 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    730,
    incremental: true,
  ),
  NativeAchievement(
    'dailyMilestone1825',
    'Daily Champion',
    'Solve 1,825 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    1825,
    incremental: true,
  ),
  NativeAchievement(
    'dailyMilestone3650',
    'Daily Luminary',
    'Solve 3,650 Daily Challenges that count toward achievements',
    AchievementMetric.daily,
    3650,
    incremental: true,
  ),
  NativeAchievement(
    'tipsMilestone1',
    'First Companion',
    'Collect a path tip other than the starter tip',
    AchievementMetric.tips,
    1,
  ),
  NativeAchievement(
    'tipsMilestone3',
    'Companion Collector',
    'Collect 3 path tips other than the starter tip',
    AchievementMetric.tips,
    3,
    incremental: true,
  ),
  NativeAchievement(
    'tipsMilestone5',
    'Companion Explorer',
    'Collect 5 path tips other than the starter tip',
    AchievementMetric.tips,
    5,
    incremental: true,
  ),
  NativeAchievement(
    'tipsMilestone10',
    'Companion Keeper',
    'Collect 10 path tips other than the starter tip',
    AchievementMetric.tips,
    10,
    incremental: true,
  ),
  NativeAchievement(
    'tipsMilestone18',
    'Companion Curator',
    'Collect 18 path tips other than the starter tip',
    AchievementMetric.tips,
    18,
    incremental: true,
  ),
  NativeAchievement(
    'cratesMilestone5',
    'Legendary Collector',
    'Collect 5 Legendary supply crates',
    AchievementMetric.crates,
    5,
    incremental: true,
  ),
  NativeAchievement(
    'cratesMilestone10',
    'Legendary Explorer',
    'Collect 10 Legendary supply crates',
    AchievementMetric.crates,
    10,
    incremental: true,
  ),
  NativeAchievement(
    'cratesMilestone25',
    'Legendary Keeper',
    'Collect 25 Legendary supply crates',
    AchievementMetric.crates,
    25,
    incremental: true,
  ),
];

/// Counters that older saves could not reconstruct from aggregate records.
final class AchievementLedger {
  AchievementLedger(Map<String, dynamic> json)
    : precision = _count(json['precision']),
      eligibleDailies = _count(json['eligibleDailies']),
      lastDaily = json['lastDaily'] is String
          ? json['lastDaily'] as String
          : null,
      dailyBoot = _count(json['dailyBoot']),
      dailyTime = _count(json['dailyTime']),
      owner = json['owner'] is String ? json['owner'] as String : null {
    final saved = json['confirmed'];
    if (saved is! Map) return;
    for (final entry in saved.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is String && value is Map) {
        confirmed[key] = {
          for (final row in value.entries)
            if (row.key is String && row.value is int)
              row.key as String: _count(row.value),
        };
      }
    }
  }

  static int _count(Object? value) => value is int && value > 0 ? value : 0;

  int precision, eligibleDailies;
  String? lastDaily, owner;
  int dailyBoot, dailyTime;
  final confirmed = <String, Map<String, int>>{};

  void daily(String date, ({int boot, int milliseconds})? now) {
    if (now == null || now.boot < 0) return;
    final previous = lastDaily;
    if (previous != null) {
      if (date.compareTo(previous) <= 0 || now.boot < dailyBoot) return;
      final lowerBound = now.boot == dailyBoot
          ? now.milliseconds - dailyTime
          : now.milliseconds;
      if (lowerBound < const Duration(hours: 20).inMilliseconds) return;
    }
    eligibleDailies++;
    lastDaily = date;
    dailyBoot = now.boot;
    dailyTime = now.milliseconds;
  }

  void confirm(String account, Map<String, int> progress) {
    confirmed.remove(account);
    confirmed[account] = Map.of(progress);
    while (confirmed.length > 3) {
      confirmed.remove(confirmed.keys.first);
    }
  }

  Map<String, Object?> toJson() => {
    'precision': precision,
    'eligibleDailies': eligibleDailies,
    'lastDaily': lastDaily,
    'dailyBoot': dailyBoot,
    'dailyTime': dailyTime,
    'confirmed': confirmed,
    'owner': owner,
  };
}
