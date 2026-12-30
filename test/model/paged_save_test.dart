import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/cloud/cloud_save_format.dart';
import 'package:pathwise/cloud/cloud_save_provider.dart';
import 'package:pathwise/cloud/cloud_sync_service.dart';
import 'package:pathwise/logic/game_state_storage.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/campaign_history.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/persistence/page_files.dart';
import 'package:pathwise/persistence/save_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fixtures.dart';

const root = 'pathwise-progress-v1';

class _Cloud extends FakeCloudSaves {
  _Cloud() : super(store: MemoryKeyValueStore(), key: 'test');
  final slots = <String, List<int>>{};
  bool offline = false;
  int writes = 0;
  @override
  Future<String?> currentAccount() async => 'player';
  @override
  Future<CloudFetch> fetch(String name) async => CloudFetch(bytes: slots[name]);
  @override
  Future<CloudCommit> commit(
    String name,
    List<int> bytes,
    String description,
  ) async {
    if (offline && name != root) throw const CloudUnavailable();
    slots[name] = bytes;
    writes++;
    return const CloudCommit.committed();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'schema 16 migrates once with rewards, sparse records and long runs intact',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final prefs = SharedPreferencesAsync();
      GameStateStorage storage() =>
          GameStateStorage(prefs, PageFiles('test', directory: dir));
      const key = 'pathwise.debug.save.v1';
      final old = jsonEncode({
        'schemaVersion': 16,
        'highestUnlocked': 40001,
        'hintBalance': 77,
        'journey': {
          'chapterChests': [1, 3],
          'claimedMysteries': [7, 99],
        },
        'ledger': [
          for (int i = 1; i <= 600; i++)
            {
              'id': 'clear/levels/$i',
              'amount': 5,
              'at': '2026-01-01',
              'label': 'Clear',
            },
        ],
        'results': {
          for (int i = 1; i <= 600; i++)
            'levels/$i': {'milliseconds': i, 'stars': i % 4, 'hints': 0},
          'levels/40000': {'milliseconds': 99000000, 'stars': 2, 'hints': 20},
        },
      });
      await prefs.setString(key, old);
      final first = storage();
      final app = AppModel(storage: first, snapshot: await first.load());
      addTearDown(app.dispose);
      expect(await app.flush(), isTrue);
      final second = storage();
      final data = await second.load();
      expect(await prefs.getString("$key.previous16"), old);
      expect(data['schemaVersion'], 17);
      final next = AppModel(storage: second, snapshot: data);
      addTearDown(next.dispose);
      expect(next.coinBalance, 3000);
      expect(next.pendingChapterChests, [1, 3]);
      expect(next.solved, 601);
      expect(next.result(const PuzzleId.level(40000))?.milliseconds, 99000000);
      expect(next.result(const PuzzleId.level(40000))?.hints, 20);
      expect(next.starsFor(const PuzzleId.level(3)), 3);
      expect(next.result(const PuzzleId.level(601)), isNull);
      final wallet = Wallet(
        data['ledger'],
        DateTime.now(),
        archivedCoins: data['archivedCoins'],
      );
      wallet.archive.load(pagesOf(data), data['activePages']);
      expect(
        wallet.add('clear/levels/1', 'duplicate', 5, DateTime.now()),
        isFalse,
      );
      await (dir.listSync().first as File).writeAsBytes([0]);
      final damaged = storage();
      await expectLater(damaged.load(), throwsFormatException);
      expect(damaged.isProtected, isTrue);
    },
  );

  test(
    'ten million clears sync incrementally and recover on a new device',
    () async {
      final history = CampaignHistory();
      final credits = PageTable('credits', 32768);
      for (int i = 1; i <= 10000000; i++) {
        history.set(i, (
          milliseconds: i * 3571 % 180000,
          hints: i % 5,
          unassisted: i % 5 == 0,
        ), i % 4);
        credits.edit(i ~/ 32768)[i % 32768] = 1;
      }
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final cloud = _Cloud();
      var local = history.save(credits);
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final prefs = SharedPreferencesAsync();
      GameStateStorage storage() => GameStateStorage(
        prefs,
        PageFiles('campaign', directory: Directory('${dir.path}/campaign')),
      );
      final store = storage();
      await store.load();
      await store.persist(local, jsonEncode(local));
      final disk = await storage().load();
      expect(digestOf(disk), digestOf(local));
      expect((CampaignHistory()..load(disk)).count, 10000000);
      CloudSyncService device() {
        final service = CloudSyncService(
          backupFiles: PageFiles(
            'backup',
            directory: Directory('${dir.path}/backup'),
          ),
          provider: cloud,
          store: MemoryKeyValueStore(),
          prefix: 'test',
          snapshot: () => local,
          apply: (data) async {
            local = data;
            return true;
          },
          isOnline: () => true,
        );
        addTearDown(service.dispose);
        return service;
      }

      final sender = device();
      await sender.start();
      cloud.offline = true;
      expect(await sender.syncNow(), isFalse);
      expect(cloud.slots, isEmpty);
      cloud.offline = false;
      expect(await sender.syncNow(), isTrue);
      expect(cloud.slots[root]!.length, lessThan(cloudSaveMaxBytes));
      final writes = cloud.writes;
      history.set(10000000, (
        milliseconds: 1234,
        hints: 0,
        unassisted: true,
      ), 3);
      local = history.save(credits);
      expect(await sender.syncNow(), isTrue);
      expect(cloud.writes, writes + 1);
      local = {};
      var receiver = device();
      await receiver.start();
      final first = cloud.slots.keys.first;
      final good = cloud.slots.remove(first)!;
      expect(await receiver.syncNow(), isFalse);
      expect(local, isEmpty);
      receiver = device();
      await receiver.start();
      cloud.slots[first] = [0];
      expect(await receiver.syncNow(), isFalse);
      expect(local, isEmpty);
      receiver = device();
      await receiver.start();
      cloud.slots[first] = good;
      final ok = await receiver.syncNow();
      expect(ok, isTrue, reason: "${receiver.status} ${receiver.message}");
      final restored = CampaignHistory()..load(local);
      // A player who chooses a different cloud save can recover offline.
      local = disk;
      await receiver.restoreFromCloud();
      expect(
        (CampaignHistory()..load(local)).get(10000000)?.milliseconds,
        1234,
      );
      cloud.slots.clear();
      await receiver.restoreBackup();
      expect(digestOf(local), digestOf(disk));
      expect(restored.count, 10000000);
      expect(restored.elapsed, history.elapsed);
      expect(restored.ratings, history.ratings);
      expect(restored.unassisted, history.unassisted);
      for (final i in [1, 32768, 32769, 5000000, 9999999, 10000000]) {
        expect(restored.get(i), history.get(i));
        expect(restored.stars(i), history.stars(i));
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
