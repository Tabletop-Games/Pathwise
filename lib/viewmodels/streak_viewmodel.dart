import '../model/app_model.dart';
import '../model/economy.dart';
import '../model/game_state.dart';
import '../model/play_streak.dart';
import 'home_viewmodel.dart';

sealed class FreezePurchaseResult {
  const FreezePurchaseResult();
}

final class FreezePurchased extends FreezePurchaseResult {
  const FreezePurchased();
}

final class FreezeInsufficientCoins extends FreezePurchaseResult {
  const FreezeInsufficientCoins(this.shortfall);
  final int shortfall;
}

final class FreezePurchaseUnavailable extends FreezePurchaseResult {
  const FreezePurchaseUnavailable();
}

/// What a day in the weekly row shows. Derived from the stored streak history.
enum StreakDayKind { played, protected, recovered, today, missed }

class StreakDay {
  const StreakDay(this.date, this.kind);
  final DateTime date;
  final StreakDayKind kind;
}

/// Presentation logic for Play Streak and Streak Freeze purchases.
class StreakViewModel {
  StreakViewModel(this.model);

  final AppModel model;

  int get count => model.streak.count;
  bool get freezeFull => model.streak.freezes >= economy.maxFreezes;
  int get freezePrice => economy.freezePrice;

  int get longest => model.streak.longest;
  int get freezes => model.streak.freezes;
  int get maxFreezes => economy.maxFreezes;
  bool get storageError => model.storageError;

  /// Coins the next completed Daily pays as a streak reward.
  int get nextReward => economy.dailyStreakReward(count + 1);

  /// Completed days still needed before the streak reward rises.
  int get daysUntilRewardRise => 5 - count % 5;

  /// Progress toward the next reward rise, 0 to 1.
  double get rewardRiseProgress => (count % 5) / 5;

  bool get recovering => model.dailyRecoveryDate != null;

  /// The last seven days ending today, from the real streak history.
  List<StreakDay> get week {
    final today = PlayStreak.calendarDate(model.todayKey);
    final todayText = model.todayKey;
    return [
      for (var index = 6; index >= 0; index--)
        () {
          final date = today.subtract(Duration(days: index));
          final key = dayKey(date);
          return StreakDay(date, switch (model.streak.days[key]) {
            'played' => StreakDayKind.played,
            'protected' => StreakDayKind.protected,
            'recovered' => StreakDayKind.recovered,
            _ => key == todayText ? StreakDayKind.today : StreakDayKind.missed,
          });
        }(),
    ];
  }

  /// The Daily to open: today's, or the first missed one while recovering.
  PuzzleId get dailyTarget => model.dailyCurrent(
    model.dailyRecoveryDate ?? model.daily.value as String,
  );

  /// True when today's Daily already has a stored result and there is nothing
  /// to recover.
  bool get dailyDone => !recovering && model.result(model.daily) != null;

  DailyStatus get dailyStatus => dailyDone
      ? DailyStatus.completed
      : model.hasAttempt(dailyTarget)
      ? DailyStatus.inProgress
      : DailyStatus.notStarted;

  String get dailyActionLabel => switch ((recovering, dailyStatus)) {
    (true, DailyStatus.inProgress) => 'Resume recovery',
    (true, _) => 'Recover streak',
    (_, DailyStatus.inProgress) => 'Resume Daily Challenge',
    _ => 'Start Daily Challenge',
  };

  Future<FreezePurchaseResult> buyFreeze() async {
    if (freezeFull) return const FreezePurchaseUnavailable();
    if (model.coinBalance < economy.freezePrice) {
      return FreezeInsufficientCoins(economy.freezePrice - model.coinBalance);
    }
    final ok = await model.buyFreeze();
    return ok ? const FreezePurchased() : const FreezePurchaseUnavailable();
  }
}
