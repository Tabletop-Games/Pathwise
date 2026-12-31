import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/game_state_storage.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/user_preferences.dart';

import '../support/fixtures.dart';

final day = DateTime(2026, 11, 22);

AppModel create(MemoryStorage store, [Map<String, dynamic> saved = const {}]) =>
    AppModel(
      storage: store,
      snapshot: saved,
      today: () => day,
      loader: (_) async => fixture(),
    )..setHaptics(false);

AppModel app(
  MemoryStorage store, {
  Map<String, dynamic> data = const {},
  int Function()? now,
}) => AppModel(
  storage: store,
  snapshot: data,
  loader: (_) async => fixture(),
  bootTime: () => (boot: 5, milliseconds: now?.call() ?? 0),
)..setHaptics(false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('paid hints survive reload, deduplicate receipts and allow repeat purchases', () async {
    final store = MemoryStorage();
    final model = create(store);
    addTearDown(model.dispose);
    final balance = model.coinBalance;
    final initial = model.hintsRemaining;
    expect(await model.applyVerifiedProduct('a', 'pathwise_hints_12'), isTrue);
    expect(await model.applyVerifiedProduct('a', 'pathwise_hints_12'), isTrue);
    expect(model.hintsRemaining, initial + 12);
    final restored = create(store, await store.load());
    addTearDown(restored.dispose);
    expect(
      await restored.applyVerifiedProduct('a', 'pathwise_hints_12'),
      isTrue,
    );
    expect(restored.hintsRemaining, initial + 12);
    expect(
      await restored.applyVerifiedProduct('b', 'pathwise_hints_12'),
      isTrue,
    );
    expect(restored.hintsRemaining, initial + 24);
    expect(restored.coinBalance, balance);
  });

  test('failed hint pack save rolls back before Play consumption', () async {
    final store = MemoryStorage();
    final model = create(store);
    addTearDown(model.dispose);
    final before = model.hintsRemaining;
    store.fail = true;
    expect(
      await model.applyVerifiedProduct('receipt', 'pathwise_hints_80'),
      isFalse,
    );
    expect(model.hintsRemaining, before);
    store.fail = false;
    final retry = create(store, await store.load());
    addTearDown(retry.dispose);
    expect(
      await retry.applyVerifiedProduct('receipt', 'pathwise_hints_80'),
      isTrue,
    );
    expect(retry.hintsRemaining, before + 80);
  });

  test('level unlock, achievement and reward are durably idempotent including replay', () async {
    final store = MemoryStorage();
    final model = create(store);
    await model.open(const PuzzleId.level(2));
    expect(model.activeId, isNull);
    await model.open(const PuzzleId.level(1));
    complete(model);
    expect(model.highestUnlocked, 2);
    expect(model.lastReward, 28);
    expect(model.coinBalance, 78);
    expect(model.hasAchievement(Achievement.trailhead), isTrue);
    await model.open(const PuzzleId.level(1), replay: true);
    complete(model);
    expect(model.lastReward, 0);
    expect(model.coinBalance, 78);
    expect(model.levelsSolved, 1);
    await model.flush();
    final restored = create(store, await store.load());
    expect(restored.highestUnlocked, 2);
    expect(restored.coinBalance, 78);
    expect(
      restored.transactions.where((tx) => tx.id == 'achievement/trailhead'),
      hasLength(1),
    );
    model.dispose();
    restored.dispose();
  });

  test('campaign clear does not advance the daily streak', () async {
    final model = create(MemoryStorage());
    await model.open(const PuzzleId.level(1));
    complete(model);
    expect(model.streak.count, 0);
    expect(
      model.transactions.where((tx) => tx.id.startsWith('play-streak/')),
      isEmpty,
    );
    model.dispose();
  });

  test(
    'theme purchase rolls back on save failure and equips on success',
    () async {
      final store = MemoryStorage();
      final model = create(store);
      await model.applyVerifiedPurchase(
        'theme-test',
        coins: 220,
        themes: false,
      );
      final balance = model.coinBalance;
      store.fail = true;
      expect(await model.unlockTheme(PathwiseTheme.forestMint), isFalse);
      expect(model.coinBalance, balance);
      expect(model.ownsTheme(PathwiseTheme.forestMint), isFalse);
      expect(model.theme, PathwiseTheme.field);
      store.fail = false;
      expect(await model.flush(), isTrue);
      final results = await Future.wait([
        model.unlockTheme(PathwiseTheme.forestMint),
        model.unlockTheme(PathwiseTheme.forestMint),
      ]);
      expect(results.where((result) => result), hasLength(1));
      expect(model.theme, PathwiseTheme.forestMint);
      final restored = create(store, await store.load());
      expect(restored.theme, PathwiseTheme.forestMint);
      expect(
        restored.coinBalance,
        balance - economy.themePrice(PathwiseTheme.forestMint),
      );
      model.dispose();
      restored.dispose();
    },
  );

  test(
    'theme and tip purchases serialize and preserve the saved balance',
    () async {
      final store = MemoryStorage();
      final model = create(store, {'archivedCoins': 2000});
      const theme = PathwiseTheme.forestMint;
      const tip = PathTip.crystal;
      final balance = model.coinBalance;
      final results = await Future.wait([
        model.unlockTheme(theme),
        model.buyTip(tip),
      ]);
      expect(results, [true, false]);
      expect(model.ownsTip(tip), isFalse);
      expect(await model.buyTip(tip), isTrue);
      final restored = create(store, await store.load());
      expect(restored.theme, theme);
      expect(restored.equippedTip, tip);
      expect(
        restored.coinBalance,
        balance - economy.themePrice(theme) - tip.price,
      );
      model.dispose();
      restored.dispose();
    },
  );

  test('a saved game restores results, the unfinished route, preferences and play time', () async {
    final store = MemoryStorage();
    final model = create(store, {
      'results': {
        'levels/36': {'milliseconds': 60000, 'hints': 1},
        'daily/2026-11-20': {'milliseconds': 50000, 'hints': 0},
        'daily/2026-11-21': {'milliseconds': 49000, 'hints': 0},
      },
      'preferences': {'theme': 'terracotta', 'haptics': false},
      'attempts': {
        'levels/14': {
          'milliseconds': 3000,
          'hints': 0,
          'path': [0, 1, 2],
          'history': [
            [0],
          ],
          'started': true,
        },
      },
    });
    expect(model.highestUnlocked, 37);
    expect(model.levelsSolved, 1);
    expect(model.theme, PathwiseTheme.terracotta);
    expect(model.ownedThemes, 4);
    expect(model.result(const PuzzleId.level(36))!.milliseconds, 60000);
    expect(model.solved, 3);
    expect(model.playTime.inMilliseconds, 159000);
    await model.open(const PuzzleId.level(14));
    expect(model.path, [0, 1, 2]);
    model.close();
    await model.flush();
    final snapshot = await store.load();
    expect(snapshot['schemaVersion'], GameStateStorage.schemaVersion);
    final restored = create(store, snapshot);
    expect(restored.coinBalance, 0);
    expect(restored.highestUnlocked, 37);
    expect(restored.hasAttempt(const PuzzleId.level(14)), isTrue);
    model.dispose();
    restored.dispose();
  });

  test(
    'verified grant and theme purchase cannot double credit or debit',
    () async {
      final store = MemoryStorage();
      final model = create(store);
      final price = economy.themePrice(PathwiseTheme.forestMint);
      final balance = economy.starterCoins + 220 - price;
      expect(await model.unlockTheme(PathwiseTheme.forestMint), isFalse);
      expect(
        await model.applyVerifiedPurchase('grant-a', coins: 220, themes: false),
        isTrue,
      );
      expect(
        await model.applyVerifiedPurchase('grant-a', coins: 220, themes: false),
        isTrue,
      );
      expect(model.coinsEarned, economy.starterCoins + 220);
      expect(await model.unlockTheme(PathwiseTheme.forestMint), isTrue);
      expect(await model.unlockTheme(PathwiseTheme.forestMint), isFalse);
      expect(model.coinBalance, balance);
      expect(model.coinsSpent, price);
      await model.flush();
      final restored = create(store, await store.load());
      expect(restored.ownsTheme(PathwiseTheme.forestMint), isTrue);
      expect(restored.theme, PathwiseTheme.forestMint);
      expect(restored.coinBalance, balance);
      expect(
        await restored.applyVerifiedPurchase(
          'grant-a',
          coins: 120,
          themes: false,
        ),
        isTrue,
      );
      expect(restored.coinBalance, balance);
      expect(
        await restored.applyVerifiedPurchase(
          'grant-pass',
          coins: 0,
          themes: true,
        ),
        isTrue,
      );
      expect(restored.ownedThemes, PathwiseTheme.values.length);
      expect(restored.hasAchievement(Achievement.collector), isTrue);
      model.dispose();
      restored.dispose();
    },
  );

  test(
    'a lost streak preserves qualifying Daily earnings across a restart',
    () async {
      final store = MemoryStorage();
      final m = create(store, {
        'nativeAchievements': {'eligibleDailies': 20},
      });
      addTearDown(m.dispose);
      expect(m.dailyStreak, 0);
      await m.open(m.daily);
      complete(m);
      expect(m.completionCoins, 12);
      await m.flush();
      final restored = create(store, await store.load());
      addTearDown(restored.dispose);
      final balance = restored.coinBalance;
      expect(restored.qualifyingDailies, greaterThanOrEqualTo(20));
      await restored.open(restored.daily, replay: true);
      complete(restored);
      expect(restored.coinBalance, balance);
    },
  );

  test('reward days survive restart and reject rollback', () async {
    var now = DateTime(2026, 11, 23, 23, 59);
    final store = MemoryStorage();
    AppModel launch(Map<String, dynamic> snapshot) =>
        AppModel(storage: store, snapshot: snapshot, today: () => now);
    var model = launch({});
    expect(await model.grantAdBonus('before-midnight'), true);
    await model.flush();
    model.dispose();
    model = launch(await store.load());
    expect(model.adsToday, 1);
    now = DateTime(2026, 11, 24);
    expect(model.adsToday, 0);
    expect(await model.grantAdBonus('after-midnight'), true);
    now = DateTime(2026, 11, 23);
    expect(await model.grantAdBonus('rollback'), false);
    expect(await model.grantHintAd('rollback-hint'), false);
    model.dispose();
  });

  test(
    'daily streak bonuses and milestones persist once across a seven-day run',
    () async {
      var now = DateTime.utc(2026, 11, 16);
      final store = MemoryStorage();
      final model = AppModel(
        storage: store,
        snapshot: {},
        today: () => now,
        loader: (_) async => fixture(),
      )..setHaptics(false);
      for (var index = 0; index < 7; index++) {
        now = DateTime.utc(2026, 11, 16 + index);
        await model.open(model.daily);
        complete(model);
      }
      expect(model.dailyStreak, 7);
      expect(model.longestStreak, 7);
      expect(model.lastReward, 12 + 45);
      final balance = model.coinBalance;
      await model.open(model.daily, replay: true);
      complete(model);
      expect(model.lastReward, 0);
      expect(model.coinBalance, balance);
      await model.flush();
      final restored = create(store, await store.load());
      expect(restored.longestStreak, 7);
      expect(restored.hasAchievement(Achievement.weeklyRitual), isTrue);
      expect(
        restored.transactions.where(
          (item) => item.id.startsWith('play-streak-week/'),
        ),
        isEmpty,
      );
      model.dispose();
      restored.dispose();
    },
  );

  test(
    'Daily recovery persists partial progress and pays streak tiers once',
    () async {
      var now = DateTime.utc(2026, 11, 23);
      final store = MemoryStorage();
      var model = AppModel(
        storage: store,
        snapshot: {},
        today: () => now,
        loader: (_) async => fixture(),
      )..setHaptics(false);
      for (var day = 23; day <= 24; day++) {
        now = DateTime.utc(2026, 11, day);
        await model.open(model.daily);
        complete(model);
        expect(model.completionCoins, 7);
      }
      now = DateTime.utc(2026, 11, 27);
      model.refreshDate();
      expect(model.dailyRecoveryDate, '2026-11-25');
      await model.open(const PuzzleId.daily('2026-11-25'));
      complete(model);
      expect(model.streak.count, 2);
      expect(model.dailyRecoveryDate, '2026-11-26');
      await model.flush();
      model.dispose();
      model = AppModel(
        storage: store,
        snapshot: await store.load(),
        today: () => now,
        loader: (_) async => fixture(),
      )..setHaptics(false);
      expect(model.dailyRecoveryDate, '2026-11-26');
      await model.open(const PuzzleId.daily('2026-11-26'));
      complete(model);
      expect(model.streak.count, 2);
      await model.open(const PuzzleId.daily('2026-11-27'));
      complete(model);
      expect(model.streak.count, 3);
      expect(model.dailyRecoveryDate, isNull);
      final balance = model.coinBalance;
      await model.open(const PuzzleId.daily('2026-11-27'), replay: true);
      complete(model);
      expect(model.coinBalance, balance);
      expect(model.streak.count, 3);
      now = DateTime.utc(2026, 11, 28);
      await model.open(model.daily);
      complete(model);
      expect(model.completionCoins + model.dailyStreakCoins, 7);
      model.dispose();
    },
  );

  test(
    'purchased freeze protects the next day during an active recovery',
    () async {
      var now = DateTime.utc(2026, 12, 8);
      final store = MemoryStorage();
      final model = AppModel(
        storage: store,
        today: () => now,
        loader: (_) async => fixture(),
        snapshot: {
          'ledger': [
            {
              'id': 'starter',
              'label': 'Welcome coins',
              'amount': 500,
              'at': '2026-12-05T00:00:00.000Z',
            },
          ],
          'playStreak': {
            'count': 3,
            'longest': 3,
            'first': '2026-11-30',
            'lastEarned': '2026-12-05',
            'checkedThrough': '2026-12-05',
          },
        },
      )..setHaptics(false);
      expect(model.dailyRecoveryDate, '2026-12-06');
      expect(await model.buyFreeze(), isTrue);
      expect(model.coinBalance, 350);
      await model.flush();
      model.dispose();
      now = DateTime.utc(2026, 12, 9);
      final restarted = AppModel(
        storage: store,
        snapshot: await store.load(),
        today: () => now,
        loader: (_) async => fixture(),
      )..setHaptics(false);
      expect(restarted.streak.count, 3);
      expect(restarted.streak.freezes, 0);
      expect(restarted.streak.days['2026-12-08'], 'protected');
      expect(restarted.streak.recoveryDeadline, '2026-12-09');
      expect(restarted.dailyRecoveryDate, '2026-12-06');
      await restarted.flush();
      final again = AppModel(
        storage: store,
        snapshot: await store.load(),
        today: () => now,
        loader: (_) async => fixture(),
      )..setHaptics(false);
      expect(again.streak.freezes, 0);
      expect(again.streak.days['2026-12-08'], 'protected');
      restarted.dispose();
      again.dispose();
    },
  );

  test('recovery pays only today and never pays skipped days', () async {
    final store = MemoryStorage();
    final model = AppModel(
      storage: store,
      snapshot: {
        'playStreak': {
          'count': 5,
          'longest': 5,
          'first': '2026-11-20',
          'lastEarned': '2026-11-24',
          'checkedThrough': '2026-11-24',
        },
      },
      today: () => DateTime.utc(2026, 11, 26),
      loader: (_) async => fixture(),
    )..setHaptics(false);
    final before = model.coinBalance;
    await model.open(const PuzzleId.daily('2026-11-25'));
    complete(model);
    expect(model.coinBalance, before);
    expect(model.completionCoins, 0);
    expect(model.lastReward, 0);
    expect(model.dailyStreakCoins, 0);
    expect(model.streak.count, 5);
    await model.open(const PuzzleId.daily('2026-11-26'));
    complete(model);
    expect(model.streak.count, 6);
    expect(model.dailyStreakCoins, 5);
    expect(
      model.transactions.where(
        (tx) => tx.id.startsWith('daily-streak-reward/'),
      ),
      hasLength(1),
    );
    expect(
      model.transactions.where((tx) => tx.id == 'clear/daily/2026-11-25'),
      isEmpty,
    );
    expect(model.completionCoins + model.dailyStreakCoins, 12);
    model.dispose();
  });

  test(
    'resume and replay preserve the global wallet and ad deduplication',
    () async {
      final store = MemoryStorage();
      final model = app(store);
      const id = PuzzleId.level(1);
      await model.open(id);
      model.tap(3);
      model.hint();
      expect(model.correctedByHint, isTrue);
      expect(model.path, [0]);
      model.clear();
      model.hint();
      expect(model.path.length, 3);
      model.clear();
      model.hint();
      expect(model.path.length, 5);
      model.clear();
      expect(model.hintsRemaining, 0);
      expect(model.canHint, isFalse);
      model.hint();
      expect(model.hintCell, isNull);
      await model.open(id);
      expect(model.hintsRemaining, 0);
      final ads = AdService();
      expect(await ads.watchVideo(model.grantHintAd), isFalse);
      expect(model.hintsRemaining, 0);
      expect(await model.grantHintAd('reward-1'), isTrue);
      expect(await model.grantHintAd('reward-1'), isFalse);
      expect(model.hintsRemaining, 1);
      model.hint();
      expect(model.hintsRemaining, 0);
      await model.flush();
      final restored = app(store, data: await store.load());
      await restored.open(id);
      expect(restored.hintsRemaining, 0);
      await restored.open(id, replay: true);
      expect(restored.hintsRemaining, 0);
      expect(await restored.grantHintAd('reward-1'), isFalse);
      ads.dispose();
      model.dispose();
      restored.dispose();
    },
  );

  test(
    'verified Premium grants all permanent entitlements without bonus coins',
    () async {
      final store = MemoryStorage();
      final model = app(store);
      await model.applyVerifiedPurchase(
        'one',
        coins: 0,
        themes: false,
        bundle: true,
      );
      await model.applyVerifiedPurchase(
        'retry',
        coins: 0,
        themes: false,
        bundle: true,
      );
      expect(
        model.hasThemePass &&
            model.hasPathTipPass &&
            model.adFree &&
            model.premium,
        isTrue,
      );
      expect(model.coinBalance, 50 + Achievement.collector.coins);
      await model.flush();
      final restored = app(store, data: await store.load());
      expect(
        restored.hasThemePass &&
            restored.hasPathTipPass &&
            restored.adFree &&
            restored.premium,
        isTrue,
      );
      expect(
        restored.transactions.where((tx) => tx.id == 'premium/bonus'),
        isEmpty,
      );
      await restored.open(const PuzzleId.level(1));
      for (var i = 0; i < 3; i++) {
        restored.hint();
        restored.clear();
      }
      expect(await restored.buyHint(), isTrue);
      expect(await restored.grantHintAd('reward-ad-free'), isTrue);
      expect(restored.coinsSpent, economy.hintPrice);
      expect(restored.hintsRemaining, 2);
      model.dispose();
      restored.dispose();
    },
  );
}
