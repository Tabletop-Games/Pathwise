import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/bytes.dart';
import 'package:pathwise/catalogue/record.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/spec.dart';
import 'package:pathwise/logic/game_controller.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_solver.dart';
import 'package:pathwise/logic/star_rating.dart';

import '../support/catalogue_fixture.dart';

void main() {
  final boards = sampleBoards();

  test('the sample covers every mechanic', () {
    expect(boards.any((b) => b.puzzle.walls.isNotEmpty), isTrue);
    expect(boards.any((b) => b.puzzle.iceTiles.isNotEmpty), isTrue);
    expect(boards.any((b) => b.puzzle.gate != null), isTrue);
    expect(boards.any((b) => b.puzzle.portal != null), isTrue);
    expect({for (final b in boards) b.puzzle.size}.length, greaterThan(2));
  });

  group('round trip', () {
    for (final (index, board) in boards.indexed) {
      test('level ${sampleLevels[index]} keeps its board and solution', () {
        final bytes = encodeLevel(
          board,
          candidate: 7,
          style: CheckpointStyle.sparse,
        );
        final decoded = decodeLevel(bytes);
        final back = decoded.board;
        expect(canonicalBoard(back.puzzle), canonicalBoard(board.puzzle));
        expect(rawBoard(back.puzzle), rawBoard(board.puzzle));
        expect(back.puzzle.checkpoints, board.puzzle.checkpoints);
        expect(back.solution, board.solution);
        expect(back.puzzle.size, board.puzzle.size);
        expect(decoded.candidate, 7);
        expect(decoded.style, CheckpointStyle.sparse);
        // Still the unique solution under the exact solver.
        final proof = solve(back.puzzle);
        expect(proof.unique, isTrue);
        expect(proof.first, back.solution);
      });

      test('level ${sampleLevels[index]} keeps its difficulty and stars', () {
        final original = board.profile!;
        final back = decodeLevel(
          encodeLevel(board, candidate: 0, style: CheckpointStyle.standard),
        ).board.profile!;
        expect(back.band, original.band);
        expect(back.archetype, original.archetype);
        expect(back.hardestTier, original.hardestTier);
        expect(back.expectedSolveMs, original.expectedSolveMs);
        expect(back.difficulty, closeTo(original.difficulty, 0.05));
        expect(back.fallback, 0);
        final decoded = decodeLevel(
          encodeLevel(board, candidate: 0, style: CheckpointStyle.standard),
        ).board;
        final before = starThresholdsForBoard(board);
        final after = starThresholdsForBoard(decoded);
        expect(after.multiplier, before.multiplier);
        expect(after.threeStarMs, before.threeStarMs);
        expect(after.twoStarMs, before.twoStarMs);
        expect(after.oneStarMs, before.oneStarMs);
      });

      test(
        'level ${sampleLevels[index]} plays through the real controller',
        () {
          final decoded = decodeLevel(
            encodeLevel(board, candidate: 0, style: CheckpointStyle.standard),
          ).board;
          final game = GameController(decoded);
          expect(game.begin(decoded.puzzle.start), isTrue);
          // Ice and portals move the route on by themselves, so the next cell
          // to step to is the one after the route so far.
          while (!game.complete) {
            final before = game.length;
            expect(game.step(decoded.solution[before]), RouteEdit.advance);
            expect(game.length, greaterThan(before));
          }
          expect(game.path, decoded.solution);
        },
      );
    }
  });

  test('records are small', () {
    for (final board in boards) {
      final bytes = encodeLevel(
        board,
        candidate: 0,
        style: CheckpointStyle.standard,
      );
      expect(bytes.length, lessThan(120), reason: '${board.puzzle.size}');
    }
  });

  test('a board without a profile cannot be catalogued', () {
    final plain = VerifiedPuzzle(Puzzle(2, [0, 2]), [0, 1, 3, 2]);
    expect(
      () => encodeLevel(plain, candidate: 0, style: CheckpointStyle.standard),
      throwsArgumentError,
    );
  });

  test('a candidate index beyond the field is refused', () {
    expect(
      () => encodeLevel(
        boards.first,
        candidate: maxCandidate + 1,
        style: CheckpointStyle.standard,
      ),
      throwsRangeError,
    );
  });

  group('malformed records', () {
    final good = encodeLevel(
      boards[4],
      candidate: 3,
      style: CheckpointStyle.standard,
    );

    test('every truncation is refused', () {
      for (var length = 0; length < good.length; length++) {
        expect(
          () => decodeLevel(Uint8List.sublistView(good, 0, length)),
          throwsA(isA<CatalogueFormatException>()),
          reason: 'length $length',
        );
      }
    });

    test('a flipped bit never yields a playable wrong board', () {
      // Each damaged record must be refused or decode to the same board.
      final original = canonicalBoard(boards[4].puzzle);
      var refused = 0;
      for (var bit = 0; bit < good.length * 8; bit++) {
        final damaged = Uint8List.fromList(good)..[bit ~/ 8] ^= 1 << (bit % 8);
        try {
          final decoded = decodeLevel(damaged).board;
          // Only metadata fields may change without a refusal.
          expect(canonicalBoard(decoded.puzzle), original, reason: 'bit $bit');
        } on CatalogueFormatException {
          refused++;
        }
      }
      expect(refused, greaterThan(good.length * 4));
    });
  });
}
