import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/haptic_service.dart';
import 'package:pathwise/logic/level_one.dart';
import 'package:pathwise/logic/sound_service.dart';
import 'package:pathwise/main.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/views/components/puzzle_board.dart';

import '../support/fixtures.dart';
import '../support/practice_feedback.dart';

void main() {
  testWidgets('first launch offers the demo once and Settings replays it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final storage = MemoryStorage();
    final level = const PuzzleId.level(1);
    final demo = find.text('Draw one continuous route');

    Future<PracticeFeedbackModel> launch() async {
      final model = PracticeFeedbackModel(
        storage: storage,
        snapshot: await storage.load(),
      );
      await tester.pumpWidget(
        PathwiseStartup(
          theme: PathwiseTheme.field,
          initialize: () async => model,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pumpAndSettle();
      return model;
    }

    await launch();
    expect(demo, findsOneWidget);
    expect((await storage.load())['levelOneDemoSeen'], isTrue);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(demo, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    final player = await launch();
    expect(demo, findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How to play'));
    await tester.pumpAndSettle();
    expect(demo, findsOneWidget);

    final firstMove = find.text('Start at 1 and drag to the outlined tile.');
    expect(firstMove, findsOneWidget);
    expect(
      tester.widget<PuzzleBoard>(find.byType(PuzzleBoard)).showNextCheckpoint,
      isFalse,
    );
    expect(find.text('Restart demo'), findsOneWidget);
    final board = levelOneBoard;
    final route = board.solution;
    expect(route[1], route.first + board.puzzle.size);
    final grid = tester.getRect(find.byKey(const ValueKey('puzzle-grid')));
    final cellSize = grid.width / board.puzzle.size;
    Offset cell(int tile) =>
        grid.topLeft +
        Offset(
          (tile % board.puzzle.size + 0.5) * cellSize,
          (tile ~/ board.puzzle.size + 0.5) * cellSize,
        );

    final drag = await tester.startGesture(cell(route.first));
    await drag.moveTo(cell(route.first + 1));
    await tester.pump();
    expect(player.rejections, 1);
    await drag.moveTo(cell(route.first));
    await drag.moveTo(cell(route[1]));
    await tester.pump();
    expect(find.text('Keep dragging to the outlined tile.'), findsOneWidget);
    expect(find.text('Restart demo'), findsOneWidget);
    await drag.moveTo(cell(route.first));
    for (final tile in route.skip(1)) {
      await drag.moveTo(cell(tile));
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('Level 1 solved!'), findsOneWidget);
    expect(
      player.events,
      containsAll([
        (HapticEvent.step, SoundEvent.step),
        (HapticEvent.retract, SoundEvent.retract),
        (HapticEvent.checkpoint, SoundEvent.checkpoint),
      ]),
    );
    expect(
      player.events.where((event) => event.$2 == SoundEvent.puzzleComplete),
      [(HapticEvent.puzzleComplete, SoundEvent.puzzleComplete)],
    );

    expect(player.activeId, isNull);
    expect(player.result(level), isNotNull);
    expect(player.highestUnlocked, 2);
    expect(player.levelsSolved, 1);
    expect(player.coinBalance, 77);
    expect(player.hintsRemaining, 3);
    final done = find.text('Done');
    await tester.ensureVisible(done);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Level 1 solved!'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Continue · Level 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('existing saves skip automatic onboarding', () {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {'highestUnlocked': 24},
    );
    addTearDown(model.dispose);
    expect(model.shouldOfferLevelOneDemo, isFalse);
  });
}
