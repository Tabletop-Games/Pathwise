import 'package:flutter_test/flutter_test.dart';
import 'package:pathwise/cloud/cloud_save_format.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/connectivity_service.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/journey.dart';
import 'package:pathwise/model/progression.dart';
import 'package:pathwise/viewmodels/reward_claim_viewmodel.dart';

import '../support/fixtures.dart';

class _Video extends AdService {
  bool earned = false;
  late Future<bool> Function(String) callback;
  @override
  bool readyFor(RewardPlacement placement) => true;
  @override
  Future<bool> watchVideo(
    Future<bool> Function(String) reward, {
    bool Function()? canPresent,
    RewardPlacement placement = RewardPlacement.coins,
    bool waitForReward = false,
  }) async {
    expect(waitForReward, isTrue);
    callback = reward;
    if (earned) {
      expect(await reward('receipt'), isTrue);
      expect(await reward('second'), isFalse);
    }
    return true;
  }
}

Map<String, dynamic> sync(Map<String, dynamic> data) => CloudEnvelope.decode(
  CloudEnvelope.wrap(data, revision: 1, savedAt: 5).encode(),
).payload;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryStorage store;
  setUp(() => store = MemoryStorage());
  AppModel load(Map<String, dynamic> data, {ConnectivityService? connection}) {
    final model = AppModel(
      storage: store,
      snapshot: data,
      connectivity: connection,
      bootTime: () => (boot: 1, milliseconds: 10),
      loader: (_) async => fixture(),
    );
    addTearDown(model.dispose);
    return model;
  }

  Map<String, dynamic> crateSave({bool hints = false}) => {
    'hintBalance': 4,
    'archivedCoins': 20,
    'progression': {'serial': 4, 'crateWait': 50000},
    'pendingCrate': {
      'id': 'crate/3',
      'hints': hints,
      'free': hints ? 1 : 10,
      'enhanced': hints ? 3 : 45,
    },
  };
  Future<Crate> catchCrate(AppModel m) async {
    await m.open(const PuzzleId.level(1));
    final crate = m.fallingCrate!;
    expect(m.revealCrate(crate), isTrue);
    await m.flush();
    return crate;
  }

  for (final hints in [false, true]) {
    test(
      'offline crate, dismissal, cloud restore and competing payouts (hints=$hints)',
      () async {
        final connection = ConnectivityService(probe: () async => false);
        addTearDown(connection.dispose);
        await connection.check();
        final m = load(crateSave(hints: hints), connection: connection);
        final crate = await catchCrate(m);
        m.dismissCrate(crate);
        m.close();
        await m.flush();
        final pending = sync(await store.load());
        expect(isFreshSave(pending), isFalse);
        final other = load(pending, connection: connection);
        expect(await catchCrate(other), crate);
        final late = other.crateRewardCallback(crate)!;
        expect(
          await Future.wait([
            other.claimFreeCrate(crate),
            other.claimFreeCrate(crate),
            late('late'),
          ]),
          [true, false, false],
        );
        final paid = sync(await store.load());
        expect(paid.containsKey('pendingCrate'), isFalse);
        expect(economyDigest(paid), isNot(economyDigest(pending)));
        final base = CloudBase(
          revision: 1,
          economy: economyDigest(pending),
          payloadDigest: digestOf(pending),
          account: 'player',
        );
        final remote = CloudEnvelope.wrap(paid, revision: 2, savedAt: 6);
        final apply =
            planSync(base: base, local: pending, remote: remote) as PlanApply;
        expect(apply.upload, isFalse);
        final restored = load(apply.payload);
        // A second offline device watched the video before learning of the
        // free claim. Resolve whole histories, never add their two payouts.
        final offline = load(pending);
        expect(await catchCrate(offline), crate);
        expect(
          await offline.crateRewardCallback(crate)!('second-device'),
          isTrue,
        );
        expect(
          planSync(base: base, local: await store.load(), remote: remote),
          isA<PlanAskUser>(),
        );
        expect(restored.coinBalance, hints ? 20 : 30);
        expect(restored.hintsRemaining, hints ? 5 : 4);
        expect(restored.crateRewardCallback(crate), isNull);
        expect(await restored.claimFreeCrate(crate), isFalse);
      },
    );
    for (final video in [false, true]) {
      test(
        'mystery fixed across skip, restart and paid cloud restore (hints=$hints, video=$video)',
        () async {
          final item = hints ? 'hints/3' : 'coins/90';
          final m = load({
            'journey': {'clears': 9, 'upcoming': item},
            'hintBalance': 3,
          });
          await clear(m, 1);
          final original = m.latestDiscovery!;
          expect(original.item, item);
          m.skipLatestDiscovery();
          await m.flush();
          final other = load(sync(await store.load()));
          await other.open(const PuzzleId.level(1));
          final offer = other.latestDiscovery!;
          expect(offer.item, item);
          final coins = other.coinBalance;
          final before = other.hintsRemaining;
          expect(
            await other.claimFreeMystery(const Discovery(1, 'coins/150')),
            isFalse,
          );
          final callback = other.mysteryRewardCallback(offer)!;
          expect(await callback(''), isFalse);
          expect(
            await (video ? callback('sdk') : other.claimFreeMystery(offer)),
            isTrue,
          );
          expect(await callback('duplicate'), isFalse);
          expect(await other.claimFreeMystery(offer), isFalse);
          final restored = load(sync(await store.load()));
          expect(
            restored.coinBalance,
            coins +
                (hints
                    ? 0
                    : video
                    ? 90
                    : 10),
          );
          expect(
            restored.hintsRemaining,
            before + (hints ? (video ? 3 : 1) : 0),
          );
          expect(restored.mysteryRewardCallback(offer), isNull);
        },
      );
    }
  }
  for (final entitlement in ['removeAds', 'premiumAllAccess']) {
    test(
      '$entitlement permits a voluntary ad and rejects callbacks after cancellation',
      () async {
        final m = load({...crateSave(hints: true), entitlement: true});
        expect(m.adFree, isTrue);
        final crate = await catchCrate(m);
        final ad = _Video();
        addTearDown(ad.dispose);
        Future<bool> watch() => claimWithVideo(
          ad,
          RewardPlacement.crate,
          m.crateRewardCallback(crate)!,
          canPresent: () => true,
        );
        expect(await watch(), isFalse);
        expect(await ad.callback('late'), isFalse);
        expect(m.hintsRemaining, 4);
        ad.earned = true;
        expect(await watch(), isTrue);
        expect(m.hintsRemaining, 7);
        expect(await m.claimFreeCrate(crate), isFalse);
        expect(load(sync(await store.load())).adFree, isTrue);
      },
    );
  }
  test(
    'failed legendary save rolls back ledger, counters, receipt and claim',
    () async {
      final m = load({
        'progression': {
          'ranks': {'mastery': 1},
        },
        'pendingCrate': {
          'id': 'crate/7',
          'hints': false,
          'free': 10,
          'enhanced': 125,
        },
      });
      final crate = await catchCrate(m);
      final earned = m.crateRewardCallback(crate)!;
      store.fail = true;
      expect(await earned('sdk'), isFalse);
      expect(m.coinBalance, 0);
      expect(m.progression.legendary, 0);
      expect(m.activity.counts, isEmpty);
      expect(m.fallingCrate, crate);
      store.fail = false;
      await m.flush();
      expect(await earned('sdk'), isTrue);
      expect(
        m.coinBalance,
        125 +
            Achievement.legendaryCrate.coins +
            m.progression.effect(Research.mastery),
      );
      expect(m.progression.legendary, 1);
    },
  );
  test('prior mystery claim markers override stale unclaimed offers', () async {
    final m = load({
      'journey': {
        'clears': 10,
        'pending': {'1': 'coins/35'},
        'claimedMysteries': [1],
      },
    });
    const offer = Discovery(1, 'coins/35');
    expect(m.mysteryRewardCallback(offer), isNull);
    expect(await m.claimFreeMystery(offer), isFalse);
  });
  test('failed mystery write can retry exactly once', () async {
    final m = load({
      'journey': {
        'clears': 10,
        'pending': {'1': 'hints/3'},
      },
    });
    await m.open(const PuzzleId.level(1));
    await m.flush();
    final offer = m.latestDiscovery!;
    store.fail = true;
    expect(await m.claimFreeMystery(offer), isFalse);
    expect(m.hintsRemaining, 0);
    store.fail = false;
    await m.flush();
    expect(await m.claimFreeMystery(offer), isTrue);
    expect(m.hintsRemaining, 1);
  });
  test(
    'crate rolls match on devices with the same pre-drop save and Research',
    () async {
      final input = <String, dynamic>{
        'progression': {
          'serial': 14,
          'crateWait': 0,
          'ranks': {'hunter': 4, 'scout': 2, 'collector': 3},
        },
      };
      final a = load(input);
      final b = load(sync(input));
      final offer = await catchCrate(a);
      expect(await catchCrate(b), offer);
      expect(a.progression.crateWait, 134000);
      expect(a.progression.crateFlightTime, const Duration(seconds: 11));
      final earned = a.crateRewardCallback(offer)!;
      a.close();
      expect(await earned('after-close'), isTrue);
      expect(await earned('repeat'), isFalse);
      expect((await store.load()).containsKey('pendingCrate'), isFalse);
    },
  );

  test(
    'one earned receipt cannot pay a second offer or unlock a free boost',
    () async {
      final m = load({
        ...crateSave(),
        'journey': {
          'clears': 20,
          'pending': {'1': 'coins/55', '2': 'boost/doubleTen'},
        },
      });
      final crate = await catchCrate(m);
      expect(await m.crateRewardCallback(crate)!('shared'), isTrue);
      const coins = Discovery(1, 'coins/55');
      const boost = Discovery(2, 'boost/doubleTen');
      expect(await m.mysteryRewardCallback(coins)!('shared'), isFalse);
      expect(await m.claimFreeMystery(coins), isTrue);
      expect(await m.claimFreeMystery(boost), isFalse);
      expect(await m.mysteryRewardCallback(boost)!('other'), isTrue);
      expect(m.progression.inventory['doubleTen'], 1);
      expect(m.coinBalance, 75);
      final restored = load(sync(await store.load()));
      expect(restored.mysteryRewardCallback(coins), isNull);
      expect(restored.mysteryRewardCallback(boost), isNull);
    },
  );

  test('pending mystery survives a failed tenth completion without a phantom reward', () async {
    final m = load({
      'journey': {'clears': 9, 'upcoming': 'hints/3'},
    });
    await m.open(const PuzzleId.level(1));
    store.fail = true;
    complete(m);
    await m.flush();
    expect(m.latestDiscovery, isNull);
    expect(m.snapshotMap()['journey']['pending'], isNull);
    store.fail = false;
    expect(await m.retryCompletionSave(), isTrue);
    expect(m.latestDiscovery?.item, 'hints/3');
    expect((await store.load())['journey']['pending'], {'1': 'hints/3'});
  });
}
