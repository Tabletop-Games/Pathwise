import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/connectivity_service.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/progression.dart';
import 'package:pathwise/ui/game_components.dart';
import 'package:pathwise/views/progression_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

class _BoostAds extends AdService {
  bool available = false;
  bool earnsReward = false;
  int requests = 0;
  int presentations = 0;

  @override
  bool get enabled => true;

  @override
  bool readyFor(RewardPlacement placement) => available;

  @override
  Future<void> prepare({required bool Function() canPresent}) async {
    requests++;
  }

  @override
  Future<bool> watchVideo(
    Future<bool> Function(String) reward, {
    bool Function()? canPresent,
    RewardPlacement placement = RewardPlacement.coins,
    bool waitForReward = false,
  }) async {
    expect(placement, RewardPlacement.boost);
    if (!available || canPresent?.call() == false) return false;
    presentations++;
    if (earnsReward) await reward('video-$presentations');
    return true;
  }
}

Future<void> _openBoosts(
  WidgetTester tester,
  AppModel model,
  AdService ads,
) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: model),
        ChangeNotifierProvider<AdService>.value(value: ads),
      ],
      child: const MaterialApp(home: ProgressionView(boosts: true)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _listing(Boost boost) =>
    find.byKey(ValueKey('boost-management-${boost.name}'));

Finder _active(Boost boost) =>
    find.byKey(ValueKey('boost-active-${boost.name}'));

Finder _action(Finder row, String label) {
  if (label == 'Buy') {
    final rowKey = row.evaluate().single.widget.key as ValueKey<String>;
    final boostName = rowKey.value.replaceFirst('boost-management-', '');
    return find.descendant(
      of: row,
      matching: find.byKey(ValueKey('boost-buy-$boostName')),
    );
  }
  return find.descendant(
    of: row,
    matching: find.widgetWithText(GameButton, label),
  );
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder.hitTestable(), 140);
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shop shows discounted prices and durations at large text', (
    tester,
  ) async {
    final connectivity = ConnectivityService(probe: () async => false);
    final model = AppModel(
      storage: MemoryStorage(),
      connectivity: connectivity,
      snapshot: {
        'archivedCoins': 28,
        'preferences': {'theme': 'amoledCarbon'},
        'ownedThemes': ['amoledCarbon'],
        'progression': {
          'ranks': {'savings': 6, 'efficiency': 5, 'tuning': 2},
        },
      },
    );
    final ads = AdService();
    await connectivity.retry();
    expect(model.onlineReady, isFalse);
    await _openBoosts(tester, model, ads);
    expect(find.text('Active'), findsNothing);
    expect(find.text('Boost inventory'), findsOneWidget);

    final quickCharge = _listing(Boost.doubleTen);
    expect(
      find.descendant(of: quickCharge, matching: find.text('2× multiplier')),
      findsNothing,
    );
    expect(
      find.descendant(of: quickCharge, matching: find.text('Multiplier')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: quickCharge, matching: find.text('2×')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: quickCharge, matching: find.text('5m 36s')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: quickCharge, matching: find.text('Duration')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: quickCharge, matching: find.text('In reserve')),
      findsOneWidget,
    );
    expect(_action(quickCharge, 'Watch ad'), findsNothing);
    final buy = _action(quickCharge, 'Buy');
    expect(
      tester.widget<Semantics>(buy).properties.label,
      'Buy Quick Charge for 57 coins',
    );
    await _tapVisible(tester, buy);
    expect(find.text('29 short'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(model.coinBalance, 28);
    expect(_listing(Boost.doubleTen), findsOneWidget);
    expect(_action(_listing(Boost.doubleTen), 'Activate'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
    ads.dispose();
    connectivity.dispose();
  });

  testWidgets(
    'offline buying and activating update inventory, restrictions and timer',
    (tester) async {
      var clock = 100;
      final connectivity = ConnectivityService(probe: () async => false);
      final model = AppModel(
        storage: MemoryStorage(),
        connectivity: connectivity,
        bootTime: () => (boot: 1, milliseconds: clock),
        snapshot: {
          'archivedCoins': 70,
          'progressionBoot': 1,
          'progression': {
            'inventory': {'doubleTen': 1},
          },
        },
      );
      final ads = AdService();
      await connectivity.retry();
      expect(model.onlineReady, isFalse);
      await _openBoosts(tester, model, ads);
      expect(find.text('Boost inventory'), findsOneWidget);
      expect(
        find.text('Wait for the active boost to end before starting another'),
        findsNothing,
      );
      final quickCharge = _listing(Boost.doubleTen);
      expect(
        find.descendant(of: quickCharge, matching: find.text('1')),
        findsOneWidget,
      );
      await _tapVisible(tester, _action(_listing(Boost.doubleTen), 'Buy'));
      expect(model.coinBalance, 10);
      await tester.scrollUntilVisible(quickCharge.hitTestable(), -140);
      expect(
        find.descendant(of: quickCharge, matching: find.text('2')),
        findsOneWidget,
      );
      expect(_active(Boost.doubleTen), findsNothing);

      await _tapVisible(tester, _action(quickCharge, 'Activate'));
      expect(
        model.progression.remaining(Boost.doubleTen, model.progressionTime),
        greaterThan(0),
      );
      expect(_active(Boost.doubleTen), findsOneWidget);
      expect(
        find.descendant(
          of: _active(Boost.doubleTen),
          matching: find.text('Quick Charge'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _active(Boost.doubleTen),
          matching: find.text('Active'),
        ),
        findsOneWidget,
      );
      expect(find.text('5 min left'), findsOneWidget);
      expect(
        find.descendant(of: quickCharge, matching: find.text('1')),
        findsOneWidget,
      );
      expect(
        find.text('Wait for the active boost to end before starting another'),
        findsOneWidget,
      );
      expect(_action(quickCharge, 'Activate'), findsNothing);
      clock += const Duration(minutes: 1, seconds: 1).inMilliseconds;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('3m 59s left'), findsOneWidget);
      clock += const Duration(minutes: 3).inMilliseconds;
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('59s left'), findsOneWidget);
      clock += const Duration(seconds: 59).inMilliseconds;
      await tester.pump(const Duration(seconds: 1));
      expect(_active(Boost.doubleTen), findsNothing);
      expect(
        find.text('Wait for the active boost to end before starting another'),
        findsNothing,
      );
      expect(
        tester.widget<GameButton>(_action(quickCharge, 'Activate')).onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
      model.dispose();
      ads.dispose();
      connectivity.dispose();
    },
  );

  testWidgets(
    'videos honor readiness, earned callbacks and daily eligibility',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {},
        today: () => DateTime(2026, 11, 25),
      );
      final ads = _BoostAds();
      await _openBoosts(tester, model, ads);
      final quick = _listing(Boost.doubleTen);
      final power = _listing(Boost.tripleFifteen);
      await tester.scrollUntilVisible(power, 140);
      expect(
        find.descendant(
          of: power,
          matching: find.text('Free video · 0/4 coin videos'),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<GameButton>(_action(power, 'Watch ad')).onPressed,
        isNull,
      );
      Finder watch(Finder row) => _action(row, 'Watch ad');

      await _tapVisible(tester, watch(quick));
      expect(find.text('Video unavailable'), findsOneWidget);
      expect(ads.requests, 1);
      expect(ads.presentations, 0);

      ads.available = true;
      await _tapVisible(tester, watch(quick));
      expect(ads.presentations, 1);

      ads.earnsReward = true;
      for (var video = 0; video < 4; video++) {
        await _tapVisible(tester, watch(quick));
      }
      await tester.scrollUntilVisible(_listing(Boost.doubleTen), -140);
      expect(
        find.descendant(
          of: _listing(Boost.doubleTen),
          matching: find.text('4'),
        ),
        findsOneWidget,
        reason: 'Quick Charge videos are not capped',
      );
      for (var i = 0; i < economy.coinAdMilestone; i++) {
        await model.grantAdBonus('coin-video-$i');
      }
      await tester.pumpAndSettle();
      await _tapVisible(tester, watch(power));
      expect(
        tester.widget<GameButton>(_action(power, 'Daily limit')).onPressed,
        isNull,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
      model.dispose();
      ads.dispose();
    },
  );
}
