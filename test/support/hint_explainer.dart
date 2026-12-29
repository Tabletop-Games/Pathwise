import 'package:pathwise/logic/engine/deduction.dart';
import 'package:pathwise/logic/puzzle.dart';

/// Why the next move of a board is the right one, as a player could reason it
/// out from the board in front of them.
final class HintExplanation {
  const HintExplanation({
    required this.from,
    required this.to,
    required this.technique,
    required this.tier,
    required this.text,
    required this.lookahead,
  });

  /// The move: from the tip of the route to the next cell of the solution.
  final int from;
  final int to;

  /// A stable technique id such as `forced_degree`.
  final String technique;

  /// 1 for a local deduction, 2 and 3 for lookahead.
  final int tier;

  /// A plain sentence naming the reason.
  final String text;

  /// How many earlier deductions this one rests on. Zero means it follows
  /// directly from the board.
  final int lookahead;
}

/// Explains the move that follows [route] on the certified [solution].
///
/// [route] must be a prefix of the solution. The explanation comes from the
/// logic solver run on the board as the player sees it (the route so far, the
/// clues, the walls and the mechanics). It never reads the solution to decide
/// what to say; the solution only picks which of the solver's deductions to
/// report. Returns null when logic alone does not decide the move.
HintExplanation? explainNextMove(
  Puzzle puzzle,
  List<int> solution,
  List<int> route,
) {
  if (route.isEmpty ||
      route.length >= solution.length ||
      route.last != solution[route.length - 1]) {
    return null;
  }
  final tip = route.last;
  final next = solution[route.length];
  final result = deduce(puzzle, prefix: route);
  if (!result.solved && result.inconsistent) return null;
  for (final step in result.steps) {
    final joins =
        (step.from == tip && step.to == next) ||
        (step.from == next && step.to == tip);
    if (!joins || !step.inRoute) continue;
    return HintExplanation(
      from: tip,
      to: next,
      technique: step.technique,
      tier: step.tier,
      text: step.explanation,
      lookahead: step.depth,
    );
  }
  return null;
}
