import '../puzzle.dart';
import '../puzzle_profile.dart';
import 'construct.dart';
import 'deduction.dart';
import 'difficulty.dart';
import 'render.dart';
import 'spec.dart';

/// A text report on one generated board, for the developer dashboard and the
/// generation tools. It re-runs the logic solver to list the deductions, so it
/// is not meant for gameplay paths.
String describeGeneration(
  PuzzleSpec spec,
  VerifiedPuzzle board, {
  GenerationStats? stats,
  int? milliseconds,
  int traceLimit = 40,
}) {
  final puzzle = board.puzzle;
  final profile = board.profile;
  final lines = <String>[
    '${spec.id}  ${puzzle.size}x${puzzle.size}  seed ${spec.seed}',
    'asked: ${spec.band.name} ${spec.archetype.name} '
        '[${_mechanics(puzzle)}] ${spec.style.name}',
  ];
  if (profile == null) {
    lines.add('hand-built board: no generation profile');
  } else {
    final (low, high) = bandRange(profile.band);
    lines
      ..add(
        'got: ${profile.band.name}  difficulty '
        '${profile.difficulty.toStringAsFixed(1)} '
        '(band ${low.toStringAsFixed(0)}–${high.toStringAsFixed(0)})  '
        'fallback ${profile.fallback}',
      )
      ..add(
        'logic: hardest tier ${profile.hardestTier}, '
        '${profile.deductionSteps} deductions, depth ${profile.chainDepth}',
      )
      ..add(
        'walk: forced moves ${(profile.forcedMoveRatio * 100).round()}%, '
        '${profile.trapCount} wrong options, deepest ${profile.trapDepth}',
      )
      ..add(
        'expected solve ${(profile.expectedSolveMs / 1000).toStringAsFixed(0)}s '
        '(model estimate)  solver nodes ${profile.solverNodes}',
      )
      ..add(
        'techniques: ${profile.techniques.entries.map((e) => '${e.key}×${e.value}').join(', ')}',
      )
      ..add(
        'parts: ${profile.formations.map((f) => '${f.kind}${f.shape == null ? '' : ':${f.shape}'}/${f.cells}=${f.relevance.name}').join(', ')}',
      )
      ..add('fingerprint: ${profile.fingerprint}');
  }
  if (stats != null) {
    lines
      ..add(
        'generation: ${milliseconds ?? '?'} ms, ${stats.attempts} attempts, '
        '${stats.accepted} accepted, solver ${stats.solverCalls} calls / '
        '${stats.solverNodes} nodes, ${stats.deduceCalls} logic runs',
      )
      ..add('rejected: ${stats.rejections}');
  }
  lines
    ..add('')
    ..add(describeBoard(puzzle))
    ..add('')
    ..add(describeBoard(puzzle, route: board.solution))
    ..add('')
    ..add('solution: ${board.solution.join(' → ')}');

  final logic = deduce(puzzle);
  lines
    ..add('')
    ..add(
      'deduction trace (${logic.solved ? 'solved by logic' : 'NOT solved'}, '
      '${logic.steps.length} steps):',
    );
  for (final step in logic.steps.take(traceLimit)) {
    lines.add(
      '${step.depth.toString().padLeft(3)} T${step.tier} ${step.technique} '
      '${step.from}-${step.to} ${step.inRoute ? 'in' : 'out'}'
      '${step.cell >= 0 ? ' @${step.cell}' : ''}',
    );
  }
  if (logic.steps.length > traceLimit) {
    lines.add('… ${logic.steps.length - traceLimit} more');
  }
  return lines.join('\n');
}

String _mechanics(Puzzle puzzle) {
  final parts = [
    if (puzzle.walls.isNotEmpty) 'walls ${puzzle.walls.length}',
    if (puzzle.iceTiles.isNotEmpty) 'ice ${puzzle.iceTiles.length}',
    if (puzzle.gate != null) 'gate',
    if (puzzle.portal != null) 'portal',
  ];
  return parts.isEmpty ? 'classic' : parts.join(', ');
}
