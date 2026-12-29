import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/progression.dart';

import '../support/fixtures.dart';

AppModel model(
  MemoryStorage storage, [
  Map<String, dynamic> saved = const {},
]) =>
    AppModel(storage: storage, snapshot: saved, loader: (_) async => fixture());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'mastery purchase saves a large wallet and rolls back on failure',
    () async {
      final storage = MemoryStorage();
      final app = model(storage, {
        'progression': {
          'ranks': {'magnet': 10},
        },
      });
      addTearDown(app.dispose);
      await app.applyVerifiedPurchase(
        'funds',
        coins: 6000000000,
        themes: false,
      );
      final before = app.coinBalance;
      storage.fail = true;
      expect(await app.research(Research.magnet), false);
      expect(app.coinBalance, before);
      expect(app.progression.rank(Research.magnet), 10);
      storage.fail = false;
      await app.flush();
      expect(await app.research(Research.magnet), true);
      final restored = model(storage, await storage.load());
      addTearDown(restored.dispose);
      expect(restored.coinBalance, before - Research.magnet.price(10));
      expect(restored.progression.effect(Research.magnet), 11);
      expect(await restored.research(Research.magnet), isFalse);
    },
  );
  test(
    'failed progression writes restore coins, ranks and inventory',
    () async {
      final storage = MemoryStorage();
      final app = model(storage);
      addTearDown(app.dispose);
      await app.applyVerifiedPurchase('funds', coins: 500, themes: false);
      final balance = app.coinBalance;
      storage.fail = true;
      expect(await app.research(Research.magnet), isFalse);
      expect(app.progression.rank(Research.magnet), 0);
      expect(app.coinBalance, balance);

      storage.fail = false;
      expect(await app.flush(), isTrue);
      storage.fail = true;
      expect(await app.buyBoost(Boost.doubleTen), isFalse);
      expect(app.progression.inventory, isEmpty);
      expect(app.coinBalance, balance);

      storage.fail = false;
      expect(await app.flush(), isTrue);
      expect(await app.buyBoost(Boost.doubleTen), isTrue);
      storage.fail = true;
      expect(await app.activateBoost(Boost.doubleTen), isFalse);
      expect(app.progression.active, isEmpty);
      expect(app.progression.inventory[Boost.doubleTen.name], 1);
    },
  );
  test('global hints support unlimited ownership and one rewarded receipt per video', () async {
    final storage = MemoryStorage();
    final app = model(storage);
    expect(app.hintsRemaining, 3);
    expect(await app.buyHint(), true);
    expect(await app.buyHint(), false);
    await app.applyVerifiedPurchase('funds', coins: 900, themes: false);
    for (var index = 0; index < 10; index++) {
      expect(await app.buyHint(), true);
    }
    for (var index = 0; index < 5; index++) {
      expect(await app.grantHintAd('hint-$index'), true);
      expect(await app.grantHintAd('hint-$index'), false);
    }
    expect(await app.grantHintAd('sixth'), true);
    expect(await app.grantHintAd('sixth'), false);
    expect(app.hintsRemaining, 20);
    await app.open(const PuzzleId.level(1));
    for (var index = 0; index < 8; index++) {
      app.hint();
      app.clear();
    }
    expect(app.hintsRemaining, 12);
    await app.open(const PuzzleId.level(1), replay: true);
    await app.flush();
    final restored = model(storage, await storage.load());
    expect(restored.hintsRemaining, 12);
    app.dispose();
    restored.dispose();
  });

  test('boost videos, the fourth-ad gate and inventory persist', () async {
    final storage = MemoryStorage();
    final app = model(storage);
    expect(await app.grantBoostAd(Boost.tripleFifteen, 'locked'), false);
    for (var index = 0; index < 4; index++) {
      expect(await app.grantAdBonus('coin-$index'), true);
    }
    expect(await app.grantBoostAd(Boost.tripleFifteen, 'triple'), true);
    expect(await app.grantBoostAd(Boost.tripleFifteen, 'triple-again'), false);
    for (var index = 0; index < 5; index++) {
      expect(await app.grantBoostAd(Boost.doubleTen, 'boost-$index'), true);
      expect(await app.grantBoostAd(Boost.doubleTen, 'boost-$index'), false);
    }
    await app.flush();
    final restored = model(storage, await storage.load());
    expect(restored.progression.inventory[Boost.doubleTen.name], 5);
    expect(restored.progression.inventory[Boost.tripleFifteen.name], 1);
    expect(restored.canEarnBoostAd(Boost.doubleTen), true);
    expect(restored.canEarnBoostAd(Boost.tripleFifteen), false);
    app.dispose();
    restored.dispose();
  });

  test(
    'research debit and boost inventory survive restore without stacking',
    () async {
      final storage = MemoryStorage();
      final app = model(storage);
      expect(await app.research(Research.magnet), true);
      expect(app.progression.effect(Research.magnet), 1);
      await app.applyVerifiedPurchase('test-pack', coins: 500, themes: false);
      expect(await app.buyBoost(Boost.doubleTen), true);
      expect(await app.buyBoost(Boost.tripleFifteen), true);
      expect(await app.activateBoost(Boost.doubleTen), true);
      expect(await app.activateBoost(Boost.tripleFifteen), false);
      await app.flush();
      final restored = model(storage, await storage.load());
      expect(restored.progression.multiplier(restored.progressionTime), 2);
      expect(
        restored.progression.multiplier(restored.progressionTime + 601000),
        1,
      );
      expect(restored.progression.inventory[Boost.tripleFifteen.name], 1);
      app.dispose();
      restored.dispose();
    },
  );

  test(
    'stopping a boost removes its multiplier without refunding inventory',
    () async {
      var now = 1000;
      final storage = MemoryStorage();
      final app = AppModel(
        storage: storage,
        snapshot: {
          'progressionBoot': 7,
          'progression': {
            'inventory': {'doubleTen': 1},
          },
        },
        bootTime: () => (boot: 7, milliseconds: now),
      );
      addTearDown(app.dispose);
      expect(await app.activateBoost(Boost.doubleTen), isTrue);
      expect(app.progression.multiplier(now), 2);
      expect(await app.stopBoost(Boost.doubleTen), isTrue);
      expect(app.progression.multiplier(now), 1);
      expect(app.progression.inventory[Boost.doubleTen.name], 0);
      expect(await app.stopBoost(Boost.doubleTen), isFalse);
      now += const Duration(minutes: 6).inMilliseconds;
    },
  );

  test('advancing the debug day does not age a boost', () async {
    var wall = DateTime(2026, 12, 4, 12);
    final app = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'progression': {
          'inventory': {Boost.doubleTen.name: 1},
        },
      },
      debugTools: true,
      today: () => wall,
    );
    addTearDown(app.dispose);
    expect(await app.activateBoost(Boost.doubleTen), isTrue);
    final duration = app.progression.remaining(
      Boost.doubleTen,
      app.progressionTime,
    );
    app.advanceDebugDay();
    expect(app.todayKey, '2026-12-05');
    expect(
      app.progression.remaining(Boost.doubleTen, app.progressionTime),
      duration,
    );
    wall = wall.add(Duration(milliseconds: duration));
    expect(app.progression.multiplier(app.progressionTime), 1);
  });

  test('invalid persisted boost timestamps are discarded', () {
    final progress = Progression({
      'active': {'doubleTen': 999999999},
      'inventory': {'doubleTen': 1},
    });
    expect(progress.sanitizeActive(1000), isTrue);
    expect(progress.active, isEmpty);
  });
}
