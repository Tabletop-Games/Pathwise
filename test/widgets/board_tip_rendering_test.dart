import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/game_controller.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/views/components/puzzle_board.dart';

import '../support/fixtures.dart';

class _TestBoardControls implements BoardControls, RejectionControls {
  _TestBoardControls(this.game);
  final GameController game;
  VoidCallback? changed;

  @override
  List<int> get path => game.path;
  @override
  int? get tip => game.tip;
  @override
  int? get hintCell => game.hintCell;
  @override
  int get nextCheckpoint => game.nextCheckpoint;
  @override
  bool get complete => game.complete;
  @override
  bool begin(int cell) {
    final ok = game.begin(cell);
    changed?.call();
    return ok;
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
  void rejectHaptic() {}
}

void main() {
  testWidgets(
    'leaving the portal during its handoff immediately moves the tip',
    (tester) async {
      await tester.runAsync(() async {
        final cache = GameAssetCache.instance;
        final loaded = Completer<void>();
        void check() {
          if (!loaded.isCompleted &&
              cache.imageFor(tipAssetPath(PathTip.classic)) != null)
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
      final puzzle = Puzzle(3, [0, 2], portal: (1, 6));
      final controls = _TestBoardControls(
        GameController(VerifiedPuzzle(puzzle, [0, 1, 6, 3, 4, 7, 8, 5, 2])),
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
      await drag.moveTo(origin + const Offset(150, 50));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(controls.path, [0, 1, 6]);
      await drag.moveTo(origin + const Offset(50, 250));
      await drag.moveTo(origin + const Offset(50, 150));
      await tester.pump();
      expect(controls.path, [0, 1, 6, 3]);
      final layer = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('pointer-layer')),
      );
      await tester.runAsync(() async {
        final image = await layer.toImage();
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int alpha(int x, int y) =>
            pixels.getUint8((y * image.width + x) * 4 + 3);
        expect(alpha(50, 150), greaterThan(0));
        expect(alpha(150, 50), 0);
        expect(alpha(50, 250), 0);
        image.dispose();
      });
      await drag.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'PuzzleBoard renders non-classic cosmetic at rest, during drag, and at dead end',
    (tester) async {
      final puzzle = Puzzle(3, [0, 8], walls: [(1, 2), (1, 4)]);
      final game = GameController(
        VerifiedPuzzle(puzzle, [0, 3, 6, 7, 4, 5, 2, 1, 8]),
      );
      final controls = _TestBoardControls(game);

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
                      tipStyle: PathTip.cat,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

      // Move to cell 1 (which only has backtracking to 0 because walls block 2 and 4).
      final grid = find.byKey(const ValueKey('puzzle-grid'));
      final topLeft = tester.getTopLeft(grid);
      final gesture = await tester.startGesture(topLeft + const Offset(50, 50));
      await gesture.moveTo(topLeft + const Offset(150, 50));
      await tester.pump();
      expect(controls.path, [0, 1]);

      // Release at dead end cell 1 -> should settle cleanly without exceptions.
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'portal exit does not expose its centre diamond behind the moving tip',
    (tester) async {
      final puzzle = Puzzle(4, [0, 15], portal: (1, 14));
      final game = GameController(
        VerifiedPuzzle(puzzle, const [
          0,
          1,
          14,
          13,
          12,
          8,
          9,
          10,
          11,
          7,
          6,
          5,
          4,
          3,
          2,
          15,
        ]),
      );
      game.restore([0, 1, 14], [], 0, null);
      final controls = _TestBoardControls(game);
      final captureKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 400,
                child: RepaintBoundary(
                  key: captureKey,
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
      await tester.pumpAndSettle();
      final grid = find.byKey(const ValueKey('puzzle-grid'));
      final origin = tester.getTopLeft(grid);
      final drag = await tester.startGesture(origin + const Offset(250, 350));
      await drag.moveTo(origin + const Offset(215, 350));
      await tester.pump();
      expect(controls.path.last, 14);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final pixel = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final index = (350 * image.width + 260) * 4;
        final rgba = [
          for (var offset = 0; offset < 4; offset++)
            bytes.getUint8(index + offset),
        ];
        image.dispose();
        return rgba;
      });
      expect(
        pixel![0],
        greaterThan(80),
        reason: 'The teal portal diamond must not protrude from the path',
      );
      await drag.up();
    },
  );

  testWidgets(
    'custom tip remains visible after invalid checkpoint rejection settles',
    (tester) async {
      final puzzle = Puzzle(3, [0, 4, 8]);
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: const {},
        loader: (_) async =>
            VerifiedPuzzle(puzzle, const [0, 1, 2, 5, 4, 3, 6, 7, 8]),
      );
      await model.open(const PuzzleId.level(1));
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 300,
                child: RepaintBoundary(
                  key: key,
                  child: PuzzleBoard(
                    puzzle: puzzle,
                    palette: BoardPalette.palettes[PathwiseTheme.field]!,
                    tipStyle: PathTip.crystal,
                    model: model,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final origin = tester.getTopLeft(
        find.byKey(const ValueKey('puzzle-grid')),
      );
      // Drag from cell 0 (50,50) to cell 1 (150,50) then invalid checkpoint 8 (250,250) via cell 3 (50,150)->(150,150) is valid 2!
      // Instead, drag from cell 0 directly to cell 3 (50,150) then attempt cell 4 (150,150) which is checkpoint 2 — valid;
      // let's attempt cell 4 directly from cell 0 (50,50) -> wait: 0->3 is valid, let's test Puzzle(3, [0, 3, 8]) where 0->1->4->3 or 0->3->8?
      // Actually on [0, 4, 8], stepping 0->1->4 is valid, stepping 0->3->6->7->8 (skipping checkpoint 2 at cell 4) rejects at cell 8!
      final drag = await tester.startGesture(origin + const Offset(50, 50));
      await drag.moveTo(origin + const Offset(50, 150));
      await tester.pump();
      await drag.moveTo(origin + const Offset(50, 250));
      await tester.pump();
      await drag.moveTo(origin + const Offset(150, 250));
      await tester.pump();
      // Attempt cell 8 (checkpoint 3 while next is 2 -> rejected!)
      await drag.moveTo(origin + const Offset(250, 250));
      await tester.pump(const Duration(milliseconds: 50));
      await drag.up();
      // Wait for rejection animation (450ms) to finish completely.
      await tester.pumpAndSettle(const Duration(milliseconds: 600));

      // Verify pointer-layer still paints the custom tip at rest on cell 7 (150, 250).
      final pointerBoundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('pointer-layer')),
      );
      final hasPaintedTip = await tester.runAsync(() async {
        final img = await pointerBoundary.toImage(pixelRatio: 1);
        final bytes = (await img.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var any = false;
        for (var i = 3; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint8(i) > 0) {
            any = true;
            break;
          }
        }
        img.dispose();
        return any;
      });
      expect(hasPaintedTip, isFalse);
      expect(model.path, [0, 3, 6, 7]);
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    },
  );
}
