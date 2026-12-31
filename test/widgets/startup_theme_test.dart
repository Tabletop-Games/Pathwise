import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/attack_clock.dart';
import 'package:pathwise/main.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/views/components/puzzle_board.dart';
import 'package:pathwise/views/fortune_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

void main() {
  testWidgets('the first visible Play tap opens a fully painted board', (
    tester,
  ) async {
    final cache = GameAssetCache.instance;
    final model = AppModel(
      snapshot: {},
      storage: MemoryStorage(),
      loader: (_) async => fixture(),
    );
    await tester.runAsync(() async {
      await cache.preloadBoard();
      await cache.preloadTip(model.equippedTip);
    });
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('Play level 1'));
    await tester.pump();
    expect(model.activeId?.level, 1);
    expect(model.loading, isFalse);
    // The play timer keeps animating the star bar. Inspect the first board
    // frame while it is live instead of waiting for the whole route to settle.
    await tester.pump();
    expect(find.byType(PuzzleBoard), findsOneWidget);
    for (final art in const [
      SemanticAsset.boardStone,
      SemanticAsset.boardGold,
      SemanticAsset.boardIvory,
      SemanticAsset.boardJade,
      SemanticAsset.boardPortal,
      SemanticAsset.boardKey,
      SemanticAsset.boardLock,
      SemanticAsset.boardUnlocked,
      SemanticAsset.mechanicIce,
    ]) {
      expect(cache.imageFor(art.path), isNotNull, reason: art.name);
    }
    expect(cache.imageFor(tipAssetPath(model.equippedTip)), isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('startup can retry an initialization failure', (tester) async {
    var attempts = 0;
    final model = AppModel(snapshot: {}, storage: MemoryStorage());
    await tester.pumpWidget(
      PathwiseStartup(
        theme: PathwiseTheme.field,
        initialize: () async {
          if (++attempts == 1) throw StateError('Unavailable');
          return model;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pathwise couldn’t open'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.byType(PathwiseApp), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('saved palette colors startup until the home screen opens', (
    tester,
  ) async {
    const theme = PathwiseTheme.blackwater;
    final startup = Completer<AppModel>();
    final model = AppModel(
      snapshot: {
        'preferences': {'theme': theme.name},
      },
      storage: MemoryStorage(),
      bootTime: () => (boot: 1, milliseconds: 1000),
    );
    await tester.pumpWidget(
      PathwiseStartup(
        theme: theme,
        clock: AttackClock(),
        initialize: () => startup.future,
      ),
    );
    expect(find.byType(Scaffold), findsNothing);
    startup.complete(model);
    await tester.pumpAndSettle();
    expect(find.byType(PathwiseApp), findsOneWidget);
    expect(model.theme, theme);
    expect(model.fortuneWait, 0);
    expect(find.byType(FortuneView), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
