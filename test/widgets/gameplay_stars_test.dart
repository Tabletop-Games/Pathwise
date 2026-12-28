import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/star_rating.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/ui/game_components.dart';
import 'package:pathwise/ui/game_ui.dart';
import 'package:pathwise/views/puzzle_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'campaign scenery follows the active chapter in both directions',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'highestUnlocked': 101, 'onboardingDone': true},
        loader: (_) async => fixture(),
      );
      final ads = AdService();
      final billing = BillingService(persist: (_) async => true);
      addTearDown(model.dispose);
      addTearDown(ads.dispose);
      addTearDown(billing.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: model),
            ChangeNotifierProvider.value(value: ads),
            ChangeNotifierProvider.value(value: billing),
          ],
          child: const MaterialApp(home: PuzzleView()),
        ),
      );
      for (final (level, expected) in [
        (25, BiomeKind.ocean),
        (26, BiomeKind.forest),
        (51, BiomeKind.winter),
        (76, BiomeKind.desert),
        (101, BiomeKind.ocean),
        (26, BiomeKind.forest),
        (25, BiomeKind.ocean),
      ]) {
        await model.open(PuzzleId.level(level));
        await tester.pump();
        expect(
          tester
              .widget<AtmosphericBackdrop>(find.byType(AtmosphericBackdrop))
              .biome,
          expected,
          reason: 'Level $level',
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group(
    'Part F: Star depletion bar, immediate timer, and simplified completion',
    () {
      test(
        'starDepletionProgress maps thresholds piecewise to star positions',
        () {
          const thresholds = StarThresholds(
            threeStarMs: 10000,
            twoStarMs: 20000,
            oneStarMs: 30000,
            multiplier: 1.0,
          );
          expect(starDepletionProgress(0, thresholds), 1.0);
          expect(
            starDepletionProgress(thresholds.threeStarMs, thresholds),
            closeTo(0.84, 1e-6),
          );
          expect(
            starDepletionProgress(thresholds.twoStarMs, thresholds),
            closeTo(0.50, 1e-6),
          );
          expect(
            starDepletionProgress(thresholds.oneStarMs, thresholds),
            closeTo(0.16, 1e-6),
          );
          expect(
            starDepletionProgress(thresholds.oneStarMs + 2000, thresholds),
            0.0,
          );
          expect(
            starDepletionProgress(5000, thresholds),
            greaterThan(starDepletionProgress(15000, thresholds)),
          );
          expect(
            starDepletionProgress(15000, thresholds),
            greaterThan(starDepletionProgress(25000, thresholds)),
          );
        },
      );

      test(
        'timer starts immediately on open when no tutorial is pending',
        () async {
          final app = AppModel(
            storage: MemoryStorage(),
            snapshot: {},
            loader: (_) async => VerifiedPuzzle(Puzzle(3, [0, 2, 4, 8]), [
              0,
              1,
              2,
              5,
              4,
              3,
              6,
              7,
              8,
            ]),
          );
          app.setForeground(true);
          await app.open(PuzzleId.level(1));
          expect(app.loading, isFalse);
          expect(app.elapsed.value.inMilliseconds, lessThan(100));

          await Future<void>.delayed(const Duration(milliseconds: 260));
          expect(app.elapsed.value.inMilliseconds, greaterThanOrEqualTo(200));
          app.dispose();
        },
      );

      testWidgets(
        'PuzzleView shows star depletion bar and simplified completion screen',
        (tester) async {
          const solution = [0, 1, 2, 5, 4, 3, 6, 7, 8];
          await tester.binding.setSurfaceSize(const Size(380, 770));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final app = AppModel(
            storage: MemoryStorage(),
            snapshot: {
              'journey': {'clears': 9},
              'highestUnlocked': 10,
              'onboardingDone': true,
            },
            loader: (_) async =>
                VerifiedPuzzle(Puzzle(3, [0, 2, 4, 8]), solution),
          );
          app.setForeground(true);
          await app.open(PuzzleId.level(10));

          final ads = AdService();
          final billing = BillingService(persist: (_) async => true);

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AppModel>.value(value: app),
                ChangeNotifierProvider<AdService>.value(value: ads),
                ChangeNotifierProvider<BillingService>.value(value: billing),
              ],
              child: MaterialApp(
                theme: ThemeData.light(),
                home: const PuzzleView(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.bySemanticsLabel(RegExp(r'\d+ of 3 stars available')),
            findsOneWidget,
          );
          expect(find.byType(RatingStar), findsNWidgets(3));
          expect(find.byType(LinearProgressIndicator), findsNothing);

          app.begin(solution.first);
          for (final cell in solution.skip(1)) {
            app.step(cell);
          }
          app.end();
          await tester.pump(const Duration(milliseconds: 600));

          expect(find.text('Level complete!'), findsOneWidget);
          expect(find.textContaining('target:'), findsNothing);
          expect(find.textContaining('0 hints'), findsNothing);
          expect(find.textContaining('star bonus'), findsNothing);
          expect(find.text('Next level'), findsOneWidget);
          expect(find.text('Replay'), findsOneWidget);
          expect(_journeyButton(), findsOneWidget);
          final replay = find.widgetWithText(GameButton, 'Replay');
          final journey = _journeyButton();
          final share = find.byTooltip('Share milestone');
          for (final button in [replay, journey]) {
            expect(
              tester.widget<GameButton>(button).variant,
              GameButtonVariant.tertiary,
            );
          }
          expect(tester.getSize(replay), tester.getSize(journey));
          expect(tester.getCenter(replay).dy, tester.getCenter(journey).dy);
          expect(
            tester.getCenter(share).dx,
            tester.getCenter(find.byType(ResultNavigation)).dx,
          );
          expect(tester.getCenter(share).dy, tester.getCenter(replay).dy);

          for (final label in ['Reward details', 'Hide details']) {
            expect(find.text('Skip').hitTestable(), findsOneWidget);
            expect(find.text('Next level').hitTestable(), findsOneWidget);
            expect(find.text('Level complete!').hitTestable(), findsOneWidget);
            await tester.tap(find.text(label));
            await tester.pump();
          }
          await tester.pumpWidget(const SizedBox.shrink());
          app.dispose();
          ads.dispose();
          billing.dispose();
        },
      );
    },
  );
}

Finder _journeyButton() => find.byWidgetPredicate(
  (w) =>
      w is GameButton &&
      (w.label == 'Journey' || w.label == 'Return to Journey'),
);
