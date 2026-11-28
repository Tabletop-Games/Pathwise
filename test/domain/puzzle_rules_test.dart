import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/puzzle.dart';

void main() {
  test('rejects invalid puzzle definitions', () {
    expect(() => Puzzle(1, [0, 1]), throwsArgumentError);
    expect(() => Puzzle(8, [0, 1]), throwsArgumentError);
    expect(() => Puzzle(4, [1, 1]), throwsArgumentError);
    expect(() => Puzzle(4, [0, 16]), throwsArgumentError);
    expect(() => Puzzle(4, [1]), throwsArgumentError);
  });

  group('walls', () {
    test('block the shared edge in both directions', () {
      final puzzle = Puzzle(3, [0, 8], wall: (0, 1));
      expect(puzzle.isWalled(0, 1), isTrue);
      expect(puzzle.isWalled(1, 0), isTrue);
      expect(puzzle.isWalled(0, 3), isFalse);
      expect(puzzle.rejectionFor(0, 1, 1, 2), MoveRejection.wall);
      expect(puzzle.rejectionFor(1, 0, 2, 2), MoveRejection.wall);
      expect(puzzle.canExtend(0, 3, 1, 2), isTrue);
    });

    test('a wall given in either order is the same wall', () {
      final a = Puzzle(3, [0, 8], walls: [(4, 5)]);
      final b = Puzzle(3, [0, 8], walls: [(5, 4)]);
      expect(a.isWalled(4, 5), isTrue);
      expect(b.isWalled(4, 5), isTrue);
    });
  });

  group('ice', () {
    test('forces the route straight on', () {
      final puzzle = Puzzle(3, [0, 8], iceTiles: [4]);
      expect(puzzle.forcedNext(3, 4), 5);
      expect(puzzle.forcedNext(1, 4), 7);
      expect(puzzle.forcedNext(5, 4), 3);
      expect(puzzle.forcedNext(null, 4), isNull);
      expect(puzzle.rejectionFor(4, 7, 2, 2, previous: 3), MoveRejection.ice);
      expect(puzzle.rejectionFor(4, 5, 2, 2, previous: 3), isNull);
    });

    test('has no way out when the straight cell is off the board', () {
      final puzzle = Puzzle(3, [0, 8], iceTiles: [1]);
      expect(puzzle.forcedNext(0, 1), 2);
      expect(puzzle.forcedNext(4, 1), -1);
    });
  });

  group('keys and gates', () {
    test('the gate opens only after the key was visited', () {
      final puzzle = Puzzle(3, [0, 8], gate: (3, 1));
      expect(puzzle.rejectionFor(0, 1, 1, 2), MoveRejection.gate);
      expect(
        puzzle.rejectionFor(0, 1, 2, 2, hasVisited: (c) => c == 3),
        isNull,
      );
    });
  });

  group('portals', () {
    final puzzle = Puzzle(4, [0, 15], portal: (1, 14));

    test('are one pair: entering either end comes out of the other', () {
      expect(puzzle.portalPartner(1), 14);
      expect(puzzle.portalPartner(14), 1);
      expect(puzzle.portalPartner(5), isNull);
      expect(puzzle.forcedNext(0, 1), 14);
      expect(puzzle.forcedNext(13, 14), 1);
    });

    test('arriving through the pair leaves the route free', () {
      expect(puzzle.forcedNext(1, 14), isNull);
      expect(puzzle.forcedNext(14, 1), isNull);
    });

    test('a route that does not take the jump is refused', () {
      expect(
        puzzle.rejectionFor(1, 5, 2, 2, previous: 0),
        MoveRejection.portal,
      );
      expect(puzzle.rejectionFor(1, 14, 2, 2, previous: 0), isNull);
    });

    test('jumps are told apart from neighbouring steps', () {
      expect(puzzle.isPortalJump(1, 14), isTrue);
      expect(puzzle.isPortalJump(14, 1), isTrue);
      expect(puzzle.isPortalJump(0, 1), isFalse);
      final adjacent = Puzzle(3, [0, 8], portal: (3, 4));
      expect(adjacent.isPortalJump(3, 4), isFalse);
    });
  });

  group('checkpoints', () {
    test('must be visited in order and the finish comes last', () {
      final puzzle = Puzzle(3, [0, 2, 1, 8]);
      expect(puzzle.rejectionFor(0, 1, 1, 2), MoveRejection.checkpoint);
      expect(puzzle.rejectionFor(0, 3, 1, 2), isNull);
      expect(puzzle.rejectionFor(5, 8, 5, 4), MoveRejection.finish);
      expect(puzzle.rejectionFor(7, 8, 8, 4), isNull);
      expect(puzzle.rejectionFor(8, 7, 9, 5), MoveRejection.finished);
    });

    test('the finish may be entered early only when asked', () {
      final puzzle = Puzzle(3, [0, 8]);
      expect(puzzle.rejectionFor(7, 8, 3, 2), MoveRejection.finish);
      expect(puzzle.rejectionFor(7, 8, 3, 2, allowEarlyFinish: true), isNull);
    });
  });
}
