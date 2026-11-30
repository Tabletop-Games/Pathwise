import '../model/app_model.dart';
import '../model/time_attack.dart';

/// One duration card on the Time Attack selection screen. [best] is null until
/// the player has scored in that duration.
class AttackOption {
  const AttackOption(this.minutes, this.best);
  final int minutes;
  final int? best;
}

/// Presentation logic for the Time Attack selection screen.
class TimeAttackViewModel {
  TimeAttackViewModel(this.model);

  final AppModel model;

  static const durations = [1, 3, 5];

  bool get running => model.attack?.finished == false;

  /// While a run is in progress its duration is fixed.
  int get selectedMinutes =>
      running ? model.attack!.minutes : model.attackMinutes;

  List<AttackOption> get options => [
    for (final minutes in durations)
      AttackOption(minutes, switch (model.attackBestFor(minutes)) {
        0 => null,
        final best => best,
      }),
  ];

  String get startLabel => running
      ? 'Resume $selectedMinutes-minute challenge'
      : 'Start $selectedMinutes-minute challenge';

  void select(int minutes) {
    if (!running) model.selectAttackMinutes(minutes);
  }
}

/// Labelled values for the Time Attack results screen. "Previous best" is the
/// best score before this run for the same duration.
class TimeAttackResults {
  TimeAttackResults(this.run);

  final AttackRun run;

  int get score => run.score;
  int get solved => run.clears.length;
  int get coins => run.coins;
  int get previousBest => run.previousBest;
  int get minutes => run.minutes;
  bool get newBest => run.record && run.canRank;
  bool get canRank => run.canRank;

  /// Averages and fastest solve only exist once a puzzle was solved.
  Duration? get average =>
      solved == 0 ? null : Duration(milliseconds: run.average);
  Duration? get fastest =>
      solved == 0 ? null : Duration(milliseconds: run.fastest);

  String get headline => newBest ? 'New personal best!' : 'Run complete';
}
