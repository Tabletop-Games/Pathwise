import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/logic/attack_clock.dart';
import 'package:pathwise/main.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/economy.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/journey.dart';
import 'package:pathwise/model/native_achievements.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/ui/game_components.dart';
import 'package:pathwise/ui/game_ui.dart' show ResourcePill;
import 'package:pathwise/ui/path_icon.dart';
import 'package:pathwise/viewmodels/store_viewmodel.dart';
import 'package:pathwise/views/campaign_journey_view.dart';
import 'package:pathwise/views/components/brand_mark.dart';
import 'package:pathwise/views/components/puzzle_board.dart';
import 'package:pathwise/views/fortune_view.dart';
import 'package:pathwise/views/game_navigation.dart';
import 'package:pathwise/views/play_games_view.dart';
import 'package:pathwise/views/store_view.dart';
import 'package:pathwise/views/theme_mastery_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';

Finder _journeyLevel(int level) =>
    find.byKey(ValueKey('journey-level-$level')).hitTestable();

void main() {
  testWidgets(
    'Tab slides follow order and Journey meets the bar above gesture insets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = FakeViewPadding(bottom: 24);
      addTearDown(tester.view.reset);
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'highestUnlocked': 53},
      );
      addTearDown(model.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('wheel-tile'))).dy,
        lessThan(tester.getTopLeft(find.text('Daily Challenge')).dy),
      );
      final cards = [
        'campaign-hero',
        'wheel-tile',
        'home-challenges',
        'chapter-goal',
      ].map((id) => tester.getRect(find.byKey(ValueKey(id)))).toList();
      for (var i = 1; i < cards.length; i++) {
        expect(cards[i].top - cards[i - 1].bottom, closeTo(12, .01));
      }
      final pills = find.byType(ResourcePill);
      expect(pills, findsNWidgets(3));
      expect(
        tester
            .widgetList<Container>(
              find.descendant(of: pills, matching: find.byType(Container)),
            )
            .map((box) => box.decoration)
            .toSet(),
        hasLength(1),
      );
      Future<void> slide(String label, Type destination, bool right) async {
        await tester.tap(find.byKey(ValueKey('nav-$label')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 130));
        final x = tester.getTopLeft(find.byType(destination)).dx;
        expect(x, right ? greaterThan(0) : lessThan(0));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byType(destination)).dx, 0);
      }

      for (var visit = 0; visit < 3; visit++) {
        await slide('Journey', CampaignJourneyView, true);
        await slide('Progress', ProgressHub, true);
        expect(GameAssetCache.instance.journeyImageCount, 0);
        await tester.tap(find.byKey(const ValueKey('nav-Home')));
        await tester.pumpAndSettle();
      }
      await slide('Store', StoreView, true);
      await slide('Journey', CampaignJourneyView, false);
      final list = find.byType(ListView).first;
      final bar = find.byType(GameNavigation);
      expect(tester.getBottomLeft(list).dy, tester.getTopLeft(bar).dy);
      await tester.fling(list, const Offset(0, -450), 4500);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(list).dy, tester.getTopLeft(bar).dy);
      tester.view.physicalSize = const Size(920, 1100);
      await tester.pumpAndSettle();
      expect(tester.getSize(list).width, 920);
      tester.view.displayFeatures = const [
        ui.DisplayFeature(
          bounds: Rect.fromLTWH(450, 0, 20, 1100),
          type: ui.DisplayFeatureType.hinge,
          state: ui.DisplayFeatureState.postureFlat,
        ),
      ];
      await tester.pumpAndSettle();
      expect(tester.getRect(list).right, 450);
      expect(tester.getRect(bar).right, 450);
      tester.view.resetDisplayFeatures();
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.getSize(list).width, 390);
      await tester.tap(find.byKey(const ValueKey('nav-Home')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      expect(
        tester.getTopLeft(find.byType(CampaignJourneyView)).dx,
        greaterThan(0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CampaignJourneyView), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Theme and tip purchases finish from the full preview with one debit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 870));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'archivedCoins': 1000},
      );
      addTearDown(model.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('nav-Store')));
      for (final (id, price) in [
        ('theme-card-forestMint', economy.themePrice(PathwiseTheme.forestMint)),
        ('tip-card-star', PathTip.star.price),
      ]) {
        if (id.startsWith('tip')) await tap(find.text('Path tips'));
        final card = find.byKey(ValueKey(id));
        await Scrollable.ensureVisible(tester.element(card), alignment: .5);
        await tester.pumpAndSettle();
        final before = model.coinBalance;
        await tap(find.descendant(of: card, matching: find.byType(GameButton)));
        expect(
          find.descendant(
            of: id.startsWith('theme')
                ? find.byType(ThemeMasteryView)
                : find.byType(Dialog),
            matching: find.byType(LevelOneBoardPreview),
          ),
          findsOneWidget,
        );
        expect(model.coinBalance, before);
        await tap(find.text('Buy & equip'));
        expect(find.byType(Dialog), findsNothing);
        expect(model.coinBalance, before - price);
      }
      expect(model.theme, PathwiseTheme.forestMint);
      expect(model.equippedTip, PathTip.star);
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
    },
  );

  testWidgets('Store upgrades the chosen owned theme and tabs return to Home', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    addTearDown(model.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('nav-Store')));
    expect(find.textContaining('Theme mastery'), findsNothing);
    final owned = find.byKey(const ValueKey('theme-card-blackwater'));
    await tester.tap(
      find.descendant(of: owned, matching: find.text('Upgrade')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Blackwater'), findsOneWidget);
    expect(model.theme, PathwiseTheme.field);
    expect(model.coinBalance, 50);
    await tap(find.byKey(const ValueKey('nav-Home')));
    expect(find.byType(StoreView), findsNothing);
    await tap(find.byKey(const ValueKey('nav-Journey')));
    expect(find.byType(CampaignJourneyView), findsOneWidget);
    await tap(find.byKey(const ValueKey('nav-Store')));
    expect(find.byType(BackButton), findsNothing);
    await tester.tap(find.byKey(const ValueKey('nav-Home')));
    await tester.pumpAndSettle();
    expect(find.byType(CampaignJourneyView), findsNothing);
    expect(find.byKey(const ValueKey('store-card')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('contextual coin shortfalls select the smallest covering pack', () {
    expect(recommendedCoinPack(25), 'pathwise_coins_500');
    expect(recommendedCoinPack(501), 'pathwise_coins_1250');
    expect(recommendedCoinPack(1250), 'pathwise_coins_1250');
    expect(recommendedCoinPack(18001), isNull);
    expect(recommendedCoinPack(0), isNull);
  });

  testWidgets('home opens achievements and claims an earned reward', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = journeyModel(MemoryStorage(), {});
    await clear(model, 1);
    model.close();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    final balance = model.coinBalance;
    expect(find.text('Collections'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Achievements'),
      180,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Achievements'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayGamesView), findsOneWidget);
    expect(find.text('First Steps'), findsOneWidget);
    expect(find.byTooltip('Share achievement'), findsNothing);
    final claim = find.text('Claim').first;
    await tester.ensureVisible(claim);
    await tester.tap(claim);
    await tester.pumpAndSettle();
    expect(model.coinBalance, balance + 10);
    expect(find.byTooltip('Share achievement'), findsOneWidget);
    expect(
      model.nativeAchievementRewardClaimed(
        nativeAchievements.firstWhere((item) => item.id == 'firstSteps'),
      ),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('coin balance opens the unified Coins category', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('50'));
    await tester.pumpAndSettle();
    expect(find.text('Store'), findsNWidgets(2));
    expect(find.text('Transaction history'), findsNothing);
    expect(find.text('Purchases aren’t available right now.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('Home advertises free spins and resumes pending prizes', (
    tester,
  ) async {
    await tester.runAsync(
      () => rootBundle.loadString('assets/data/fortune-prizes.json'),
    );
    final store = MemoryStorage();
    AppModel model(Map<String, dynamic> snapshot) => AppModel(
      storage: store,
      snapshot: snapshot,
      bootTime: () => (boot: 1, milliseconds: 500),
    );
    Future<void> launch(AppModel player) async {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: player,
          child: PathwiseApp(clock: AttackClock()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final player = model({});
    await launch(player);
    expect(player.fortuneWait, 0);
    expect(find.byType(FortuneView), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Free spin'),
      180,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Free spin'), findsOneWidget);
    expect(player.coinBalance, 50);
    await tester.pumpWidget(const SizedBox());
    player.dispose();

    final restarted = model({
      'fortune': {
        'boot': 1,
        'at': 500,
        'pending': {'id': 'wheel/free/1/500', 'prize': 'sprout', 'coins': 8},
      },
    });
    await launch(restarted);
    expect(find.byType(FortuneView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    restarted.dispose();

    final coolingDown = model({
      'fortune': {'boot': 1, 'at': 500},
    });
    await launch(coolingDown);
    expect(find.byType(FortuneView), findsNothing);
    await tester.pumpWidget(const SizedBox());
    coolingDown.dispose();
  });

  testWidgets(
    'home pairs challenges below play, pins navigation and reserves the mark for About',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'playStreak': {'count': 1},
          'hintBalance': 3,
        },
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(find.byType(BrandMark), findsNothing);
      expect(find.text('One route through every tile.'), findsNothing);
      final streakChip = find.byKey(const ValueKey('streak-chip'));
      final hintChip = find.byKey(const ValueKey('hint-chip'));
      expect(streakChip, findsOneWidget);
      expect(
        find.descendant(of: streakChip, matching: find.byType(ColorFiltered)),
        findsNothing,
      );
      expect(hintChip, findsOneWidget);
      expect(
        tester.getCenter(hintChip).dx,
        greaterThan(tester.getCenter(streakChip).dx),
      );
      expect(
        find.descendant(of: hintChip, matching: find.text('3')),
        findsOneWidget,
      );
      expect(find.byTooltip('Store'), findsNothing);
      expect(find.text('Themes'), findsNothing);

      final surfaces = tester
          .widgetList<Material>(
            find.ancestor(
              of: find.text('Play level 1'),
              matching: find.byType(Material),
            ),
          )
          .map((m) => m.shape)
          .whereType<RoundedRectangleBorder>()
          .toList();
      double corner(RoundedRectangleBorder shape) =>
          shape.borderRadius.resolve(TextDirection.ltr).bottomLeft.x;
      expect(corner(surfaces[1]), corner(surfaces.first) + 16);

      Offset position(String label) => tester.getCenter(find.text(label));
      expect(
        position('Daily Challenge').dy,
        greaterThan(position('Play level 1').dy),
      );
      expect(
        position('Time Attack').dy,
        closeTo(position('Daily Challenge').dy, 2),
      );
      expect(
        position('Time Attack').dx,
        greaterThan(position('Daily Challenge').dx),
      );
      for (final label in ['Journey', 'Store', 'Progress']) {
        expect(position(label).dy, closeTo(position('Home').dy, 2));
      }
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      for (final label in [
        'Research',
        'Boosts',
        'Achievements',
        'Fortune Wheel',
      ]) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byKey(const ValueKey('nav-Progress')), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      await tester.tap(find.byKey(const ValueKey('nav-Home')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final about = find.byType(AboutListTile);
      await tester.scrollUntilVisible(about, 270);
      await tester.pumpAndSettle();
      await tester.tap(about);
      await tester.pumpAndSettle();
      expect(find.byType(BrandMark), findsOneWidget);
      expect(find.textContaining('by Tabletop Games'), findsOneWidget);
      expect(find.text('View licenses'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'early finish keeps the board in place and offers Undo (reduced motion $reduced)',
      (tester) async {
        await tester.binding.setSurfaceSize(
          reduced ? const Size(320, 640) : const Size(390, 820),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final dispatcher = tester.binding.platformDispatcher;
        dispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
          disableAnimations: reduced,
        );
        addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {},
          loader: (_) async => fixture(),
        )..setHaptics(false);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: model,
            child: const PathwiseApp(),
          ),
        );
        await tester.tap(find.text('Journey'));
        await tester.pumpAndSettle();
        await tester.tap(_journeyLevel(1));
        await tester.pumpAndSettle();
        final undoPosition = tester.getCenter(find.text('Undo'));
        final restartPosition = tester.getCenter(find.text('Restart'));
        final hintPosition = tester.getCenter(find.text('Hint · 3 left'));
        expect(undoPosition.dy, closeTo(restartPosition.dy, 1));
        expect(
          hintPosition.dx,
          inInclusiveRange(undoPosition.dx, restartPosition.dx),
        );
        if (reduced) {
          expect(hintPosition.dy, greaterThan(undoPosition.dy));
        } else {
          expect(hintPosition.dy, closeTo(undoPosition.dy, 1));
        }
        final grid = find.byKey(const ValueKey('puzzle-grid'));
        final before = tester.getRect(grid);
        for (final cell in [1, 2, 5, 4, 7, 8]) {
          model.tap(cell);
          await tester.pump();
        }
        await tester.pump(const Duration(seconds: 1));
        expect(tester.getRect(grid), before);
        expect(find.text('Almost there!'), findsOneWidget);
        expect(
          find.text('Cover the 2 highlighted tiles before reaching 4.'),
          findsOneWidget,
        );
        expect(find.text('Reset board'), findsNothing);
        expect(find.byIcon(Icons.undo_rounded), findsNWidgets(2));
        final undo = find.widgetWithText(GameButton, 'Undo');
        await tester.ensureVisible(undo);
        await tester.tap(undo);
        await tester.pumpAndSettle();
        expect(model.path, [0, 1, 2, 5, 4, 7]);
        expect(find.text('Almost there!'), findsNothing);
        model.tap(8);
        await tester.pump();
        expect(find.text('Almost there!'), findsOneWidget);
        model.tap(4);
        await tester.pump();
        expect(find.text('Almost there!'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await model.flush();
        model.dispose();
      },
    );
  }

  testWidgets('fast drag, reverse drag, Undo, Restart, Hint and completion', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = MemoryStorage();
    final model = AppModel(
      storage: store,
      snapshot: {},
      loader: (_) async => fixture(),
    )..setHaptics(false);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('Journey'));
    await tester.pumpAndSettle();
    await tester.tap(_journeyLevel(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Clear'), findsNothing);
    expect(find.text('Restart'), findsOneWidget);
    final grid = find.byKey(const ValueKey('puzzle-grid'));
    final board = tester.getRect(grid);
    const size = 3;
    Offset center(int cell) =>
        board.topLeft +
        Offset(cell % size + .5, cell ~/ size + .5) * (board.width / size);

    final drag = await tester.startGesture(center(0));
    await drag.moveTo(center(2));
    await tester.pump();
    expect(model.path, [0, 1, 2]);

    await drag.moveTo(center(1));
    await tester.pump();
    expect(model.path, [0, 1]);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byIcon(Icons.undo_rounded), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(model.path, [0]);

    await tester.tap(find.text('Hint · 3 left'));
    await tester.pumpAndSettle();
    expect(model.hintCell, 1);
    expect(find.text('Move right'), findsOneWidget);
    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(find.text('Restart puzzle?'), findsOneWidget);
    await tester.tap(find.text('Keep playing'));
    await tester.pumpAndSettle();
    expect(model.hintCell, 1);
    expect(model.hintsRemaining, 2);
    await tester.tapAt(center(1));
    await tester.pumpAndSettle();
    model.addElapsedForTest(const Duration(seconds: 30));
    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restart').last);
    await tester.pumpAndSettle();
    expect(model.elapsed.value.inSeconds, 0);
    expect(model.hintsRemaining, 2);
    expect(model.path, [0]);

    final diagonal = await tester.startGesture(center(0));
    await diagonal.moveTo(center(4));
    await diagonal.up();
    await tester.pumpAndSettle();
    expect(model.path, [0]);

    final solution = await tester.startGesture(center(0));
    for (final cell in fixture().solution.skip(1)) {
      await solution.moveTo(center(cell));
      await tester.pump();
    }
    await solution.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Level complete!'), findsOneWidget);
    expect(find.text('Next level'), findsOneWidget);
    expect(model.complete, true);
    expect(model.solved, 1);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Next level'));
    await tester.tap(find.text('Next level'));
    await tester.pumpAndSettle();
    expect(model.activeId?.level, 2);
    expect(model.path, [0]);
    complete(model);
    await model.flush();
    await model.open(const PuzzleId.level(1), replay: true);
    complete(model);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Next level'));
    await tester.tap(find.text('Next level'));
    await tester.pumpAndSettle();
    expect(model.activeId?.level, 2);
    expect(model.complete, isFalse);
    expect(model.path, [0]);
    expect(model.levelsSolved, 2);
    complete(model);
    await model.flush();
    await tester.pump();
    await tester.ensureVisible(find.byType(BackButton));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(CampaignJourneyView), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    await tester.tap(find.byKey(const ValueKey('nav-Home')));
    await tester.pumpAndSettle();
    expect(find.byType(CampaignJourneyView), findsNothing);
    expect(find.text('Journey'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  });

  testWidgets(
    'Fortune Wheel shows an offline free spin without video or odds',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(
        () => rootBundle.loadString('assets/data/fortune-prizes.json'),
      );
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {},
        bootTime: () => (boot: 1, milliseconds: 500),
      )..setHaptics(false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      await tester.scrollUntilVisible(
        find.text('Fortune Wheel'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fortune Wheel'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('wheel-video')), findsNothing);
      expect(
        GameAssetCache.instance.imageFor('assets/art/resources/coin.webp'),
        isNotNull,
        reason: 'The wheel painter must have its coin texture available',
      );
      expect(find.text('Prize odds'), findsNothing);
      await tester.tap(find.text('Free spin'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(model.coinBalance, 50);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(model.fortuneWait, greaterThan(0));
      expect(model.hintsRemaining, 3);
      expect(find.text('+${model.coinBalance - 50}'), findsOneWidget);
      expect(find.text('${model.coinBalance}'), findsOneWidget);
      expect(find.text('Free spin'), findsOneWidget);
      expect(
        tester
            .widget<GameButton>(find.byKey(const ValueKey('wheel-spin')))
            .onPressed,
        isNull,
      );
      expect(find.textContaining(RegExp(r'^\d+h \d+m$')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('wheel-cooldown-progress')),
        findsOneWidget,
      );
      final balance = model.coinBalance;
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Free spin'), findsNothing);
      expect(find.text('Fortune Wheel').hitTestable(), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('wheel-tile')),
          matching: find.textContaining(RegExp(r'^\d+h \d+m$')),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fortune Wheel'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Free spin'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^\d+h \d+m$')), findsOneWidget);
      expect(model.coinBalance, balance);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    },
  );

  for (final (screen, scale) in [
    (const Size(320, 640), 1.5),
    (const Size(390, 820), 1.0),
    (const Size(600, 960), 1.25),
  ]) {
    testWidgets(
      'progression and crate UI stay usable at ${screen.width}dp and ${scale}× text',
      (tester) async {
        final reportError = FlutterError.onError;
        FlutterError.onError = (details) {
          debugPrint(
            'OVERFLOW-FULL: ${details.toDiagnosticsNode().toStringDeep()}',
          );
          reportError?.call(details);
        };
        addTearDown(() => FlutterError.onError = reportError);
        await tester.binding.setSurfaceSize(screen);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {
            'progressionBoot': 1,
            'ledger': [
              {
                'id': 'fixture',
                'label': 'Fixture',
                'amount': 95,
                'at': '2026-11-23T00:00:00Z',
              },
            ],
            'progression': {
              'serial': 2,
              'crates': [
                {'id': 'crate/1', 'rarity': 'rare', 'coins': 55},
              ],
              'inventory': {'doubleTen': 1},
            },
          },
          bootTime: () => (boot: 1, milliseconds: 100),
        )..setHaptics(false);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: model,
            child: const PathwiseApp(),
          ),
        );
        expect(find.text('Supply crate ready'), findsNothing);

        await tester.tap(find.text('Progress'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Research'));
        await tester.pumpAndSettle();
        expect(find.text('Research'), findsOneWidget);
        final upgrade = find.bySemanticsLabel(RegExp(r'^Upgrade .* coins$'));
        expect(upgrade, findsWidgets);
        await Scrollable.ensureVisible(
          tester.element(upgrade.first),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(upgrade.first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Rank 1 / '), findsOneWidget);
        expect(find.text('+1 coin'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('research-magnet')),
            matching: find.text('→ +2 coins'),
          ),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Boosts'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Boosts'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('boost-management-doubleTen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('boost-management-doubleSixty')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('boost-management-tripleFifteen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('boost-management-quadrupleTen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('boost-shop-doubleTen')),
          findsNothing,
        );
        final activate = find.text('Activate').first;
        await tester.ensureVisible(activate);
        await tester.pumpAndSettle();
        await tester.tap(activate);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('5 min left'), -150);
        await tester.pumpAndSettle();
        expect(find.text('5 min left'), findsOneWidget);
        final problem = tester.takeException();
        if (problem != null) debugPrint('OVERFLOW-DETAIL: $problem');
        expect(problem, isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await model.flush();
        model.dispose();
      },
    );
  }

  testWidgets('retired features are absent on home, Stats and Themes', (
    tester,
  ) async {
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    void check() {
      expect(
        find.textContaining(RegExp(r'Expedition|Field Notes|Qualify on Trail')),
        findsNothing,
      );
    }

    await tester.ensureVisible(find.text('Time Attack'));
    await tester.pumpAndSettle();
    check();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Statistics'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Achievements'), 200);
    check();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Store').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Store'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('High Pass'),
      220,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('store-themes')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('High Pass'), findsOneWidget);
    check();
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('the only hint indicator counts from three to zero', (
    tester,
  ) async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {},
      loader: (_) async => fixture(),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.ensureVisible(find.text('Play daily'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play daily'));
    await tester.pumpAndSettle();
    expect(find.text('Restart'), findsNothing);
    model.addElapsedForTest(const Duration(seconds: 30));
    for (var remaining = 3; remaining > 0; remaining--) {
      final button = find.text('Hint · $remaining left');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Hint · ${remaining - 1} left'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^[0-3]/3$')), findsNothing);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(model.elapsed.value.inSeconds, greaterThanOrEqualTo(30));
    }
    await tester.pumpWidget(const SizedBox());
    model.dispose();
  });

  for (final coins in [0, 50]) {
    testWidgets(
      coins == 50 ? 'buying a hint shows the floating receipt and debits once' : 'empty hint wallet offers a coin purchase and disables unconfigured ads',
      (tester) async {
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {
            'schemaVersion': 4,
            'archivedCoins': coins,
            'premiumAllAccess': true,
            'attempts': {
              'daily-checkpoint/2026-11-23/1': {
                'path': [0],
                'history': <Object>[],
                'hints': 3,
                'milliseconds': 0,
                'started': true,
              },
            },
          },
          today: () => DateTime(2026, 11, 23),
          loader: (_) async => fixture(),
        );
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: model,
            child: const PathwiseApp(),
          ),
        );
        await tester.ensureVisible(find.text('Resume'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Resume'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hint · 0 left'));
        await tester.pumpAndSettle();
        expect(find.text('Get a hint'), findsOneWidget);
        final adButton = find.byKey(const ValueKey('hint-watch'));
        expect(tester.widget<GameButton>(adButton).onPressed, isNull);
        expect(find.text('Ad hint unavailable'), findsOneWidget);
        final buy = tester.widget<GameButton>(
          find.byKey(const ValueKey('hint-buy')),
        );
        expect(buy.price, 50);
        expect(buy.affordable, coins == 50);
        expect(model.hintsRemaining, 0);
        if (coins == 50) {
          await tester.tap(find.byKey(const ValueKey('hint-buy')));
          await tester.pumpAndSettle();
          expect(model.hintsRemaining, 1);
          expect(model.coinBalance, 0);
          expect(find.text('1 hint added'), findsOneWidget);
          expect(
            tester.widget<SnackBar>(find.byType(SnackBar)).behavior,
            SnackBarBehavior.floating,
          );
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
          expect(find.text('1 hint added'), findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await model.flush();
        model.dispose();
      },
    );
  }
  testWidgets('themes and statistics are reachable on a narrow phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 610));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {},
      loader: (_) async => fixture(),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.byTooltip('Statistics'));
    await tester.pumpAndSettle();
    expect(find.text('Puzzles solved'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final store = find.byKey(const ValueKey('store-card'));
    expect(store.hitTestable(), findsOneWidget);
    await tester.tap(store.hitTestable());
    await tester.pumpAndSettle();
    final blackwater = find.byKey(const ValueKey('theme-card-blackwater'));
    await tester.ensureVisible(blackwater);
    await tester.tap(
      find.descendant(of: blackwater, matching: find.text('Equip')),
    );
    await tester.pumpAndSettle();
    expect(model.theme.label, 'Blackwater');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  });

  testWidgets(
    'Journey supports replay, locked feedback and continuing from results',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'results': {
            'levels/36': {'milliseconds': 1000, 'hints': 0, 'stars': 3},
          },
        },
        loader: (_) async => fixture(),
      )..setHaptics(false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      await tester.tap(find.text('Journey'));
      await tester.pumpAndSettle();
      expect(find.text('Journey'), findsNWidgets(2));
      expect(find.byTooltip('Level grid'), findsNothing);
      expect(_journeyLevel(37), findsOneWidget);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(find.bySemanticsLabel('Level 37, current'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is PathIcon && w.glyph == PathGlyph.lock,
          ),
          findsNothing,
        );
        expect(
          find.bySemanticsLabel('Level 38, locked. Clear Level 37 to unlock'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Level 36, completed, 3 of 3 stars'),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
      await tester.tap(_journeyLevel(36));
      await tester.pumpAndSettle();
      expect(model.activeId?.key, 'levels/36');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_journeyLevel(37), findsOneWidget);

      await tester.tap(_journeyLevel(38));
      await tester.pumpAndSettle();
      expect(model.activeId, isNull);
      expect(
        find.text('Clear Level 37 first to unlock Level 38'),
        findsOneWidget,
      );
      await tester.tap(_journeyLevel(37));
      await tester.pumpAndSettle();
      expect(model.activeId?.key, 'levels/37');
      final route = fixture().solution;
      model.begin(route.first);
      for (final cell in route.skip(1)) {
        model.step(cell);
      }
      model.end();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.ensureVisible(find.text('Next level'));
      await tester.tap(find.text('Next level'));
      await tester.pumpAndSettle();
      expect(model.activeId!.value, 38);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_journeyLevel(38), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
      model.dispose();
    },
  );
  testWidgets(
    'results stay mounted until Journey is ready and reuse its route',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {'highestUnlocked': 3},
        loader: (_) async => fixture(),
      )..setHaptics(false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      await tester.runAsync(
        () => CampaignJourneyView.prepare(
          tester.element(find.byType(Scaffold).first),
        ),
      );

      Future<void> solveAndReturn(int level) async {
        final route = fixture().solution;
        model.begin(route.first);
        for (final cell in route.skip(1)) {
          model.step(cell);
        }
        model.end();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.text('Level complete!'), findsOneWidget);
        final journey = find.byType(BackButton);
        expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
        expect(find.byType(GameNavigation), findsNothing);
        await tester.ensureVisible(journey);
        await tester.tap(journey);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(model.activeId?.value, level);
        await tester.pumpAndSettle();
        expect(model.activeId, isNull);
        expect(
          find.bySemanticsLabel('Level ${level + 1}, current'),
          findsOneWidget,
        );
      }

      await tester.tap(find.text('Continue · Level 3'));
      await tester.pumpAndSettle();
      await solveAndReturn(3);
      final map = tester.state(find.byType(CampaignJourneyView));
      await tester.tap(_journeyLevel(4));
      await tester.pumpAndSettle();
      await solveAndReturn(4);
      expect(tester.state(find.byType(CampaignJourneyView)), same(map));
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    },
  );

  testWidgets('Journey keeps continuous exploration and recentering', (
    tester,
  ) async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'highestUnlocked': 100000,
        'ownedThemes': ['signal'],
      },
      loader: (_) async => fixture(),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('Journey'));
    await tester.pumpAndSettle();
    expect(_journeyLevel(100000), findsOneWidget);
    expect(find.byTooltip('Chapters'), findsNothing);
    expect(find.byTooltip('Jump to level number'), findsNothing);
    final recenter = find.byTooltip('Recenter on current level');
    final list = find.byType(ListView).first;
    final bounds = tester.getRect(list);
    expect(tester.getCenter(recenter).dx, greaterThan(bounds.center.dx));
    expect(tester.getCenter(recenter).dy, greaterThan(bounds.center.dy));
    final controller = tester.widget<ListView>(list).controller!;
    final target = controller.offset;
    controller.jumpTo(target - bounds.height * 4);
    await tester.pumpAndSettle();
    await tester.tap(recenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.offset, greaterThan(target - bounds.height * 4));
    expect(controller.offset, lessThan(target));
    await tester.pumpAndSettle();
    expect(_journeyLevel(100000), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  });

  testWidgets('chapter results open the treasure claim and return to Journey', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = journeyModel(MemoryStorage(), {
      'results': {
        for (var level = 1; level < chapterSize; level++)
          'levels/$level': {'milliseconds': 1000, 'hints': 0},
      },
    })..setHaptics(false);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('Continue · Level $chapterSize'));
    await tester.pumpAndSettle();
    complete(model);
    await model.flush();
    await tester.pump();
    expect(find.text('Level complete!'), findsOneWidget);
    expect(find.text('${chapterName(0)} complete'), findsNothing);
    expect(find.text('Claim chapter reward'), findsNothing);
    final coins = model.coinBalance;
    final hints = model.hintsRemaining;
    await tester.pumpAndSettle();
    expect(find.byType(CampaignJourneyView), findsOneWidget);
    expect(find.text('Claim treasure'), findsOneWidget);
    expect(find.text('26'), findsNothing);
    final list = tester
        .widget<ListView>(
          find.descendant(
            of: find.byType(CampaignJourneyView),
            matching: find.byType(ListView),
          ),
        )
        .controller!;
    final lockedEnd = list.position.maxScrollExtent;
    expect(list.offset, closeTo(lockedEnd, .1));
    expect(model.coinBalance, coins);
    expect(model.hintsRemaining, hints);
    await tester.tap(find.text('Claim treasure'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Chapter 1 treasure claimed!'), findsOneWidget);
    expect(model.coinBalance, coins + chapterRewardCoins(0));
    expect(model.hintsRemaining, hints + chapterRewardHints);
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Claim chapter reward'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('26'), findsOneWidget);
    expect(list.position.maxScrollExtent, greaterThan(lockedEnd));
    list.jumpTo(list.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('50'), findsOneWidget);
    expect(find.text('51'), findsNothing);
    expect(find.text('Chapter 3'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is PathIcon && w.glyph == PathGlyph.lock),
      findsOneWidget,
    );
    expect(find.byType(CampaignJourneyView), findsOneWidget);
    expect(model.activeId, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('Journey shows and claims pending chapter treasures', (
    tester,
  ) async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'journey': {
          'chapterChests': [0, 1],
        },
      },
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('Journey'));
    await tester.pumpAndSettle();
    expect(find.text('2 chapter treasures ready'), findsOneWidget);
    await tester.tap(find.text('2 chapter treasures ready'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter treasures'), findsOneWidget);
    expect(find.text(chapterName(0)).hitTestable(), findsOneWidget);
    expect(find.text(chapterName(1)).hitTestable(), findsOneWidget);

    await tester.tap(find.text(chapterName(0)).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claim treasure'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 1 treasure claimed!'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter treasure ready'), findsOneWidget);
    await tester.tap(find.text('Chapter treasure ready'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter treasures'), findsNothing);
    expect(find.text('Claim treasure'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  });

  testWidgets('home opens the first pending treasure directly', (tester) async {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'journey': {
          'chapterChests': [0, 1],
        },
      },
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    await tester.tap(find.text('2 chapter treasures ready to claim'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter treasures'), findsNothing);
    expect(find.text('Chapter 1 treasure'), findsOneWidget);
    await tester.tap(find.text('Claim treasure'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(model.pendingChapterChests, [1]);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter treasure ready to claim'), findsOneWidget);
    await tester.tap(find.text('Chapter treasure ready to claim'));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 2 treasure'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });

  testWidgets('theme preview is isolated and shortfall is exact', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 870));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final model = AppModel(storage: MemoryStorage(), snapshot: {});
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
    );
    expect(find.text('Store').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Store'));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('theme-card-forestMint'));
    await Scrollable.ensureVisible(tester.element(card), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: card, matching: find.byType(LevelOneBoardPreview)),
    );
    await tester.pumpAndSettle();
    expect(find.text('You own this theme.'), findsNothing);
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.text('Upgrade')),
      findsNothing,
    );
    expect(find.textContaining('Costs '), findsNothing);
    expect(find.text('Share Theme Discovery'), findsNothing);
    expect(model.theme.label, 'Field');
    expect(model.coinBalance, 50);
    expect(find.byType(ThemeMasteryView), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: card, matching: find.byType(GameButton)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy & equip'));
    await tester.pumpAndSettle();
    final shortfall =
        economy.themePrice(PathwiseTheme.forestMint) - model.coinBalance;
    expect(find.text('$shortfall short'), findsOneWidget);
    await tester.tap(find.text('Get coins'));
    await tester.pumpAndSettle();
    expect(find.byKey(const PageStorageKey('store-coins')), findsOneWidget);
    expect(model.coinBalance, 50);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  });
  testWidgets(
    'Home offers missed Daily challenges in order for streak recovery',
    (tester) async {
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {
          'playStreak': {
            'count': 2,
            'longest': 2,
            'first': '2026-11-23',
            'lastEarned': '2026-11-24',
            'checkedThrough': '2026-11-24',
            'days': {'2026-11-23': 'played', '2026-11-24': 'played'},
          },
        },
        today: () => DateTime(2026, 11, 27),
        loader: (_) async => fixture(),
      )..setHaptics(false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      expect(find.text('Restore your 2-day streak'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('streak-chip')),
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Image) return false;
            final provider = widget.image;
            return provider is ResizeImage &&
                provider.imageProvider ==
                    AssetImage(SemanticAsset.streakRekindling.path);
          }),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Restore your 2-day streak'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore your 2-day streak'));
      await tester.pumpAndSettle();
      expect(model.activeId?.key, 'daily-checkpoint/2026-11-25/1');
      for (var stage = 0; stage < 3; stage++) {
        complete(model);
        await tester.pumpAndSettle();
        if (stage < 2) {
          await tester.tap(find.text('Next checkpoint'));
          await tester.pumpAndSettle();
        }
      }
      expect(model.streak.count, 2);
      expect(find.textContaining('on hold'), findsOneWidget);
      await tester.ensureVisible(find.text('Next Daily Challenge'));
      await tester.tap(find.text('Next Daily Challenge'));
      await tester.pumpAndSettle();
      expect(model.activeId?.key, 'daily-checkpoint/2026-11-26/1');
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    },
  );

  testWidgets(
    'Daily result shares the finished challenge date and real hints',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var date = DateTime(2026, 11, 23);
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {},
        today: () => date,
        loader: (_) async => fixture(),
      )..setHaptics(false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      final daily = find.text('Play daily');
      await tester.ensureVisible(daily);
      await tester.tap(daily);
      await tester.pumpAndSettle();
      model.hint();
      complete(model);
      for (var i = 0; i < 2; i++) {
        await tester.pumpAndSettle();
        await tester.tap(find.text('Next checkpoint'));
        await tester.pumpAndSettle();
        expect(model.hintsRemaining, 2);
        complete(model);
      }
      await tester.pumpAndSettle();
      Finder calendarDay(String label) => find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label,
      );
      expect(calendarDay('2026-11-17, No completion recorded'), findsOneWidget);
      expect(calendarDay('2026-11-23, today, Completed'), findsOneWidget);
      expect(calendarDay('2026-11-24, Upcoming'), findsNothing);
      expect(find.text('1-day streak'), findsOneWidget);
      expect(find.text('Streak started!'), findsOneWidget);
      expect(find.text('Personal best'), findsOneWidget);
      expect(find.text('Daily · +10 coins'), findsOneWidget);
      await tester.tap(find.text('Replay'));
      await tester.pumpAndSettle();
      expect(model.activeId?.checkpoint, 1);
      complete(model);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next checkpoint'));
      await tester.pumpAndSettle();
      expect(model.activeId?.checkpoint, 2);
      complete(model);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next checkpoint'));
      await tester.pumpAndSettle();
      expect(model.activeId?.checkpoint, isNull);
      expect(model.complete, isFalse);
      complete(model);
      await tester.pumpAndSettle();
      final balance = model.coinBalance;
      date = DateTime(2026, 11, 24);
      model.refreshDate();
      await tester.pumpAndSettle();
      final share = find.text('Share result');
      await tester.ensureVisible(share);
      await tester.pumpAndSettle();
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      expect(model.coinBalance, balance);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
      model.dispose();
    },
  );

  testWidgets(
    'Time Attack Clear preserves score and countdown through expiration',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var now = 100;
      final model = AppModel(
        storage: MemoryStorage(),
        snapshot: {},
        loader: (_) async => fixture(),
        bootTime: () => (boot: 4, milliseconds: now),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: model, child: const PathwiseApp()),
      );
      await tester.ensureVisible(find.text('Time Attack'));
      await tester.tap(find.text('Time Attack'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 minute'));
      await tester.pump();
      await tester.tap(find.text('Start 1-minute challenge'));
      await tester.pumpAndSettle();
      expect(find.text('1:00'), findsOneWidget);
      expect(find.text('Score '), findsOneWidget);
      expect(find.text('Solved '), findsOneWidget);
      expect(find.text('Restart'), findsNothing);
      complete(model);
      await tester.pumpAndSettle();
      final score = model.attack!.score;
      expect(score, greaterThan(0));
      final route = fixture().solution;
      model.begin(route.first);
      model.step(route[1]);
      model.end();
      now += 10000;
      model.refreshAttackClock();
      await tester.pumpAndSettle();
      expect(model.path.length, 2);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(model.path, [route.first]);
      expect(model.attack!.score, score);
      expect(find.text('0:50'), findsOneWidget);
      now += 50000;
      model.refreshAttackClock();
      await tester.pumpAndSettle();
      expect(find.text('New personal best!'), findsOneWidget);
      await tester.tap(find.text('Share score'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      expect(find.bySemanticsLabel('Return Home'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Return Home'));
      await tester.pumpAndSettle();
      expect(model.activeId, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
      model.dispose();
    },
  );
}
