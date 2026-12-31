import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/cloud/cloud_save_format.dart';
import 'package:pathwise/logic/connectivity_service.dart';
import 'package:pathwise/logic/game_state_storage.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/native_achievements.dart';
import 'package:pathwise/model/user_preferences.dart';

import '../support/fixtures.dart';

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

  late MemoryStorage store;
  late DateTime now;
  setUp(() {
    store = MemoryStorage();
    now = DateTime.utc(2026, 11, 22);
  });

  Future<AppModel> launch() async => AppModel(
    storage: store,
    snapshot: await store.load(),
    today: () => now,
    loader: (_) async => fixture(),
  )..setHaptics(false);

  test('Daily precision counts one clean solve', () async {
    const day = '2026-11-22';
    final model = await launch();
    await model.open(const PuzzleId.daily(day));
    complete(model);
    expect(model.achievementCounters[AchievementMetric.precision], 1);
    await model.flush();
    model.dispose();
  });

  test('Clear disqualifies Daily precision', () async {
    const day = '2026-11-22';
    final model = await launch();
    addTearDown(model.dispose);
    await model.open(const PuzzleId.daily(day));
    model.begin(0);
    model.step(1);
    model.end();
    model.clear();
    complete(model);
    expect(model.achievementCounters[AchievementMetric.precision], 0);
    await model.flush();
  });

  test(
    'unfinished routes, undo history, hints and appearance survive a restart',
    () async {
      final id = const PuzzleId.level(1);
      final app = await launch();
      app.setTheme(PathwiseTheme.blackwater);
      await app.open(id);
      app.begin(0);
      app.step(1);
      app.step(2);
      app.end();
      app.hint();
      app.close();
      await app.flush();
      app.dispose();

      final restored = await launch();
      expect(restored.theme, PathwiseTheme.blackwater);
      expect(restored.hasAttempt(id), true);
      await restored.open(id);
      expect(restored.path, [0, 1, 2]);
      expect(restored.hintCell, 5);
      expect(restored.hintsUsed, 1);
      restored.undo();
      expect(restored.path, [0]);
      restored.close();
      await restored.flush();
      restored.dispose();
    },
  );

  test(
    'legacy cloud clear survives migration and replay without a second payout',
    () async {
      const day = '2026-11-22';
      const key = 'daily/$day';
      Map<String, dynamic> sync(Map<String, dynamic> data) =>
          CloudEnvelope.decode(
            CloudEnvelope.wrap(data, revision: 3, savedAt: 1234).encode(),
          ).payload;
      AppModel restore(Map<String, dynamic> data) => AppModel(
        storage: store,
        snapshot: sync(data),
        today: () => now,
        loader: (_) async => fixture(),
      );
      final old = await launch();
      final data = old.snapshotMap()..remove('dailyFormat');
      old.dispose();
      data['results'] = {
        key: {'milliseconds': 90000, 'hints': 2},
      };
      data['ledger'] = [
        ...data['ledger'] as List,
        for (final entry in {
          'achievement/dailyHabit': 25,
          'achievement/weeklyRitual': 45,
          'clear/$key': 15,
        }.entries)
          {
            'id': entry.key,
            'amount': entry.value,
            'at': day,
            'label': entry.key,
          },
      ];
      data['rankedDay'] = day;
      data['rankedTime'] = 90000;
      data['playStreak'] = {
        'count': 6,
        'longest': 8,
        'freezes': 2,
        'lastEarned': day,
        'checkedThrough': day,
        'days': {day: 'played'},
      };
      final migrated = restore(data);
      final balance = migrated.coinBalance;
      expect(migrated.best(PlayMode.daily), isNull);
      expect(migrated.rankedDailyTime, 0);
      expect(migrated.dailySolvedToday, isTrue);
      final model = restore(migrated.snapshotMap());
      migrated.dispose();
      expect(model.legacyDaily(model.daily), isTrue);
      await model.open(model.daily, replay: true);
      complete(model);
      await model.flush();
      final saved = await store.load();
      model.dispose();
      expect(saved['legacyDaily'][key]['milliseconds'], 90000);
      final again = restore(saved);
      addTearDown(again.dispose);
      expect(again.best(PlayMode.daily), isNotNull);
      expect(again.dailySolved, 1);
      expect(again.streak.count, 6);
      expect(again.streak.longest, 8);
      expect(again.streak.freezes, 2);
      expect(again.coinBalance, balance);
    },
  );

  test(
    'partial legacy routes reset once and the new Daily resumes offline',
    () async {
      const key = 'daily/2026-11-22';
      final model = AppModel(
        storage: store,
        today: () => now,
        loader: (_) async => fixture(),
        snapshot: {
          'dailyCheckpoints': {
            'daily-checkpoint/2026-11-22/1': {
              'milliseconds': 12000,
              'hints': 1,
            },
          },
          'attempts': {
            key: {
              'path': [999],
            },
            'daily-checkpoint/2026-11-22/2': {},
            'levels/1': {},
          },
        },
      );
      expect(model.snapshotMap()['attempts'].keys, ['levels/1']);
      expect(model.dailySolvedToday, isFalse);
      await model.open(model.daily);
      model.begin(0);
      model.step(1);
      model.end();
      model.close();
      await model.flush();
      model.dispose();
      final again = await launch();
      addTearDown(again.dispose);
      await again.open(again.daily);
      expect(again.path, [0, 1]);
      complete(again);
      expect(again.completionCoins, 7);
      expect(again.streak.count, 1);
      await again.flush();
    },
  );

  test('offline isolate builds the same Daily and pays only once', () async {
    final connectivity = ConnectivityService(probe: () async => false);
    addTearDown(connectivity.dispose);
    await connectivity.check();
    expect(connectivity.state, ConnectivityState.offline);
    final model = AppModel(
      storage: store,
      snapshot: {},
      connectivity: connectivity,
      today: () => DateTime.utc(2026, 11, 25),
    )..setHaptics(false);
    addTearDown(model.dispose);
    final route = generatePuzzle(model.daily.spec).solution;
    for (final replay in [false, true]) {
      await model.open(model.daily, replay: replay);
      expect(model.loadError, isNull);
      model.begin(route.first);
      for (final cell in route.skip(1)) {
        model.step(cell);
      }
      model.end();
      expect(model.complete, isTrue);
      await model.flush();
      expect(model.completionCoins, replay ? 0 : 7);
      expect(model.streak.count, 1);
    }
  });

  test('UTC rollover changes the offline Daily at midnight', () async {
    now = DateTime.parse('2026-11-23T05:29:59+05:30').toLocal();
    final model = await launch();
    addTearDown(model.dispose);
    expect(model.daily.key, 'daily/2026-11-22');
    now = now.add(const Duration(seconds: 1));
    model.refreshDate();
    expect(model.daily.key, 'daily/2026-11-23');
  });

  test('result and daily streak persist once per puzzle', () async {
    final app = await launch();
    final yesterday = app.daily;
    await app.open(yesterday);
    complete(app);
    final finishTime = app.elapsed.value;
    expect(app.complete, true);
    expect(app.solved, 1);
    expect(app.dailyStreak, 1);
    await app.open(app.daily);
    expect(app.complete, true);
    expect(app.solved, 1);
    expect(app.elapsed.value.inMilliseconds, finishTime.inMilliseconds);
    now = DateTime.utc(2026, 11, 23);
    expect(app.daily.key, 'daily/2026-11-23');
    expect(app.dailyStreak, 1);
    await app.open(app.daily);
    complete(app);
    expect(app.dailyStreak, 2);

    await app.flush();
    app.close();
    await app.flush();
    app.dispose();

    final restored = await launch();
    expect(restored.solved, 2);
    expect(restored.unassisted, 2);
    expect(restored.dailyStreak, 2);
    now = DateTime.utc(2026, 11, 25);
    expect(restored.dailyStreak, 0);
    expect(restored.best(PlayMode.daily), isNotNull);
    await restored.flush();
    restored.dispose();
  });

  test(
    'background finalizes the active stroke and failed writes recover',
    () async {
      final app = await launch();
      await app.open(const PuzzleId.level(1));
      app.begin(0);
      app.step(1);
      store.fail = true;
      app.setForeground(false);
      await app.flush();
      expect(app.storageError, true);
      expect(app.canUndo, true);
      final time = app.elapsed.value;
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(app.elapsed.value, time);
      store.fail = false;
      await app.flush();
      expect(app.storageError, false);
      app.dispose();
    },
  );

  test(
    'a stale isolate response cannot overwrite the current puzzle',
    () async {
      final pending = <Completer<VerifiedPuzzle>>[];
      final app = AppModel(
        storage: store,
        snapshot: {'highestUnlocked': 2},
        loader: (_) {
          final completion = Completer<VerifiedPuzzle>();
          pending.add(completion);
          return completion.future;
        },
      );
      final first = app.open(const PuzzleId.level(1));
      final second = app.open(const PuzzleId.level(2));
      pending[1].complete(fixture());
      await second;
      pending[0].complete(VerifiedPuzzle(Puzzle(2, [0, 1]), [0, 2, 3, 1]));
      await first;
      expect(app.activeId!.value, 2);
      expect(app.puzzle!.size, 3);
      app.close();
      await app.flush();
      app.dispose();
    },
  );

  test(
    'a saved game keeps verified ownership, balance and the equipped theme',
    () async {
      final store = MemoryStorage();
      final v2 = app(
        store,
        data: {
          'themePass': true,
          'ownedThemes': ['warmWalnut'],
          'preferences': {'theme': 'warmWalnut'},
          'ledger': [
            {
              'id': 'existing-coin',
              'label': 'Existing coins',
              'amount': 90,
              'at': '2026-11-22T00:00:00Z',
            },
          ],
          'results': {
            'levels/4': {'milliseconds': 1500, 'hints': 2},
          },
        },
      );
      await v2.open(const PuzzleId.level(4), replay: true);
      expect(v2.hintsRemaining, 0);
      expect(v2.hasThemePass, isTrue);
      expect(v2.adFree, isFalse);
      expect(v2.ownedThemes, PathwiseTheme.values.length);
      expect(v2.theme.label, 'Warm Walnut');
      expect(v2.coinBalance, 90);
      await v2.flush();
      expect(
        (await store.load())['schemaVersion'],
        GameStateStorage.schemaVersion,
      );
      v2.dispose();
    },
  );
}
