import '../logic/engine/schedule.dart';
import '../logic/engine/spec.dart';

enum PlayMode { levels, daily, attack }

/// Distinguishes the three Daily Challenge result presentation states.
enum DailyResultKind {
  /// Opening an already-completed Daily Challenge to view its saved result.
  viewingSaved,

  /// Just completed a Daily Challenge for the first time.
  firstCompletion,

  /// Just completed a replay of an already-completed Daily Challenge.
  replayCompletion,
}

String dayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

final class PuzzleId {
  const PuzzleId._(this.mode, this.value);

  const PuzzleId.level(int number) : this._(PlayMode.levels, number);
  const PuzzleId.daily(String day) : this._(PlayMode.daily, day);
  const PuzzleId.attack(String key) : this._(PlayMode.attack, key);

  final PlayMode mode;
  final Object value;
  String get key => '${mode.name}/$value';

  String get title => switch (mode) {
    PlayMode.attack => 'Time Attack',
    PlayMode.levels => 'Level $value',
    PlayMode.daily => 'Daily Challenge',
  };

  /// The generation spec: board size, difficulty band, structure and
  /// mechanics. It depends only on the identity, never on the player.
  PuzzleSpec get spec => switch (mode) {
    PlayMode.levels => campaignSpec(level),
    PlayMode.daily => dailySpec(value as String),
    PlayMode.attack => attackSpec(value as String, attackIndex),
  };

  int get size => spec.size;

  /// The board that follows this one in its mode, when there is one. The model
  /// builds it in the background while this one is played.
  PuzzleId? get following => switch (mode) {
    PlayMode.levels => PuzzleId.level(level + 1),
    PlayMode.attack => PuzzleId.attack(
      '${(value as String).substring(0, (value as String).lastIndexOf('/'))}'
      '/${attackIndex + 1}',
    ),
    PlayMode.daily => null,
  };

  int get attackIndex => int.parse((value as String).split('/').last);
  String? get layoutLabel => mode != PlayMode.attack || attackIndex < 3
      ? null
      : switch (attackIndex % 3) {
          0 => 'Guided checkpoints',
          1 => 'Sparse checkpoints',
          _ => 'Standard checkpoints',
        };

  int get level => value as int;
}

typedef RunResult = ({int milliseconds, int hints, bool unassisted});
