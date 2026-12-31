import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/progression.dart';
import 'package:pathwise/views/components/reward_actions.dart';
import 'package:pathwise/views/falling_crate.dart';
import 'package:pathwise/views/puzzle_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

class CrateAds extends AdService {
  int attempts = 0;
  @override
  bool readyFor(RewardPlacement placement) => true;

  @override
  Future<bool> watchVideo(
    Future<bool> Function(String) reward, {
    bool Function()? canPresent,
    RewardPlacement placement = RewardPlacement.coins,
    bool waitForReward = false,
  }) async {
    expect(placement, RewardPlacement.crate);
    expect(waitForReward, true);
    attempts++;
    if (attempts == 1) return false;
    if (attempts == 2) return true;
    expect(await reward('verified-crate'), true);
    expect(await reward('verified-crate'), false);
    return true;
  }
}

class _StalledAds extends AdService {
  final pending = Completer<bool>();
  int loads = 0;
  @override
  Future<bool> prepareRewardVideo(
    RewardPlacement placement, {
    required bool Function() canPresent,
  }) {
    loads++;
    return pending.future;
  }
}

void main() {
  testWidgets(
    'a stalled load releases both choices and a rapid double tap pays once',
    (tester) async {
      final model = AppModel(storage: MemoryStorage(), snapshot: {});
      final ads = _StalledAds();
      var claims = 0;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: model),
            ChangeNotifierProvider<AdService>.value(value: ads),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: RewardActions(
                placement: RewardPlacement.coins,
                choice: hintChoice,
                onFree: () async {
                  claims++;
                  return true;
                },
                onEarned: (_) async => fail('no earned callback expected'),
                onClaimed: () {},
              ),
            ),
          ),
        ),
      );
      final video = find.text('Watch ad for 3 hints');
      await tester.tap(video);
      await tester.tap(video);
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(ads.loads, 1);
      expect(find.text('Video not completed. Try again.'), findsOneWidget);
      final free = find.text('Claim 1 hint free');
      await tester.tap(free);
      await tester.tap(free);
      ads.pending.complete(true);
      await tester.pump();
      expect(claims, 1);
      await tester.pumpWidget(const SizedBox());
      model.dispose();
      ads.dispose();
    },
  );

  testWidgets(
    'banner resizing preserves the crate position throughout flight',
    (tester) async {
      final model = AppModel(storage: MemoryStorage(), snapshot: {});
      final height = ValueNotifier(600.0);
      const crate = (
        id: 'fixture/crate',
        reward: (hints: false, free: 10, enhanced: 20),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: model,
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<double>(
                valueListenable: height,
                builder: (_, value, child) =>
                    SizedBox(width: 320, height: value, child: child),
                child: const FallingCrate(crate: crate),
              ),
            ),
          ),
        ),
      );
      final crateButton = find.byTooltip('Catch supply crate');
      for (final nextHeight in [550.0, 600.0, 520.0]) {
        await tester.pump(const Duration(seconds: 1));
        final before = tester.getCenter(crateButton);
        height.value = nextHeight;
        await tester.pump();
        expect(tester.getCenter(crateButton), before);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      height.dispose();
      model.dispose();
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  test('crate odds, cooldown and rolling cap', () {
    expect(
      List.generate(100, crateReward).where((r) => r == hintChoice),
      hasLength(5),
    );
    expect(
      List.generate(100, crateReward).where((r) => r.enhanced == 30).length,
      35,
    );
    expect(
      List.generate(100, crateReward).where((r) => r.enhanced == 45).length,
      25,
    );
    expect(
      List.generate(100, crateReward).where((r) => r.enhanced == 65).length,
      20,
    );
    expect(
      List.generate(100, crateReward).where((r) => r.enhanced == 90).length,
      10,
    );
    expect(
      List.generate(100, crateReward).where((r) => r.enhanced == 125).length,
      5,
    );
    final progress = Progression({});
    expect(progress.considerCrate((boot: 1, milliseconds: 0), () => 0), isNull);
    progress.accrueCrateTime(45000);
    for (var i = 0; i < 8; i++) {
      final now = (boot: 1, milliseconds: 45000 + i * 150000);
      expect(progress.considerCrate(now, () => 0)?.reward.enhanced, 30);
      expect(progress.considerCrate(now, () => 0), isNull);
      progress.accrueCrateTime(150000);
    }
    expect(
      Progression(progress.toJson())
          .considerCrate((boot: 2, milliseconds: 100), () => 0),
      isNull,
    );
  });

  for (final width in [320.0, 390.0, 600.0]) {
    testWidgets(
      'floating layout, input, completion, retry and exactly-once claim at ${width}dp',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final store = MemoryStorage();
        final ads = CrateAds();
        final billing = BillingService(persist: (_) async => true);
        addTearDown(billing.dispose);
        var ms = 100;
        final model = AppModel(
          storage: store,
          snapshot: {},
          loader: (_) async => fixture(),
          bootTime: () => (boot: 1, milliseconds: ms),
        )..setHaptics(false);
        await model.open(const PuzzleId.level(1));
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: model),
              ChangeNotifierProvider<AdService>.value(value: ads),
              ChangeNotifierProvider<BillingService>.value(value: billing),
            ],
            child: const MaterialApp(home: PuzzleView()),
          ),
        );
        model.tap(1);
        await tester.pumpAndSettle();
        final catchCrate = find.byTooltip('Catch supply crate');
        Future<void> drop(int seconds) async {
          ms += seconds * 1000;
          await tester.pump(Duration(seconds: seconds));
          await tester.pump();
        }

        final board = find.byKey(const ValueKey('puzzle-grid'));
        final progress = find.bySemanticsLabel(
          RegExp(r'\d+ of 3 stars available'),
        );
        final boardRect = tester.getRect(board);
        final barRect = tester.getRect(progress);
        expect(barRect.width, closeTo(width == 600 ? 504 : width - 32, .1));
        expect(barRect.center.dx, closeTo(boardRect.center.dx, .1));
        await drop(44);
        expect(catchCrate, findsNothing);
        await drop(1);
        final first = tester.getCenter(catchCrate);
        await tester.pump(const Duration(seconds: 2));
        expect(tester.getCenter(catchCrate).dy, greaterThan(first.dy));
        expect(tester.getRect(catchCrate).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(catchCrate).right, lessThanOrEqualTo(width));
        expect(tester.getRect(board), boardRect);
        expect(tester.getRect(progress), barRect);
        final next =
            boardRect.topLeft +
            Offset(boardRect.width * 5 / 6, boardRect.height / 6);
        expect(tester.getRect(catchCrate).contains(next), false);
        await tester.tapAt(next);
        await tester.pump();
        expect(model.path.last, 2);
        final boardAfterMove = tester.getRect(board);
        final barAfterMove = tester.getRect(progress);
        await tester.pump(const Duration(seconds: 2));
        expect(
          tester.getCenter(catchCrate).dy,
          inInclusiveRange(boardAfterMove.top, boardAfterMove.bottom),
        );
        await tester.pump(const Duration(seconds: 5));
        expect(catchCrate, findsNothing);
        expect(tester.getRect(board), boardAfterMove);
        expect(tester.getRect(progress), barAfterMove);
        expect(model.coinBalance, 50);
        await drop(150);
        await tester.pump(const Duration(seconds: 2));
        await tester.tap(catchCrate);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(model.coinBalance, 50);
        await drop(150);
        final crate = model.fallingCrate!;
        final amount = crate.reward.enhanced;
        final label =
            'Watch ad for $amount ${crate.reward.hints ? 'hints' : 'coins'}';
        await tester.pump(const Duration(seconds: 2));
        final positionBeforeCompletion = tester.getCenter(catchCrate);
        complete(model);
        await tester.pump();
        expect(model.complete, isTrue);
        expect(model.fallingCrate, crate);
        expect(catchCrate, findsOneWidget);
        expect(tester.getCenter(catchCrate), positionBeforeCompletion);
        final beforeClaim = model.coinBalance;
        Future<void> finishDialogAnimation() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
        }

        await tester.tap(catchCrate);
        await finishDialogAnimation();
        expect(find.text(label), findsOneWidget);
        expect(catchCrate, findsNothing);
        for (final feedback in [
          'Video not completed. Try again.',
          'Video not completed. Try again.',
        ]) {
          await tester.tap(find.text(label));
          await finishDialogAnimation();
          expect(find.text(feedback), findsOneWidget);
          expect(model.coinBalance, beforeClaim);
        }
        await tester.tap(find.text(label));
        await finishDialogAnimation();
        expect(find.text(label), findsNothing);
        expect(
          model.transactions
              .singleWhere((entry) => entry.id == crate.id)
              .amount,
          amount,
        );
        expect(model.fallingCrate, isNull);
        expect(
          (await store.load())['progression'].containsKey('crates'),
          false,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        model.dispose();
        ads.dispose();
      },
    );
  }
}
