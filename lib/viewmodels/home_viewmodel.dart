import '../logic/ad_service.dart';
import '../model/app_model.dart';
import '../model/game_state.dart';

/// Where today's Daily Challenge stands, for the Home card.
enum DailyStatus { notStarted, inProgress, completed }

/// Next 00:00 UTC boundary strictly after [now].
DateTime nextUtcMidnight(DateTime now) {
  final utc = now.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day + 1);
}

/// Time remaining until the next 00:00 UTC reset.
Duration durationUntilNextUtcMidnight(DateTime now) {
  final utc = now.toUtc();
  final remaining = nextUtcMidnight(utc).difference(utc);
  return remaining.isNegative ? Duration.zero : remaining;
}

/// Compact countdown for a completed Daily Challenge (`In 21h 17m`, `In 37m`,
/// `In <1m`).
String formatDailyCountdown(Duration remaining) {
  if (remaining < const Duration(minutes: 1)) return 'In <1m';
  final totalMinutes = remaining.inMinutes;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours > 0) return 'In ${hours}h ${minutes}m';
  return 'In ${minutes}m';
}

/// Delay until the next visible minute boundary (or UTC midnight when under
/// one minute remains), plus 1ms so the boundary has elapsed when the timer
/// fires.
Duration delayUntilNextDailyCountdownTick(DateTime now) {
  final remaining = durationUntilNextUtcMidnight(now);
  final remainingMs = remaining.inMilliseconds;
  if (remainingMs <= 0) return const Duration(milliseconds: 1);
  if (remainingMs < 60000) return Duration(milliseconds: remainingMs + 1);
  final intoMinuteMs = remainingMs - (remainingMs ~/ 60000) * 60000;
  return Duration(milliseconds: intoMinuteMs + 1);
}

/// Presentation logic for the Home screen and puzzle launch/exit coordination.
class HomeViewModel {
  HomeViewModel({required this.model, required this.ads});

  final AppModel model;
  final AdService ads;

  /// Daily card state: a stored result is completed, an open attempt is in
  /// progress, anything else has not started.
  DailyStatus dailyStatus({
    required bool hasResult,
    required PuzzleId current,
  }) => hasResult
      ? DailyStatus.completed
      : model.hasAttempt(current)
      ? DailyStatus.inProgress
      : DailyStatus.notStarted;

  bool canOpenPuzzle(PuzzleId id) {
    if (model.activeId != null) return false;
    if (id.mode == PlayMode.levels && !model.canPlayLevel(id.level)) {
      return false;
    }
    return true;
  }

  Future<bool> preparePuzzle(PuzzleId id, {bool replay = false}) async {
    if (!canOpenPuzzle(id)) return false;
    if (id.mode == PlayMode.attack) {
      return model.openAttack();
    }
    await model.open(id, replay: replay);
    return true;
  }

  Future<void> handlePuzzleExit({
    required bool completedBeforeExit,
    required bool canPresentAd,
    required bool Function() stillPresent,
  }) async {
    model.close();
    if (!model.adFree && completedBeforeExit) {
      await ads.afterCompletedExit(
        canPresent: canPresentAd && !model.adFree,
        stillPresent: stillPresent,
      );
    }
  }
}
