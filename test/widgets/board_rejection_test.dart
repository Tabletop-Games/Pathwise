import 'dart:async';
import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/game_controller.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/views/components/puzzle_board.dart';

class _Controls implements BoardControls, RejectionControls {
  _Controls(this.game);
  final GameController game;
  int errors = 0;
  VoidCallback? changed;
  @override
  List<int> get path => game.path;
  @override
  int get tip => game.tip;
  @override
  int? get hintCell => game.hintCell;
  @override
  int get nextCheckpoint => game.nextCheckpoint;
  @override
  bool get complete => game.complete;
  @override
  bool begin(int cell) {
    final value = game.begin(cell);
    changed?.call();
    return value;
  }

  @override
  bool canStep(int cell) => game.canStep(cell);
  @override
  void step(int cell) {
    game.step(cell);
    changed?.call();
  }

  @override
  void end() {
    game.end();
    changed?.call();
  }

  @override
  void tap(int cell) {
    if (begin(cell)) end();
  }

  @override
  RejectedMove? rejectionFor(int cell) => game.rejectionFor(cell);
  @override
  void rejectHaptic() => errors++;
}

void main() {
  test('frame and outer tile corners share a center at every cell size', () {
    for (final side in [32.0, 64.0, 115.5]) {
      final inset = 6 + side * (1 - tileExtent) / 2;
      expect(
        boardFrameRadius(side, 6) - inset,
        closeTo(side * tileCorner, 1e-9),
      );
    }
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final cache = GameAssetCache.instance;
    final loaded = Completer<void>();
    final path = tipAssetPath(PathTip.classic);
    void check() {
      if (!loaded.isCompleted && cache.imageFor(path) != null)
        loaded.complete();
    }

    cache.addListener(check);
    try {
      check();
      await loaded.future.timeout(const Duration(seconds: 10));
    } finally {
      cache.removeListener(check);
    }
  });

  testWidgets(
    'invalid drag paints a temporary path without mutating the route',
    (tester) async {
      final puzzle = Puzzle(3, [0, 2, 1, 8]);
      final controls = _Controls(
        GameController(VerifiedPuzzle(puzzle, [0, 3, 6, 7, 4, 5, 2, 1, 8])),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 300,
                child: StatefulBuilder(
                  builder: (context, update) {
                    controls.changed = () => update(() {});
                    return PuzzleBoard(
                      model: controls,
                      puzzle: puzzle,
                      palette: BoardPalette.palettes[PathwiseTheme.field]!,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final grid = find.byKey(const ValueKey('puzzle-grid'));
      final topLeft = tester.getTopLeft(grid);
      final gesture = await tester.startGesture(topLeft + const Offset(50, 50));
      await gesture.moveTo(topLeft + const Offset(150, 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(controls.path, [0]);
      expect(controls.errors, 1);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('rejection-layer')),
      );
      await tester.runAsync(() async {
        final picture = await boundary.toImage();
        final bytes = (await picture.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final offset = (50 * picture.width + 125) * 4;
        expect(bytes.getUint8(offset + 3), greaterThan(200));
        // The tip stops before the checkpoint number.
        expect(bytes.getUint8((50 * picture.width + 150) * 4 + 3), 0);
        picture.dispose();
      });
      await gesture.moveTo(topLeft + const Offset(160, 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(controls.errors, 1);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        expect(bytes.getUint8((50 * image.width + 125) * 4 + 3), 0);
        image.dispose();
      });
      await gesture.moveTo(topLeft + const Offset(50, 50));
      await gesture.moveTo(topLeft + const Offset(50, 150));
      await tester.pump();
      expect(controls.path, [0, 3]);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wall feedback stops at the blocked boundary and rearms on retry',
    (tester) async {
      final puzzle = Puzzle(3, [0, 8], walls: [(0, 1)]);
      final controls = _Controls(
        GameController(VerifiedPuzzle(puzzle, [0, 3, 4, 1, 2, 5, 8, 7, 6])),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 300,
                child: StatefulBuilder(
                  builder: (context, update) {
                    controls.changed = () => update(() {});
                    return PuzzleBoard(
                      model: controls,
                      puzzle: puzzle,
                      palette: BoardPalette.palettes[PathwiseTheme.blackwater]!,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('puzzle-grid')),
      );
      final gesture = await tester.startGesture(origin + const Offset(50, 50));
      await gesture.moveTo(origin + const Offset(90, 50));
      await tester.pump();
      final pointerLayer = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('pointer-layer')),
      );
      await tester.runAsync(() async {
        final image = await pointerLayer.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        // The classic tip follows the finger but stops short of the wall.
        expect(bytes.getUint8((50 * image.width + 70) * 4 + 3), greaterThan(0));
        expect(bytes.getUint8((50 * image.width + 105) * 4 + 3), 0);
        image.dispose();
      });
      await gesture.moveTo(origin + const Offset(150, 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(controls.errors, 1, reason: 'the wall rejection buzzes once');
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('rejection-layer')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        expect(bytes.getUint8((50 * image.width + 125) * 4 + 3), 0);
        image.dispose();
      });
      await gesture.moveTo(origin + const Offset(50, 50));
      await gesture.moveTo(origin + const Offset(150, 50));
      for (var i = 0; i < 100; i++) {
        await gesture.moveTo(origin + const Offset(270, 50));
        await gesture.moveTo(origin + const Offset(97, 50));
        await gesture.moveTo(origin + const Offset(130, 50));
      }
      expect(controls.errors, 2, reason: 'retrying the wall rearms it');
      expect(controls.path, [0]);
      await gesture.up();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'seams resist jitter while fast sweeps and turns stay reversible',
    (tester) async {
      final puzzle = Puzzle(3, [0, 8]);
      final controls = _Controls(
        GameController(VerifiedPuzzle(puzzle, [0, 1, 2, 5, 4, 3, 6, 7, 8])),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 300,
              child: StatefulBuilder(
                builder: (context, update) {
                  controls.changed = () => update(() {});
                  return PuzzleBoard(
                    model: controls,
                    puzzle: puzzle,
                    palette: BoardPalette.palettes[PathwiseTheme.field]!,
                  );
                },
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('puzzle-grid')),
      );
      final drag = await tester.startGesture(origin + const Offset(50, 50));
      final other = await tester.startGesture(origin + const Offset(150, 50));
      await other.moveTo(origin + const Offset(250, 50));
      await other.up();
      expect(controls.path, [0]);
      Future<void> move(double x, double y) =>
          drag.moveTo(origin + Offset(x, y));
      for (var i = 0; i < 100; i++) {
        final jitter = 1.0 + i % 4;
        await move(100 + jitter, 50);
        await move(100 - jitter, 50);
        expect(controls.path, [0]);
        await move(110, 50);
        await move(100 - jitter, 50);
        expect(controls.path, [0, 1]);
        await move(250, 50);
        await move(250, 150);
        await move(50, 150);
        expect(controls.path, [0, 1, 2, 5, 4, 3]);
        await move(250, 150);
        await move(250, 50);
        await move(50, 50);
        expect(controls.path, [0]);
        if (i % 5 == 0) await tester.pump(const Duration(milliseconds: 16));
      }
      expect(controls.errors, 0);
      await move(150, 150);
      expect(controls.path, [
        0,
      ], reason: 'an exact corner must not invent a turn');
      await move(50, 50);
      await move(-30, 50);
      await move(250, 50);
      expect(controls.path, [
        0,
        1,
        2,
      ], reason: 'a fast return through the tip resumes the stroke');
      await move(50, 50);
      await drag.cancel();
      expect(controls.game.isDrawing, isFalse);
      final restart = await tester.startGesture(origin + const Offset(50, 50));
      await restart.moveTo(origin + const Offset(50, 250));
      await restart.up();
      expect(controls.path, [0, 3, 6]);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('dense boards preserve every crossing at mixed input rates', (
    tester,
  ) async {
    const size = 7;
    final snake = [
      for (var row = 0; row < size; row++)
        for (var col = 0; col < size; col++)
          row * size + (row.isEven ? col : size - 1 - col),
    ];
    final puzzle = Puzzle(size, [0, 24, 48]);
    final controls = _Controls(GameController(VerifiedPuzzle(puzzle, snake)));
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 280,
            child: StatefulBuilder(
              builder: (context, update) {
                controls.changed = () => update(() {});
                return PuzzleBoard(
                  model: controls,
                  puzzle: puzzle,
                  palette: BoardPalette.palettes[PathwiseTheme.blackwater]!,
                );
              },
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byKey(const ValueKey('puzzle-grid')));
    final random = Random(3401);
    Offset point(int cell) =>
        origin +
        Offset(
          (cell % size) * 40 + 10 + 20 * random.nextDouble(),
          (cell ~/ size) * 40 + 10 + 20 * random.nextDouble(),
        );
    final drag = await tester.startGesture(point(0));
    var index = 0;
    for (var frame = 0; frame < 480; frame++) {
      // Vary event batching, swipe length and direction independently.
      for (var sample = 0; sample <= frame % 4; sample++) {
        final forward = index == 0 || (index < 47 && random.nextInt(5) < 3);
        final step = forward ? 1 : -1;
        final row = index ~/ size;
        final available = forward ? row * size + 6 - index : index - row * size;
        final count = available == 0 ? 1 : 1 + random.nextInt(available);
        index = (index + step * count).clamp(0, 47);
        await drag.moveTo(point(snake[index]));
        expect(
          controls.path,
          snake.take(index + 1),
          reason: 'frame $frame, sample $sample',
        );
      }
      await tester.pump(
        Duration(milliseconds: const [8, 11, 16, 33][frame % 4]),
      );
    }
    expect(controls.errors, 0);
    await drag.up();
    await tester.pumpAndSettle();
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'mechanic cues clear without changing the route (reduced: $reduced)',
      (tester) async {
        const snake = [0, 1, 2, 5, 4, 3, 6, 7, 8];
        for (final (board, movements, expected, errors) in [
          (VerifiedPuzzle(Puzzle(3, [0, 8]), snake), [1, 2, 9], [0, 1, 2], 0),
          (VerifiedPuzzle(Puzzle(3, [0, 8]), snake), [1, 2, 1], [0, 1], 0),
          (
            VerifiedPuzzle(Puzzle(3, [0, 8]), snake),
            [1, 4, 3, 0],
            [0, 1, 4, 3],
            1,
          ),
          (VerifiedPuzzle(Puzzle(3, [0, 8], ice: 1), snake), [1], [0, 1, 2], 0),
          (
            VerifiedPuzzle(Puzzle(3, [0, 8], ice: 1), snake),
            [3, 4, 1],
            [0, 3, 4],
            1,
          ),
          (
            VerifiedPuzzle(Puzzle(3, [0, 2], portal: (1, 6)), [
              0,
              1,
              6,
              3,
              4,
              7,
              8,
              5,
              2,
            ]),
            [1],
            [0, 1, 6],
            0,
          ),
          (
            VerifiedPuzzle(Puzzle(3, [0, 8], gate: (3, 1)), [
              0,
              3,
              6,
              7,
              4,
              1,
              2,
              5,
              8,
            ]),
            [1],
            [0],
            1,
          ),
          (
            VerifiedPuzzle(Puzzle(3, [0, 8], gate: (3, 1)), [
              0,
              3,
              6,
              7,
              4,
              1,
              2,
              5,
              8,
            ]),
            [3],
            [0, 3],
            0,
          ),
          (VerifiedPuzzle(Puzzle(3, [0, 8]), snake), [2, 5, 3, 6, 8], snake, 0),
        ]) {
          final controls = _Controls(GameController(board));
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: Center(
                  child: SizedBox.square(
                    dimension: 180,
                    child: StatefulBuilder(
                      builder: (context, update) {
                        controls.changed = () => update(() {});
                        return PuzzleBoard(
                          model: controls,
                          puzzle: board.puzzle,
                          palette: BoardPalette.palettes[PathwiseTheme.field]!,
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
          final origin = tester.getTopLeft(
            find.byKey(const ValueKey('puzzle-grid')),
          );
          Offset point(int cell) =>
              origin +
              (cell == 9
                  ? const Offset(204, 30)
                  : Offset(30.0 + 60 * (cell % 3), 30.0 + 60 * (cell ~/ 3)));
          final drag = await tester.startGesture(point(0));
          for (final cell in movements) {
            await drag.moveTo(point(cell));
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 85));
          final layer = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('rejection-layer')),
          );
          Future<bool?> visible() => tester.runAsync(() async {
            final image = await layer.toImage();
            final pixels = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            image.dispose();
            return pixels!.buffer.asUint8List().any((value) => value != 0);
          });
          expect(await visible(), !reduced, reason: 'moves $movements');
          await drag.up();
          await tester.pumpAndSettle();
          expect(await visible(), false);
          expect(controls.path, expected);
          expect(controls.errors, errors);
        }
      },
    );
  }
  const wallCases = [
    (
      name: 'an isolated wall beside a wall blocking the same cell',
      highlighted: [(0, 1)],
      unaffected: [(1, 2)],
    ),
    (
      name: 'a corner and its continuation',
      highlighted: [(0, 1), (1, 5), (2, 6)],
      unaffected: <(int, int)>[],
    ),
    (
      name: 'all arms of a junction',
      highlighted: [(0, 1), (0, 4), (1, 5), (4, 5)],
      unaffected: <(int, int)>[],
    ),
    (
      name: 'a wall group beside a disconnected group',
      highlighted: [(0, 1), (4, 5)],
      unaffected: [(2, 3), (3, 7)],
    ),
  ];

  for (final scenario in wallCases) {
    testWidgets('wall collision highlights ${scenario.name}', (tester) async {
      final walls = [...scenario.highlighted, ...scenario.unaffected];
      final puzzle = Puzzle(4, [1, 15], walls: walls);
      final controls = _Controls(GameController(VerifiedPuzzle(puzzle, [])));
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 320,
              child: PuzzleBoard(
                model: controls,
                puzzle: puzzle,
                palette: BoardPalette.palettes[PathwiseTheme.blackwater]!,
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('puzzle-grid')),
      );
      final board = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('board-layer')),
      );
      Future<List<int>> sampleWalls() async => (await tester.runAsync(() async {
        final image = await board.toImage();
        try {
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final cellSize = image.width ~/ puzzle.size;
          return walls.map((wall) {
            final (a, b) = wall;
            final x = (a % puzzle.size + b % puzzle.size + 1) * cellSize ~/ 2;
            final y = (a ~/ puzzle.size + b ~/ puzzle.size + 1) * cellSize ~/ 2;
            return pixels.getUint32((y * image.width + x) * 4);
          }).toList();
        } finally {
          image.dispose();
        }
      }))!;

      final drag = await tester.startGesture(origin + const Offset(120, 40));
      await tester.pump();
      final normal = await sampleWalls();
      // Approach the stored (0, 1) wall from cell 1.
      await drag.moveTo(origin + const Offset(40, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(controls.errors, 1);
      expect(controls.path, [1]);
      final during = await sampleWalls();
      for (final (index, wall) in walls.indexed) {
        expect(
          during[index],
          scenario.highlighted.contains(wall)
              ? isNot(normal[index])
              : normal[index],
          reason: 'wall $wall',
        );
      }

      await tester.pump(const Duration(milliseconds: 375));
      expect(await sampleWalls(), normal);
      await drag.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('reduced motion suppresses moving path but preserves feedback', (
    tester,
  ) async {
    final puzzle = Puzzle(3, [0, 2, 1, 8]);
    final controls = _Controls(
      GameController(VerifiedPuzzle(puzzle, [0, 3, 6, 7, 4, 5, 2, 1, 8])),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 300,
                child: StatefulBuilder(
                  builder: (context, update) {
                    controls.changed = () => update(() {});
                    return PuzzleBoard(
                      model: controls,
                      puzzle: puzzle,
                      palette: BoardPalette.palettes[PathwiseTheme.field]!,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byKey(const ValueKey('puzzle-grid')));
    final board = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('board-layer')),
    );
    Future<int> sample() async => (await tester.runAsync(() async {
      final image = await board.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final value = bytes.getUint32((80 * image.width + 180) * 4);
      image.dispose();
      return value;
    }))!;
    final original = await sample();
    final gesture = await tester.startGesture(origin + const Offset(50, 50));
    await gesture.moveTo(origin + const Offset(150, 50));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(controls.errors, 1);
    expect(controls.path, [0]);
    expect(await sample(), isNot(original));
    await tester.pump(const Duration(milliseconds: 500));
    expect(await sample(), original);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('rejection-layer')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      expect(bytes.getUint8((50 * image.width + 125) * 4 + 3), 0);
      image.dispose();
    });
    await gesture.up();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'the classic tip follows the finger continuously and settles on release',
    (tester) async {
      final puzzle = Puzzle(3, [0, 2, 4, 8]);
      final controls = _Controls(
        GameController(VerifiedPuzzle(puzzle, [0, 3, 6, 7, 4, 1, 2, 5, 8])),
      );
      final palette = BoardPalette.palettes[PathwiseTheme.field]!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 300,
                child: StatefulBuilder(
                  builder: (context, update) {
                    controls.changed = () => update(() {});
                    return PuzzleBoard(
                      model: controls,
                      puzzle: puzzle,
                      palette: palette,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('puzzle-grid')),
      );
      final drag = await tester.startGesture(origin + const Offset(50, 50));
      await drag.moveTo(origin + const Offset(50, 150));
      await tester.pump();
      expect(controls.path, [0, 3]);
      final layer = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('pointer-layer')),
      );
      Future<List<int>> pixel(int x, int y) async =>
          (await tester.runAsync(() async {
            final image = await layer.toImage();
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final i = (y * image.width + x) * 4;
            final out = [
              bytes.getUint8(i),
              bytes.getUint8(i + 1),
              bytes.getUint8(i + 2),
              bytes.getUint8(i + 3),
            ];
            image.dispose();
            return out;
          }))!;
      // Move the finger part way toward the next cell. The tip must be there
      // before the cell is accepted, not stuck on the cell centre.
      await drag.moveTo(origin + const Offset(50, 185));
      await tester.pump();
      expect(controls.path, [0, 3], reason: 'the route has not changed');
      final tip = await pixel(50, 185);
      expect(tip[3], greaterThan(0), reason: 'something is painted at the tip');
      expect(tip[1], greaterThan(tip[0] + 30));
      expect(
        (await pixel(64, 155))[3],
        0,
        reason: 'the leading segment does not darken the existing route cap',
      );
      expect((await pixel(64, 175))[3], greaterThan(0));
      await drag.moveTo(origin + const Offset(80, 185));
      await tester.pump();
      final sideways = await pixel(80, 185);
      expect(sideways[3], 0, reason: 'the tip stays on its vertical axis');
      await drag.up();
      await tester.pumpAndSettle();
      expect((await pixel(50, 185))[3], 0, reason: 'transient tip is gone');
      expect(controls.path, [0, 3]);
    },
  );

  testWidgets('a hint clears the settling tip from the old route end', (
    tester,
  ) async {
    final puzzle = Puzzle(3, [0, 8]);
    final game = GameController(
      VerifiedPuzzle(puzzle, [0, 3, 6, 7, 4, 1, 2, 5, 8]),
    );
    final controls = _Controls(game);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 300,
            child: StatefulBuilder(
              builder: (context, update) {
                controls.changed = () => update(() {});
                return PuzzleBoard(
                  model: controls,
                  puzzle: puzzle,
                  palette: BoardPalette.palettes[PathwiseTheme.field]!,
                );
              },
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byKey(const ValueKey('puzzle-grid')));
    final drag = await tester.startGesture(origin + const Offset(50, 50));
    await drag.moveTo(origin + const Offset(50, 150));
    await tester.pump();
    await drag.up();
    expect(controls.path, [0, 3]);

    expect(game.hint(segment: 3), isTrue);
    controls.changed!();
    await tester.pump();
    expect(controls.path, [0, 3, 6, 7]);

    final layer = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('pointer-layer')),
    );
    await tester.runAsync(() async {
      final image = await layer.toImage();
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int alphaAt(int x, int y) =>
            bytes.getUint8((y * image.width + x) * 4 + 3);
        expect(alphaAt(150, 250), greaterThan(0));
        expect(alphaAt(100, 200), 0, reason: 'no diagonal through the grid');
      } finally {
        image.dispose();
      }
    });
  });

  testWidgets('rejection moves the tip along the temporary segment', (
    tester,
  ) async {
    final puzzle = Puzzle(3, [0, 2, 4, 8]);
    final game = GameController(
      VerifiedPuzzle(puzzle, [0, 3, 6, 7, 4, 1, 2, 5, 8]),
    );
    game.begin(0);
    game.step(3);
    game.end();
    final controls = _Controls(game);
    final palette = BoardPalette.palettes[PathwiseTheme.field]!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox.square(
              dimension: 300,
              child: StatefulBuilder(
                builder: (context, update) {
                  controls.changed = () => update(() {});
                  return PuzzleBoard(
                    model: controls,
                    puzzle: puzzle,
                    palette: palette,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byKey(const ValueKey('puzzle-grid')));
    final drag = await tester.startGesture(origin + const Offset(50, 150));
    await drag.moveTo(origin + const Offset(150, 150));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    final layer = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('rejection-layer')),
    );
    await tester.runAsync(() async {
      final image = await layer.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final tip = (150 * image.width + 122) * 4;
      final original = (150 * image.width + 50) * 4;
      expect(bytes.getUint8(tip + 3), greaterThan(200));
      expect(bytes.getUint8(tip + 1), greaterThan(bytes.getUint8(tip) + 30));
      expect(
        bytes.getUint8(original),
        closeTo((palette.route.r * 255).round(), 1),
      );
      image.dispose();
    });
    expect(controls.path, [0, 3]);
    expect(controls.nextCheckpoint, 2);
    await drag.up();
  });
}
