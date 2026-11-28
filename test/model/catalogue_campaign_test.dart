import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/catalogue/download.dart';
import 'package:pathwise/catalogue/pack_store.dart';
import 'package:pathwise/catalogue/repository.dart';
import 'package:pathwise/catalogue/sync.dart';
import 'package:pathwise/logic/engine/fingerprint.dart';
import 'package:pathwise/logic/engine/schedule.dart';
import 'package:pathwise/logic/engine/spec.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_service.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/game_state.dart';

import '../support/catalogue_fixture.dart';
import '../support/fixtures.dart';

/// A generator that must never run for a campaign level.
Future<VerifiedPuzzle> forbidden(PuzzleSpec spec, CancelToken token) async {
  if (spec.id.startsWith('campaign/')) {
    throw StateError('The generator was asked for ${spec.id}');
  }
  return fixture();
}

void main() {
  late FixtureCatalogue catalogueFixture;
  late FakeFetcher net;
  late PackCatalogue catalogue;
  late CatalogueSync sync;
  late MemoryStorage storage;
  var online = true;

  Future<AppModel> launch({bool withSync = true}) async {
    online = true;
    catalogueFixture = FixtureCatalogue.build(packCount: 4);
    net = FakeFetcher();
    catalogueFixture.serve(net);
    final store = DirectoryPackStore(scratch('model'));
    catalogue = PackCatalogue(
      config: catalogueFixture.config,
      store: store,
      assets: assetsOf(catalogueFixture),
    );
    await catalogue.open();
    sync = CatalogueSync(
      catalogue: catalogue,
      downloader: MirrorDownloader(
        fetcher: net,
        config: catalogueFixture.config,
        store: store,
      ),
      prefetchWindow: 5,
      isOnline: () => online,
    );
    storage = MemoryStorage();
    final model = AppModel(
      storage: storage,
      snapshot: {'highestUnlocked': 200},
      catalogue: catalogue,
      catalogueSync: withSync ? sync : null,
      puzzles: PuzzleService(builder: forbidden),
      bootTime: () => (boot: 1, milliseconds: 100),
    );
    addTearDown(model.dispose);
    return model;
  }

  test(
    'an installed level loads from its pack and never from the generator',
    () async {
      final model = await launch();
      await model.open(const PuzzleId.level(7));
      expect(model.loadError, isNull);
      expect(model.levelUnavailable, isNull);
      final expected = (await catalogue.load(7)).puzzle;
      expect(rawBoard(model.puzzle!), rawBoard(expected));
    },
  );

  test('every installed level opens the same board on every launch', () async {
    final model = await launch();
    final seen = <int, String>{};
    for (var level = 1; level <= 20; level++) {
      await model.open(PuzzleId.level(level));
      seen[level] = rawBoard(model.puzzle!);
    }
    final again = await launch();
    for (var level = 1; level <= 20; level++) {
      await again.open(PuzzleId.level(level));
      expect(rawBoard(again.puzzle!), seen[level], reason: 'level $level');
    }
  });

  test(
    'a level in a missing pack says so and never plays another board',
    () async {
      final model = await launch(withSync: false);
      await model.open(const PuzzleId.level(25));
      expect(model.puzzle, isNull);
      expect(model.levelUnavailable, isNotNull);
      expect(
        model.levelUnavailable!.availability,
        LevelAvailability.needsDownload,
      );
      expect(model.loadError, contains('Connect'));
    },
  );

  test(
    'reaching the end of the installed levels downloads the next pack',
    () async {
      final model = await launch();
      await model.open(const PuzzleId.level(16));
      for (var i = 0; i < 100 && sync.busy; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(catalogue.installedThrough, 40);
      // Now the next level is simply there, with no wait.
      await model.open(const PuzzleId.level(25));
      expect(model.levelUnavailable, isNull);
      expect(model.puzzle, isNotNull);
    },
  );

  test('an unavailable level opens by itself when its pack arrives', () async {
    final model = await launch();
    online = false;
    await model.open(const PuzzleId.level(25));
    expect(model.levelUnavailable, isNotNull);
    expect(sync.status.phase, SyncPhase.waiting);
    expect(net.requests, isEmpty);

    online = true;
    await model.retryUnavailable();
    for (var i = 0; i < 100 && model.levelUnavailable != null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(model.levelUnavailable, isNull);
    expect(model.puzzle, isNotNull);
    expect(model.loading, isFalse);
  });

  test(
    'offline, installed levels, Daily and Time Attack keep working',
    () async {
      final model = await launch();
      online = false;
      await model.open(const PuzzleId.level(3));
      expect(model.puzzle, isNotNull);
      // Daily and Time Attack are generated, not read from packs.
      await model.open(PuzzleId.daily('2030-01-02'));
      expect(model.puzzle, isNotNull);
      expect(model.levelUnavailable, isNull);
      await model.open(const PuzzleId.attack('run/1/0'));
      expect(model.puzzle, isNotNull);
    },
  );

  test('a corrupt downloaded pack is never played', () async {
    final model = await launch();
    net.corruptHosts
      ..add('one.example.test')
      ..add('two.example.test');
    await model.open(const PuzzleId.level(18));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await model.open(const PuzzleId.level(25));
    expect(model.puzzle, isNull);
    expect(model.levelUnavailable, isNotNull);
    expect(catalogue.installedThrough, 20);
  });

  test('a locked catalogue refuses every level with its reason', () async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {'highestUnlocked': 50},
      catalogue: const _Locked(),
      puzzles: PuzzleService(builder: forbidden),
      bootTime: () => (boot: 1, milliseconds: 100),
    );
    addTearDown(model.dispose);
    await model.open(const PuzzleId.level(1));
    expect(model.puzzle, isNull);
    expect(model.loadError, 'Not in this build');
  });

  test('finishing a catalogue level records progress under the same key as ever', () async {
    final model = await launch();
    await model.open(const PuzzleId.level(3));
    final board = await catalogue.load(3);
    model.begin(board.solution.first);
    for (var i = 0; i < board.solution.length && !model.complete; i++) {
      model.step(board.solution[model.path.length]);
    }
    expect(model.complete, isTrue);
    model.end();
    await model.flush();
    expect(model.result(const PuzzleId.level(3)), isNotNull);
    expect(model.highestUnlocked, greaterThan(3));

    // A new device restoring that save, with the same catalogue, keeps it.
    final restored = AppModel(
      storage: MemoryStorage(),
      snapshot: jsonDecode(storage.value!) as Map<String, dynamic>,
      catalogue: catalogue,
      puzzles: PuzzleService(builder: forbidden),
      bootTime: () => (boot: 1, milliseconds: 100),
    );
    addTearDown(restored.dispose);
    expect(restored.result(const PuzzleId.level(3)), isNotNull);
    await restored.open(const PuzzleId.level(3), replay: true);
    expect(rawBoard(restored.puzzle!), rawBoard(board.puzzle));
  });

  group('stable campaign identity', () {
    test(
      'a level number alone fixes its spec, on any device and after reinstall',
      () {
        for (final level in [1, 61, 500, 12345, 999999]) {
          final a = campaignSpec(level);
          final b = campaignSpec(level);
          expect(a.key, b.key);
          expect(a.seed, b.seed);
          expect(PuzzleId.level(level).key, 'levels/$level');
        }
      },
    );

    test('progress is keyed by the level, so saves survive a new catalogue version', () async {
      final model = await launch();
      await model.open(const PuzzleId.level(1));
      expect(model.activeId!.key, 'levels/1');
    });
  });
}

final class _Locked implements CampaignCatalogue {
  const _Locked();

  @override
  int get installedThrough => 0;

  @override
  LevelAvailability availability(int level) => LevelAvailability.notPublished;

  @override
  Future<VerifiedPuzzle> load(int level) => Future.error(
    LevelUnavailable(
      level,
      LevelAvailability.notPublished,
      'Not in this build',
    ),
  );
}
