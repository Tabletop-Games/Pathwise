import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/main.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

Finder _dailyCard() => find.byKey(const ValueKey('daily-challenge-card'));

Finder _timeAttackCard() => find
    .ancestor(of: find.text('Time Attack'), matching: find.byType(Semantics))
    .first;

Finder _dailyRadiance() => find.descendant(
  of: _dailyCard(),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is CustomPaint &&
        widget.painter.runtimeType.toString() == '_DailyRadiancePainter',
  ),
);

Future<void> _pumpHome(
  WidgetTester tester,
  AppModel model, {
  Size size = const Size(412, 915),
  TextScaler textScaler = TextScaler.noScaling,
  bool disableAnimations = false,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: textScaler,
        disableAnimations: disableAnimations,
      ),
      child: ChangeNotifierProvider.value(
        value: model,
        child: const PathwiseApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Available Daily Challenge card shows highlight, no description',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {},
        today: () => DateTime.utc(2026, 11, 23, 2, 42, 30),
        loader: (_) async => fixture(),
      );
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: _dailyCard(),
          matching: find.text('Daily Challenge'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _dailyCard(), matching: find.text('Play daily')),
        findsOneWidget,
      );
      expect(find.textContaining('One puzzle'), findsNothing);
      expect(find.textContaining('Resets at'), findsNothing);
      expect(find.textContaining('UTC'), findsNothing);
      expect(find.textContaining('In '), findsNothing);
      expect(_dailyRadiance(), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label ==
                  'Daily Challenge. Available today. Play daily',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Completed Daily Challenge card shows live countdown and View result without glow',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'schemaVersion': 4,
          'dailyFormat': 1,
          'results': {
            'daily/2026-11-23': {'milliseconds': 14200, 'hints': 0},
          },
        },
        today: () => DateTime.utc(2026, 11, 23, 2, 42, 30),
        loader: (_) async => fixture(),
      );
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: _dailyCard(),
          matching: find.text('Daily Challenge'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _dailyCard(), matching: find.text('In 21h 17m')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _dailyCard(), matching: find.text('View result')),
        findsOneWidget,
      );
      expect(find.text('Play daily'), findsNothing);
      expect(find.textContaining('One puzzle'), findsNothing);
      expect(find.textContaining('Resets at'), findsNothing);
      expect(find.textContaining('UTC'), findsNothing);
      expect(_dailyRadiance(), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Daily Challenge. Completed. Next challenge In 21h 17m. View result',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Streak count is not used as a proxy for daily completion', (
    tester,
  ) async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'schemaVersion': 4,
        'dailyFormat': 1,
        'playStreak': {
          'count': 12,
          'longest': 12,
          'freezes': 1,
          'lastEarned': '2026-11-22',
          'days': {'2026-11-22': 'played'},
        },
      },
      today: () => DateTime.utc(2026, 11, 23, 10, 0),
      loader: (_) async => fixture(),
    );
    addTearDown(model.dispose);

    await _pumpHome(tester, model);
    await tester.ensureVisible(_dailyCard());
    await tester.pumpAndSettle();

    expect(model.streak.count, 12);
    expect(
      find.descendant(of: _dailyCard(), matching: find.text('Play daily')),
      findsOneWidget,
    );
    expect(_dailyRadiance(), findsOneWidget);
  });

  testWidgets(
    'Unfinished Daily Challenge attempt remains available with highlight',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'schemaVersion': 4,
          'dailyFormat': 1,
          'attempts': {
            'daily/2026-11-23': {
              'path': [0],
              'history': <Object>[],
              'hints': 0,
              'milliseconds': 5000,
              'started': true,
            },
          },
        },
        today: () => DateTime.utc(2026, 11, 23, 10, 0),
        loader: (_) async => fixture(),
      );
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _dailyCard(), matching: find.text('Resume')),
        findsOneWidget,
      );
      expect(find.textContaining('In '), findsNothing);
      expect(_dailyRadiance(), findsOneWidget);
    },
  );

  testWidgets(
    'Countdown ticks at minute boundaries and transitions at UTC midnight',
    (tester) async {
      var now = DateTime.utc(2026, 11, 23, 23, 57, 30);
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'schemaVersion': 4,
          'dailyFormat': 1,
          'results': {
            'daily/2026-11-23': {'milliseconds': 14200, 'hints': 0},
          },
        },
        today: () => now,
        loader: (_) async => fixture(),
      );
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();

      expect(find.text('In 2m'), findsOneWidget);

      now = DateTime.utc(2026, 11, 23, 23, 58, 30);
      await tester.pump(const Duration(seconds: 60));
      expect(find.text('In 1m'), findsOneWidget);

      now = DateTime.utc(2026, 11, 23, 23, 59, 30);
      await tester.pump(const Duration(seconds: 60));
      expect(find.text('In <1m'), findsOneWidget);

      now = DateTime.utc(2026, 11, 24, 0, 0, 1);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _dailyCard(), matching: find.text('Play daily')),
        findsOneWidget,
      );
      expect(_dailyRadiance(), findsOneWidget);
    },
  );

  testWidgets(
    'App resume across UTC midnight transitions completed card to available',
    (tester) async {
      var now = DateTime.utc(2026, 11, 23, 23, 50, 0);
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'schemaVersion': 4,
          'dailyFormat': 1,
          'results': {
            'daily/2026-11-23': {'milliseconds': 14200, 'hints': 0},
          },
        },
        today: () => now,
        loader: (_) async => fixture(),
      );
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();
      expect(find.text('In 10m'), findsOneWidget);

      now = DateTime.utc(2026, 11, 24, 8, 15, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _dailyCard(), matching: find.text('Play daily')),
        findsOneWidget,
      );
      expect(_dailyRadiance(), findsOneWidget);
    },
  );

  testWidgets(
    'Tapping View result opens persisted result without duplicate coins or streak',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'schemaVersion': 4,
          'dailyFormat': 1,
          'archivedCoins': 120,
          'playStreak': {
            'count': 4,
            'longest': 4,
            'freezes': 0,
            'lastEarned': '2026-11-23',
            'days': {'2026-11-23': 'played'},
          },
          'results': {
            'daily/2026-11-23': {'milliseconds': 18500, 'hints': 1},
          },
        },
        today: () => DateTime.utc(2026, 11, 23, 12, 0),
        loader: (_) async => fixture(),
      );
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();

      final coinsBefore = model.coinBalance;
      final streakBefore = model.streak.count;

      await tester.tap(find.text('View result'));
      await tester.pumpAndSettle();

      expect(find.text('4-day streak'), findsOneWidget);
      expect(find.text('0:18'), findsNWidgets(2));
      expect(find.text('Completion time'), findsOneWidget);
      expect(find.text('Personal best'), findsOneWidget);
      // No ledger entry in this legacy-like snapshot, so coins are not fabricated.
      expect(find.text('Coins earned'), findsNothing);
      expect(find.text('—'), findsNothing);
      expect(model.recentStreakDay, isNull);
      expect(model.coinBalance, coinsBefore);
      expect(model.streak.count, streakBefore);
    },
  );

  testWidgets(
    'View result shows persisted time and original coins, and Replay shows 0 coins',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {},
        today: () => DateTime.utc(2026, 11, 23, 12, 0),
        loader: (_) async => fixture(),
      )..setHaptics(false);
      addTearDown(model.dispose);

      await _pumpHome(tester, model);
      await tester.ensureVisible(_dailyCard());
      await tester.pumpAndSettle();

      // 1. First completion.
      await tester.tap(find.text('Play daily'));
      await tester.pumpAndSettle();
      model.addElapsedForTest(const Duration(seconds: 12));
      final coinsBeforeFirst = model.coinBalance;
      complete(model);
      await tester.pumpAndSettle();
      final earned = model.coinBalance - coinsBeforeFirst;
      expect(earned, greaterThan(0));
      expect(find.text('+$earned'), findsOneWidget);
      expect(find.text('0:12'), findsNWidgets(2));

      // Return to Home via Done.
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // 2. View saved result.
      final coinsBeforeView = model.coinBalance;
      final streakBeforeView = model.streak.count;
      await tester.tap(find.text('View result'));
      await tester.pumpAndSettle();

      expect(find.text('1-day streak'), findsOneWidget);
      expect(find.text('Today’s streak is secured'), findsOneWidget);
      expect(find.text('Completion time'), findsOneWidget);
      expect(find.text('Personal best'), findsOneWidget);
      expect(find.text('0:12'), findsNWidgets(2));
      expect(find.text('Coins earned'), findsOneWidget);
      expect(find.text('+$earned'), findsOneWidget);
      expect(find.text('—'), findsNothing);
      expect(find.text('New personal best!'), findsNothing);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Share result'), findsOneWidget);
      expect(find.text('Replay'), findsOneWidget);
      expect(model.recentStreakDay, isNull);
      expect(model.coinBalance, coinsBeforeView);
      expect(model.streak.count, streakBeforeView);

      // 3. Replay completion awards 0 coins and does not advance streak.
      await tester.tap(find.text('Replay'));
      await tester.pumpAndSettle();
      model.addElapsedForTest(const Duration(seconds: 25));
      complete(model);
      await tester.pumpAndSettle();

      expect(find.text('0:25'), findsOneWidget);
      expect(find.text('0:12'), findsOneWidget);
      expect(find.text('Coins earned'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(model.coinBalance, coinsBeforeView);
      expect(model.streak.count, streakBeforeView);
    },
  );

  testWidgets(
    'Card dimensions and alignment stay consistent across states and themes',
    (tester) async {
      for (final theme in [PathwiseTheme.field, PathwiseTheme.blackwater]) {
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {
            'schemaVersion': 4,
            'dailyFormat': 1,
            'unlockedThemes': ['field', 'blackwater'],
            'theme': theme.name,
          },
          today: () => DateTime.utc(2026, 11, 23, 2, 42, 30),
          loader: (_) async => fixture(),
        );

        await _pumpHome(tester, model, size: const Size(600, 915));
        await tester.ensureVisible(_dailyCard());
        await tester.pumpAndSettle();

        final availableDailyRect = tester.getRect(_dailyCard());
        final availableAttackRect = tester.getRect(_timeAttackCard());
        expect(
          availableDailyRect.height,
          closeTo(availableAttackRect.height, 0.01),
        );

        final dailyTitleY = tester.getTopLeft(find.text('Daily Challenge')).dy;
        final attackTitleY = tester.getTopLeft(find.text('Time Attack')).dy;
        expect(dailyTitleY, closeTo(attackTitleY, 0.01));

        final dailyActionY = tester.getBottomLeft(find.text('Play daily')).dy;
        final attackActionY = tester.getBottomLeft(find.text('Start')).dy;
        expect(dailyActionY, closeTo(attackActionY, 0.01));

        // Complete today's challenge and verify height does not shift.
        await model.open(model.daily);
        complete(model);
        model.close();
        await tester.pumpAndSettle();

        final completedDailyRect = tester.getRect(_dailyCard());
        expect(
          completedDailyRect.height,
          closeTo(availableDailyRect.height, 0.01),
        );
        expect(
          tester.getBottomLeft(find.text('View result')).dy,
          closeTo(attackActionY, 0.01),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        model.dispose();
      }
    },
  );

  testWidgets(
    'Narrow viewports, large text, and reduced motion render cleanly',
    (tester) async {
      for (final (size, scale, reduced) in const [
        (Size(320, 700), TextScaler.noScaling, false),
        (Size(280, 700), TextScaler.noScaling, false),
        (Size(360, 800), TextScaler.linear(1.5), true),
        (Size(360, 800), TextScaler.linear(2.0), true),
      ]) {
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {},
          today: () => DateTime.utc(2026, 11, 23, 2, 42, 30),
          loader: (_) async => fixture(),
        );

        await _pumpHome(
          tester,
          model,
          size: size,
          textScaler: scale,
          disableAnimations: reduced,
        );
        await tester.ensureVisible(_dailyCard());
        await tester.pumpAndSettle();

        expect(find.text('Daily Challenge'), findsOneWidget);
        expect(find.text('Play daily'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        model.dispose();
      }
    },
  );
}
