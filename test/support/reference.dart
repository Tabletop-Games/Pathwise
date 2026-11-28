import 'package:pathwise/logic/puzzle.dart';

/// An independent reading of the Pathwise rules, written from the player's
/// point of view and sharing no code with `Puzzle`, the solver or the
/// deduction engine. It walks the board one move at a time with plain
/// coordinates and counts complete routes by brute force. Use it only on
/// boards small enough to enumerate.
int referenceCount(Puzzle puzzle, {int limit = 3}) {
  final n = puzzle.size;
  final area = n * n;
  final checkpoints = puzzle.checkpoints;
  final walls = {for (final (a, b) in puzzle.walls) a < b ? '$a-$b' : '$b-$a'};
  final ice = puzzle.iceTiles;
  final gate = puzzle.gate;
  final portal = puzzle.portal;
  final path = <int>[checkpoints.first];
  final seen = <int>{checkpoints.first};
  var found = 0;

  bool walled(int a, int b) => walls.contains(a < b ? '$a-$b' : '$b-$a');

  int nextNumber() => 1 + path.where(checkpoints.contains).length;

  /// Places [cell], checking the rules that apply to entering it, then follows
  /// any forced continuation. Returns false, leaving the path as it found it
  /// only if the caller restores, when the move is illegal.
  bool arrive(int cell, int rowStep, int columnStep, {required bool jumped}) {
    if (seen.contains(cell)) return false;
    final number = checkpoints.indexOf(cell) + 1;
    if (number != 0 && number != nextNumber()) return false;
    if (gate != null && cell == gate.$2 && !seen.contains(gate.$1)) {
      return false;
    }
    if (cell == checkpoints.last && path.length + 1 != area) return false;
    path.add(cell);
    seen.add(cell);
    if (!jumped && portal != null && (cell == portal.$1 || cell == portal.$2)) {
      final partner = cell == portal.$1 ? portal.$2 : portal.$1;
      return arrive(partner, 0, 0, jumped: true);
    }
    if (!jumped && ice.contains(cell)) {
      final row = cell ~/ n + rowStep;
      final column = cell % n + columnStep;
      if (row < 0 || row >= n || column < 0 || column >= n) return false;
      final next = row * n + column;
      if (walled(cell, next)) return false;
      return arrive(next, rowStep, columnStep, jumped: false);
    }
    return true;
  }

  void restore(int length) {
    while (path.length > length) {
      seen.remove(path.removeLast());
    }
  }

  void search() {
    if (found >= limit) return;
    if (path.length == area) {
      if (path.last == checkpoints.last) found++;
      return;
    }
    if (path.last == checkpoints.last) return;
    final tip = path.last;
    final row = tip ~/ n;
    final column = tip % n;
    for (final (rowStep, columnStep) in const [
      (-1, 0),
      (1, 0),
      (0, -1),
      (0, 1),
    ]) {
      final r = row + rowStep;
      final c = column + columnStep;
      if (r < 0 || r >= n || c < 0 || c >= n) continue;
      final next = r * n + c;
      if (walled(tip, next)) continue;
      final length = path.length;
      if (arrive(next, rowStep, columnStep, jumped: false)) search();
      restore(length);
    }
  }

  search();
  return found;
}
