import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pathwise/cloud/cloud_save_provider.dart';
import 'package:pathwise/cloud/cloud_sync_service.dart';
import 'package:pathwise/logic/achievement_sync.dart';
import 'package:pathwise/logic/ad_service.dart';
import 'package:pathwise/logic/billing_service.dart';
import 'package:pathwise/logic/connectivity_service.dart';
import 'package:pathwise/logic/mechanic_tutorials.dart';
import 'package:pathwise/logic/puzzle.dart';
import 'package:pathwise/logic/puzzle_generator.dart';
import 'package:pathwise/main.dart';
import 'package:pathwise/model/app_model.dart';
import 'package:pathwise/model/app_themes.dart';
import 'package:pathwise/model/entitlements.dart';
import 'package:pathwise/model/game_state.dart';
import 'package:pathwise/model/journey.dart' show chapterName, chapterSize;
import 'package:pathwise/model/path_tips.dart';
import 'package:pathwise/model/progression.dart';
import 'package:pathwise/model/user_preferences.dart';
import 'package:pathwise/ui/art/game_assets.dart';
import 'package:pathwise/ui/game_art.dart';
import 'package:pathwise/ui/game_components.dart';
import 'package:pathwise/ui/game_ui.dart' show AtmosphericBackdrop, GameCard;
import 'package:pathwise/ui/path_icon.dart';
import 'package:pathwise/viewmodels/store_viewmodel.dart';
import 'package:pathwise/views/campaign_journey_view.dart';
import 'package:pathwise/views/components/economy_navigation.dart';
import 'package:pathwise/views/components/puzzle_board.dart';
import 'package:pathwise/views/components/tip_art.dart';
import 'package:pathwise/views/connection_view.dart';
import 'package:pathwise/views/developer_view.dart';
import 'package:pathwise/views/fortune_view.dart';
import 'package:pathwise/views/game_navigation.dart';
import 'package:pathwise/views/journey_rewards.dart';
import 'package:pathwise/views/leaderboards_view.dart';
import 'package:pathwise/views/level_one_demo.dart';
import 'package:pathwise/views/mechanic_tutorial_view.dart';
import 'package:pathwise/views/play_games_view.dart';
import 'package:pathwise/views/progression_view.dart';
import 'package:pathwise/views/puzzle_view.dart';
import 'package:pathwise/views/settings_view.dart';
import 'package:pathwise/views/store_view.dart';
import 'package:pathwise/views/streak_view.dart';
import 'package:pathwise/views/theme_mastery_view.dart';
import 'package:provider/provider.dart';

import '../support/fixtures.dart';
import '../support/material_font.dart';

/// Renders the screen suite on all 27 themes and checks that nothing
/// overflows or throws. When `PATHWISE_CAPTURE_DIR` is set it also writes a
/// PNG per screen and a contact sheet of every path tip, so the output can be
/// inspected.
final _captureDir = Platform.environment['PATHWISE_CAPTURE_DIR'];

// Fixture prices exercise the localized price strips and value badges offline.
class _PreviewPacks extends BillingService {
  _PreviewPacks() : super(persist: (_) async => false) {
    const prices = [3.79, 7.69, 14.99, 30.99, 57.99];
    for (final ids in [coinPackOrder, hintPackOrder]) {
      for (final (i, id) in ids.indexed) {
        products.add(
          ProductDetails(
            id: id,
            title: id,
            description: id,
            price: 'AED ${prices[i]}',
            rawPrice: prices[i],
            currencyCode: 'AED',
          ),
        );
      }
    }
  }
  @override
  bool get enabled => true;
  @override
  Future<void> buy(ProductDetails product) async =>
      throw StateError('Preview only');
}

class _PreviewAds extends AdService {
  bool available = true;

  @override
  bool get enabled => true;

  @override
  bool get videoReady => available;

  @override
  Future<void> prepare({required bool Function() canPresent}) async {}

  @override
  Future<bool> watchVideo(
    Future<bool> Function(String) reward, {
    bool Function()? canPresent,
    RewardPlacement placement = RewardPlacement.coins,
    bool waitForReward = false,
  }) async =>
      available &&
      canPresent?.call() != false &&
      await reward('preview-reward');
}

const _themes = <String, PathwiseTheme>{
  'light': PathwiseTheme.field,
  'dark': PathwiseTheme.blackwater,
  'warm': PathwiseTheme.warmWalnut,
  'cool': PathwiseTheme.glacier,
  'amoled': PathwiseTheme.amoledCarbon,
  'contrast': PathwiseTheme.signal,
};

AppModel _model(PathwiseTheme theme, {int discoveryClears = 0}) => AppModel(
  storage: MemoryStorage(),
  snapshot: {
    'preferences': {'theme': theme.name},
    'ownedThemes': [theme.name],
    if (discoveryClears != 0) 'journey': {'clears': discoveryClears},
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
      'inventory': {'doubleTen': 1},
    },
  },
  bootTime: () => (boot: 1, milliseconds: 100),
  loader: (_) async => fixture(),
)..setHaptics(false);

Future<void> _snap(WidgetTester tester, GlobalKey key, String name) async {
  final dir = _captureDir;
  if (dir == null) return;
  // Wait for the exact providers in the mounted screen, including ResizeImage.
  // Image decoding runs outside the widget test's simulated clock.
  final images = find.byType(Image).evaluate().toList();
  await tester.runAsync(
    () => Future.wait([
      for (final element in images)
        precacheImage((element.widget as Image).image, element),
    ]),
  );
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

Widget _shell(
  GlobalKey key,
  AppModel model,
  AdService ads,
  BillingService billing,
  Widget home, {
  CloudSyncService? cloud,
}) => RepaintBoundary(
  key: key,
  child: MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: model),
      ChangeNotifierProvider(
        create: (_) => AchievementSync(model, enabled: false),
      ),
      ChangeNotifierProvider.value(value: ads),
      ChangeNotifierProvider.value(value: billing),
      if (cloud != null) ChangeNotifierProvider.value(value: cloud),
    ],
    child: MaterialApp(
      key: ObjectKey(home),
      debugShowCheckedModeBanner: false,
      theme: BoardPalette.palettes[model.theme]!.theme,
      // Present secondary pages on a real stack so their Back controls
      // participate in layout, semantics and contrast checks.
      home: const SizedBox.shrink(),
      initialRoute: '/screen',
      routes: {'/screen': (_) => home},
    ),
  ),
);

Future<void> _warmBadges(BuildContext context) async {
  final pixels = (44 * MediaQuery.devicePixelRatioOf(context)).round();
  await Future.wait([
    for (final asset in nativeAchievementArt.values)
      precacheImage(
        ResizeImage(
          AssetImage(asset.path),
          width: pixels,
          height: pixels,
          policy: ResizeImagePolicy.fit,
        ),
        context,
      ),
  ]);
}

Future<void> _screens(
  WidgetTester tester, {
  required PathwiseTheme theme,
  required String label,
  required Size size,
  double textScale = 1,
  Set<String>? only,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  addTearDown(tester.view.reset);
  await tester.binding.setSurfaceSize(size);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.binding.setSurfaceSize(null);
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  if (only == null || only.contains('journey')) {
    final cache = GameAssetCache.instance;
    await tester.runAsync(cache.preloadBiomes);
    for (final biome in BiomeKind.values) {
      expect(cache.imageFor(journeyTerrainPath(biome)), isNotNull);
    }
  }
  final ads = AdService();
  final billing = BillingService(persist: (_) async => true);
  addTearDown(ads.dispose);
  addTearDown(billing.dispose);
  final previewAds = _PreviewAds();
  addTearDown(previewAds.dispose);
  final packs = _PreviewPacks();
  addTearDown(packs.dispose);
  final key = GlobalKey();
  if (_captureDir != null) {
    // Image.asset decodes asynchronously. Warm the same providers before those
    // widgets build so a settled animation frame also has its illustrations.
    final assets = <String>{
      if (only == null || only.contains('journey')) ...{
        'assets/art/resources/chest_closed.webp',
        'assets/art/resources/chest_open.webp',
        'assets/art/resources/coin.webp',
        'assets/art/resources/hint.webp',
      },
      if (only == null || only.contains('boosts')) ...{
        for (final boost in Boost.values) semanticAssetForBoost(boost).path,
      },
    };
    await tester.pumpWidget(MaterialApp(home: SizedBox(key: key)));
    await tester.runAsync(() async {
      final context = key.currentContext!;
      await Future.wait([
        for (final asset in assets) precacheImage(AssetImage(asset), context),
        if (only == null || only.contains('achievements')) _warmBadges(context),
      ]);
    });
  }

  Future<void> checkScreen(String name) async {
    for (final guideline in [
      androidTapTargetGuideline,
      labeledTapTargetGuideline,
      textContrastGuideline,
    ]) {
      await expectLater(
        tester,
        meetsGuideline(guideline),
        reason: '$label $name',
      );
    }
    await _snap(tester, key, '$label-$name');
  }

  Future<void> shot(String name) async {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '$label $name');
    await checkScreen(name);
  }

  Future<void> screen(
    String name,
    Widget Function() home, {
    Future<void> Function()? after,
  }) async {
    if (only != null && !only.contains(name)) return;
    final model = _model(theme);
    final packScreen = name == 'store-coins' || name == 'store-hints';
    await tester.pumpWidget(
      _shell(
        key,
        model,
        packScreen ? previewAds : ads,
        packScreen ? packs : billing,
        home(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (after != null) await after();
    if (name == 'theme-upgrade') {
      // The preview loops its scenery animation while visible.
      await tester.pump(const Duration(milliseconds: 500));
      await checkScreen(name);
    } else {
      await shot(name);
    }
    if (name == 'theme-preview') {
      expect(find.byType(ThemeMasteryView), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    // Dialogs and the connection overlay have their own dismissal flows.
    if (name == 'journey' ||
        name.startsWith('store-') ||
        name == 'theme-preview') {
      expect(find.byType(BackButton), findsNothing, reason: name);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    } else if (!const {
      'tip-preview',
      'insufficient',
      'connection',
    }.contains(name)) {
      expect(find.byType(BackButton), findsOneWidget, reason: name);
      final back = tester.getRect(find.byType(BackButton));
      expect(back.left, greaterThanOrEqualTo(12), reason: name);
      expect(back.width, greaterThanOrEqualTo(48), reason: name);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing, reason: name);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  }

  // Home and gameplay use the real app shell.
  if (only == null || only.contains('home') || only.contains('puzzle')) {
    final model = _model(theme);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ChangeNotifierProvider.value(
          value: model,
          child: const PathwiseApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (only == null || only.contains('home')) {
      await shot('home');
      await tester.tap(find.text('Progress'));
      await shot('progress-hub');
      Navigator.of(tester.element(find.text('Research'))).pop();
      await tester.pumpAndSettle();
    }
    if (only == null) {
      await tester.ensureVisible(find.text('Time Attack'));
      await tester.tap(find.text('Time Attack'));
      await shot('time-attack-setup');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Play level 1'));
      await tester.pumpAndSettle();
    }
    if (only == null || only.contains('puzzle')) {
      await tester.tap(find.text('Play level 1'));
      // The live puzzle clock keeps scheduling frames. Capture after the
      // route transition instead of waiting for the clock to go idle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.byType(PuzzleBoard), findsOneWidget);
      await checkScreen('puzzle');
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  }

  Future<void> tab(String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  await screen('store-themes', () => const StoreView());
  await screen(
    'store-tips',
    () => const StoreView(),
    after: () => tab('Path tips'),
  );
  await screen(
    'store-coins',
    () => const StoreView(),
    after: () => tab('Coins'),
  );
  await screen(
    'store-hints',
    () => const StoreView(section: StoreSection.coins),
    after: () async {
      final list = tester.widget<ListView>(
        find.byKey(const PageStorageKey('store-coins')),
      );
      list.controller!.jumpTo(list.controller!.position.maxScrollExtent);
      await tester.pumpAndSettle();
    },
  );
  await screen(
    'store-upgrades',
    () => const StoreView(),
    after: () => tab('Premium'),
  );
  if (only != null && only.contains('level-completion')) {
    final model = _model(theme);
    await model.open(const PuzzleId.level(1));
    complete(model);
    await tester.pump();
    await tester.pumpWidget(
      _shell(key, model, ads, billing, const PuzzleView()),
    );
    await tester.pump(const Duration(milliseconds: 500));
    for (final label in ['Coins', 'Seconds', 'Hints']) {
      expect(
        find.descendant(
          of: find.byType(StatGroupCard),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('Optional'), findsNothing);
    expect(find.text('Stop').hitTestable(), findsOneWidget);
    expect(find.text('Next level').hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bonus-zone-2')).hitTestable(),
      findsOneWidget,
    );
    await checkScreen('level-completion');
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
  }
  if (only == null) {
    final model = _model(theme);
    final rewardAds = _PreviewAds();
    addTearDown(rewardAds.dispose);
    await tester.pumpWidget(
      _shell(
        key,
        model,
        rewardAds,
        billing,
        Builder(
          builder: (context) => Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [CompletionBonus(context.watch<AppModel>())],
            ),
          ),
        ),
      ),
    );
    await model.open(const PuzzleId.level(1));
    complete(model);
    await tester.pump();
    await tester.pumpWidget(
      _shell(key, model, rewardAds, billing, const PuzzleView()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    void checkDetailsFont(String label) {
      final text = tester.widget<RichText>(
        find.descendant(of: find.text(label), matching: find.byType(RichText)),
      );
      expect(text.text.style?.fontFamily, 'Bricolage', reason: label);
    }

    await checkScreen('level-completion');
    checkDetailsFont('Reward details');
    expect(find.text('Stop').hitTestable(), findsOneWidget);
    final pointer = find.byKey(const ValueKey('multiplier-pointer'));
    final start = tester.getCenter(pointer);
    expect(find.text('Mystery discovery'), findsNothing);
    await tester.tap(find.text('Reward details'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getCenter(pointer).dx, isNot(start.dx));
    await checkScreen('reward-details');
    checkDetailsFont('Hide details');
    expect(find.text('Mystery discovery'), findsOneWidget);
    await tester.tap(find.text('Hide details'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 875));
    await tester.ensureVisible(find.text('Stop'));
    expect(tester.takeException(), isNull);
    await checkScreen('multiplier-moving');
    await tester.ensureVisible(find.text('Stop'));
    await tester.tap(find.text('Stop'));
    await shot('multiplier-stopped');
    final watch = find.text('Watch ad');
    rewardAds.available = false;
    await tester.ensureVisible(watch);
    await tester.tap(watch);
    await shot('multiplier-unavailable');
    expect(model.completionBonusCoins, 0);
    rewardAds.available = true;
    await tester.ensureVisible(watch);
    await tester.tap(watch);
    await shot('multiplier-rewarded');
    expect(find.textContaining('bonus collected!'), findsOneWidget);
    await tester.tap(find.text('Reward details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bonus coins'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await model.flush();
    model.dispose();
    final reducedModel = _model(theme);
    await tester.pumpWidget(
      _shell(
        key,
        reducedModel,
        rewardAds,
        billing,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: const PuzzleView(),
          ),
        ),
      ),
    );
    await reducedModel.open(const PuzzleId.level(1));
    complete(reducedModel);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('multiplier-pointer')), findsNothing);
    await shot('multiplier-reduced-motion');
    expect(find.textContaining('3× your coins'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await reducedModel.flush();
    reducedModel.dispose();
    final discoveryModel = _model(theme, discoveryClears: 9);
    await tester.pumpWidget(
      _shell(key, discoveryModel, rewardAds, billing, const PuzzleView()),
    );
    await discoveryModel.open(const PuzzleId.level(1));
    complete(discoveryModel);
    await shot('discovery-reveal');
    await tester.pumpWidget(const SizedBox.shrink());
    await discoveryModel.flush();
    discoveryModel.dispose();
    final crateModel = _model(theme);
    await tester.pumpWidget(
      _shell(key, crateModel, rewardAds, billing, const PuzzleView()),
    );
    await crateModel.open(const PuzzleId.level(1));
    crateModel.forceCrateForDebug();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byTooltip('Catch supply crate'));
    await shot('supply-crate');
    await tester.pumpWidget(const SizedBox.shrink());
    await crateModel.flush();
    crateModel.dispose();
  }
  await screen('journey', () => const CampaignJourneyView());
  if (only == null) {
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {
        'preferences': {'theme': theme.name},
        'ownedThemes': [theme.name],
        'highestUnlocked': 26,
        'journey': {
          'chapterChests': [0],
        },
        'results': {
          for (var level = 1; level <= 25; level++)
            'levels/$level': {'milliseconds': 57000, 'hints': 0},
        },
      },
    );
    await tester.pumpWidget(
      _shell(key, model, ads, billing, const CampaignJourneyView()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Claim treasure').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('26'), findsNothing);
    await shot('journey-current-chapter');
    expect(find.text('Treasure ready · tap to open'), findsOneWidget);
    await shot('journey-ready-chest');
    await tester.tap(find.text('Treasure ready · tap to open'));
    await shot('chapter-treasure');
    await tester.tap(find.text('Claim treasure'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Treasure claimed'), findsOneWidget);
    await shot('journey-claimed-chest');
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
  }
  await screen('research', () => const ProgressionView());
  await screen('boosts', () => const ProgressionView(boosts: true));
  // FortuneWheelPainter reads the decoded coin directly from GameAssetCache;
  // Image precaching alone does not wait for that CustomPainter texture.
  await tester.runAsync(GameAssetCache.instance.preloadCoin);
  await screen(
    'wheel',
    () => const FortuneView(),
    after: () async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    },
  );
  await screen('streak', () => const StreakView());
  await screen('stats', () => const StatisticsView());
  await screen('achievements', () => const PlayGamesView());
  await screen('leaderboards', () => const LeaderboardsView());
  await screen('theme-upgrade', () => ThemeMasteryView(theme));
  await screen('settings', () => const SettingsView());
  if (only == null) {
    final model = _model(theme);
    final storage = MemoryKeyValueStore();
    final cloud = CloudSyncService(
      provider: FakeCloudSaves(store: storage, key: 'preview'),
      store: storage,
      prefix: 'preview',
      snapshot: model.snapshotMap,
      apply: (_) async => true,
      isOnline: () => true,
    );
    await cloud.signIn();
    await tester.pumpWidget(
      _shell(key, model, ads, billing, const SettingsView(), cloud: cloud),
    );
    await shot('settings-cloud-entry');
    await tester.tap(find.byKey(const ValueKey('cloud-save-entry')));
    await shot('cloud-save');
    expect(
      tester.getRect(find.byType(AtmosphericBackdrop)).bottom,
      tester.getRect(find.byType(GameNavigation)).top,
    );
    final stopSync = find.text('Stop cloud sync on this device');
    await tester.ensureVisible(stopSync);
    await tester.tap(stopSync);
    await shot('cloud-save-sign-out');
    expect(cloud.signedIn, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(cloud.signedIn, isTrue);
    await cloud.signOut();
    await shot('cloud-save-signed-out');
    expect(find.text('Sign in to back up progress'), findsOneWidget);
    expect(
      tester.getRect(find.byType(AtmosphericBackdrop)).bottom,
      tester.getRect(find.byType(GameNavigation)).top,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    cloud.dispose();
    model.dispose();
  }
  await screen(
    'tutorial',
    () => MechanicTutorialView(
      mechanic: MechanicTutorial.walls,
      onAcknowledge: (_) async => true,
    ),
  );
  await screen(
    'connection',
    () => ConnectionPane(
      state: ConnectivityState.offline,
      palette: BoardPalette.palettes[theme]!,
      inPlay: true,
      onRetry: () async {},
    ),
  );
  await screen(
    'theme-preview',
    () => const StoreView(),
    after: () async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('theme-card-field')),
          matching: find.byType(LevelOneBoardPreview),
        ),
      );
      await tester.pumpAndSettle();
    },
  );
  await screen(
    'tip-preview',
    () => const StoreView(),
    after: () async {
      await tab('Path tips');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('tip-card-crystal')),
          matching: find.byType(TipArtwork),
        ),
      );
      await tester.pumpAndSettle();
    },
  );
  await screen(
    'insufficient',
    () => Builder(
      builder: (context) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => showInsufficientCoins(
            context,
            itemName: 'Forest Mint',
            requiredCoins: 90,
            currentBalance: 50,
          ),
        );
        return const Scaffold();
      },
    ),
  );
}

void main() {
  setUpAll(() async {
    // The wheel can open before the theme captures. Warm its cached future
    // outside any one widget test's fake clock.
    await rootBundle.loadString('assets/data/fortune-prizes.json');
    final font = File('assets/fonts/BricolageGrotesque.ttf');
    if (font.existsSync()) {
      final loader = FontLoader('Bricolage')
        ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
      await loader.load();
    }
    await loadMaterialFont();
  });

  for (final theme in [PathwiseTheme.field, PathwiseTheme.blackwater]) {
    testWidgets(
      'round results, streak protection and cloud recovery render $theme',
      (tester) async {
        await tester.binding.setSurfaceSize(
          Size(390, theme == PathwiseTheme.field ? 844 : 720),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final ads = AdService();
        final billing = BillingService(persist: (_) async => true);
        addTearDown(ads.dispose);
        addTearDown(billing.dispose);
        final key = GlobalKey();
        var tick = 100;
        var date = DateTime.utc(2026, 11, 23);
        late VerifiedPuzzle board;
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {
            'preferences': {'theme': theme.name},
            'ownedThemes': [theme.name],
            'archivedCoins': 500,
            'mechanicTutorials': {
              for (final mechanic in MechanicTutorial.values)
                mechanic.id: 'completed',
            },
          },
          today: () => date,
          bootTime: () => (boot: 7, milliseconds: tick),
          loader: (spec) async => board = generatePuzzle(spec),
        )..setHaptics(false);
        Future<void> mount(Widget view, {CloudSyncService? cloud}) async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _shell(key, model, ads, billing, view, cloud: cloud),
          );
          await tester.pumpAndSettle();
        }

        Future<void> capture(String name, Finder evidence) async {
          await tester.pumpAndSettle();
          expect(evidence, findsWidgets, reason: name);
          await _snap(
            tester,
            key,
            theme == PathwiseTheme.field ? name : 'dark-$name',
          );
          expect(tester.takeException(), isNull, reason: name);
        }

        Future<void> solve() async {
          final route = board.solution;
          model.begin(route.first);
          model.addElapsedForTest(const Duration(seconds: 14));
          while (!model.complete && model.path.length < route.length) {
            final previous = model.path.length;
            model.step(route[previous]);
            if (model.activeId?.mode == PlayMode.attack &&
                model.attack!.clears.isNotEmpty)
              break;
            expect(model.path.length, greaterThan(previous));
          }
          model.end();
          await model.flush();
          await tester.pumpAndSettle();
        }

        await model.open(model.daily);
        await mount(const PuzzleView());
        if (_captureDir != null) {
          await tester.runAsync(() => _warmBadges(key.currentContext!));
        }
        await capture('daily-gameplay', find.byType(PuzzleBoard));
        await solve();
        await capture('daily-completion', find.text('1-day streak'));
        expect(find.text('Daily Challenge complete!'), findsNothing);
        expect(find.byType(GameNavigation), findsNothing);
        Finder stats() => find
            .ancestor(
              of: find.text('Coins earned'),
              matching: find.byType(GameCard),
            )
            .first;
        final firstPanel = tester.getRect(stats());
        expect(find.byType(AchievementBanner), findsOneWidget);
        expect(
          tester.getCenter(find.byType(WeeklyCalendarCell).first).dy,
          lessThan(tester.getTopLeft(stats()).dy),
        );
        final dailyActions = tester.getRect(find.byType(ResultNavigation));
        await tester.tap(find.text('Replay'));
        await tester.pumpAndSettle();
        model.addElapsedForTest(const Duration(seconds: 5));
        await solve();
        await capture(
          'daily-replay',
          find.descendant(of: stats(), matching: find.text('0')),
        );
        expect(model.completionCoins, 0);
        expect(tester.getRect(stats()), firstPanel);
        expect(tester.getRect(find.byType(ResultNavigation)), dailyActions);
        model.close();
        await mount(const StreakView());
        await capture('active-streak', find.text('Current streak'));
        expect(await model.buyFreeze(), isTrue);
        date = date.add(const Duration(days: 2));
        model.refreshDate();
        expect(model.streak.days['2026-11-24'], 'protected');
        await capture('frozen-streak', find.byType(WeeklyCalendarCell));

        await mount(const PlayGamesView());
        await capture('claimable-achievement', find.text('Claim'));
        await tester.tap(find.text('Claim').first);
        await tester.pumpAndSettle();
        await capture('claimed-achievement', find.text('Reward claimed'));

        model.selectAttackMinutes(1);
        expect(await model.openAttack(), isTrue);
        await mount(const PuzzleView());
        await capture('time-attack-gameplay', find.text('Score '));
        tick += 14000;
        await solve();
        tick += 60000;
        model.refreshAttackClock();
        await capture('time-attack-results', find.text('New personal best!'));
        expect(find.byType(GameNavigation), findsNothing);
        expect(tester.getRect(find.byType(ResultNavigation)), dailyActions);
        expect(find.text('Coins earned'), findsOneWidget);
        final play = find.widgetWithText(GameButton, 'Play again');
        final card = find
            .ancestor(of: play, matching: find.byType(GameCard))
            .first;
        final inner = tester.getRect(play);
        final outer = tester.getRect(card);
        expect(inner.left, greaterThan(outer.left));
        expect(inner.top, greaterThan(outer.top));
        expect(
          outer.right - inner.right,
          closeTo(inner.left - outer.left, .01),
        );

        await tester.tap(play);
        await tester.pumpAndSettle();
        tick += 14000;
        await solve();
        tick += 60000;
        model.refreshAttackClock();
        await capture('time-attack-repeat', find.text('Previous best'));
        expect(find.text('Run complete'), findsNothing);
        expect(find.text('New personal best!'), findsNothing);
        expect(find.byType(GameNavigation), findsNothing);

        final store = MemoryKeyValueStore();
        final cloud = CloudSyncService(
          provider: FakeCloudSaves(store: store, key: 'recovery'),
          store: store,
          prefix: 'recovery',
          snapshot: model.snapshotMap,
          apply: (_) async => true,
          isOnline: () => true,
          isDeviceSaveReadable: () => false,
          now: () => date,
        );
        await cloud.signIn();
        await mount(const SettingsView(), cloud: cloud);
        final entry = find.byKey(const ValueKey('cloud-save-entry'));
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await capture(
          'cloud-recovery',
          find.textContaining('restore a cloud save'),
        );
        await tester.tap(find.byKey(const ValueKey('cloud-restore')));
        await capture(
          'cloud-restore-confirmation',
          find.text('Restore from cloud?'),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        cloud.dispose();
        await model.flush();
        model.dispose();
      },
    );
  }
  testWidgets('screenshot-only states', (tester) async {
    if (_captureDir == null) return;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final ads = AdService();
    final billing = BillingService(persist: (_) async => true);
    final key = GlobalKey();
    final model = AppModel(
      storage: MemoryStorage(),
      debugTools: true,
      snapshot: {
        // Fund the research purchase shown in the artwork captures.
        'ledger': [
          {
            'id': 'fixture',
            'label': 'Fixture',
            'amount': 95,
            'at': '2026-11-23T00:00:00Z',
          },
        ],
        'progressionBoot': 7,
        'progression': {
          'inventory': {Boost.doubleTen.name: 1},
        },
        'results': {
          'levels/1': {'milliseconds': 57000, 'hints': 0},
        },
        'playStreak': {
          'count': 2,
          'longest': 2,
          'first': '2026-11-23',
          'lastEarned': '2026-11-24',
          'checkedThrough': '2026-11-24',
          'days': {'2026-11-23': 'played', '2026-11-24': 'played'},
        },
      },
      today: () => DateTime.utc(2026, 11, 27),
      bootTime: () => (boot: 7, milliseconds: 100),
    )..setHaptics(false);

    Future<void> mount(Widget view) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_shell(key, model, ads, billing, view));
      if (view is FortuneView) {
        await tester.runAsync(loadFortuneCatalog);
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name, String evidence) async {
      await tester.pumpAndSettle();
      expect(find.text(evidence), findsWidgets, reason: name);
      await _snap(tester, key, name);
      expect(tester.takeException(), isNull);
    }

    await mount(const StreakView());
    await capture('streak-recovery', 'Streak to recover');
    await mount(const DeveloperView());
    await capture('developer-dashboard', 'Developer dashboard');
    await tester.scrollUntilVisible(
      find.text('Premium entitlements'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(DeveloperView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await capture('debug-premium-entitlements', 'Premium entitlements');
    await mount(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => openLevelOneDemo(context),
            child: const Text('Open tutorial'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open tutorial'));
    await capture('initial-tutorial', 'Draw one continuous route');
    for (final mechanic in MechanicTutorial.values) {
      await mount(
        MechanicTutorialView(
          mechanic: mechanic,
          onAcknowledge: (_) async => true,
        ),
      );
      await capture('mechanic-${mechanic.id}', 'New mechanic');
    }
    await mount(
      MechanicTutorialView(
        mechanic: MechanicTutorial.walls,
        onAcknowledge: (_) async => true,
      ),
    );
    final tutorialGrid = tester.getRect(
      find.byKey(const ValueKey('puzzle-grid')),
    );
    final tutorialSide = tutorialGrid.width / 3;
    Offset tutorialCell(int cell) =>
        tutorialGrid.topLeft +
        Offset((cell % 3 + .5) * tutorialSide, (cell ~/ 3 + .5) * tutorialSide);
    final tutorialDrag = await tester.startGesture(tutorialCell(0));
    await tutorialDrag.moveTo(tutorialCell(1));
    await tester.pump();
    await capture(
      'tutorial-wall-rejection',
      'Go around the wall through the tiles below.',
    );
    for (final cell in [0, 3, 6, 7, 4]) {
      await tutorialDrag.moveTo(tutorialCell(cell));
      await tester.pump();
    }
    await capture(
      'tutorial-wall-demonstrated',
      'You found a way around. Finish the puzzle.',
    );
    await tutorialDrag.up();

    await model.activateBoost(Boost.doubleTen);
    await mount(const ProgressionView(boosts: true));
    await capture('active-boost-countdown', 'Active');
    await tester.tap(find.byKey(const ValueKey('boost-cancel-doubleTen')));
    await tester.pumpAndSettle();
    await capture('boost-stop-confirmation', 'Stop Quick Charge?');
    await tester.tap(find.text('Keep boost'));
    await tester.pumpAndSettle();

    await mount(const ProgressionView());
    final magnetRow = find.byKey(const ValueKey('research-magnet'));
    await tester.tap(
      find.descendant(of: magnetRow, matching: find.byType(GameButton)).first,
    );
    await tester.pumpAndSettle();
    await capture('research-purchased-rank', 'Rank 1 / 10');
    model.progression.ranks[Research.magnet.name] = Research.magnet.limit - 1;
    await mount(const ProgressionView());
    await capture('research-mastery', 'Double increase on the next rank');
    model.progression.ranks[Research.magnet.name] = Research.magnet.limit;
    await mount(const ProgressionView());
    await capture('research-max-rank', 'Max rank');

    await mount(const PlayGamesView());
    await capture('achievement-claim-ready', 'Claim');
    await tester.tap(find.text('Claim').first);
    await tester.pumpAndSettle();
    await capture('achievement-claimed', 'Reward claimed');

    await mount(const FortuneView());
    await tester.tap(find.byKey(const ValueKey('wheel-spin')));
    await tester.pumpAndSettle();
    await capture('wheel-reward-credited', 'Coins added to your balance');

    await mount(const StoreView(section: StoreSection.premium));
    await tester.scrollUntilVisible(
      find.text('Purchase details'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Purchase details'));
    await capture('premium-purchase-details', 'Purchase details');
    expect(await model.setDebugPremium(Capability.values.toSet()), isTrue);
    await mount(const StoreView(section: StoreSection.premium));
    await capture('premium-entitlements-granted', 'Premium');
    expect(await model.setDebugPremium({}), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
    ads.dispose();
    billing.dispose();
  });

  test('Journey repeats its 36 chapter compositions after 900 levels', () {
    expect(journeyCycleChapters * chapterSize, 900);
    expect(JourneyPanel.values, hasLength(9));
    for (var column = 0; column < journeySceneCount; column++) {
      final treatments = JourneyPanel.values
          .where((p) => p.column == column)
          .map((p) => (p.mirrored, p.zoom, p.focusY))
          .toSet();
      expect(treatments, hasLength(3));
    }
    for (final biome in BiomeKind.values) {
      final layouts = <String>{};
      final trails = <JourneyTrail>{};
      final views = List.generate(journeySceneCount, (_) => <JourneyPanel>{});
      for (var visit = 0; visit < journeyVariants; visit++) {
        final chapter = biome.index + visit * BiomeKind.values.length;
        final panels = List.generate(
          journeySceneCount,
          (i) => journeyPanel(chapter, i),
        );
        expect(panels.map((p) => p.column), unorderedEquals([0, 1, 2]));
        expect(layouts.add(panels.join()), isTrue);
        expect(trails.add(journeyLayout(chapter).trail), isTrue);
        expect(
          journeyLayout(chapter + journeyCycleChapters),
          same(journeyLayout(chapter)),
        );
        for (final (i, panel) in panels.indexed) {
          expect(views[i].add(panel), isTrue);
          expect(journeyPanel(chapter + journeyCycleChapters, i), panel);
        }
      }
    }
  });

  testWidgets('Journey terrain renders every section and rotates on return', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 990));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();
    final model = AppModel(
      storage: MemoryStorage(),
      snapshot: {'highestUnlocked': 1225},
    );
    final ads = AdService();
    final billing = BillingService(persist: (_) async => true);
    addTearDown(model.dispose);
    addTearDown(ads.dispose);
    addTearDown(billing.dispose);
    final cache = GameAssetCache.instance;
    await tester.runAsync(cache.preloadBiomes);
    expect(cache.imageFor(journeyRiverPath), isNotNull);
    expect(cache.imageFor(journeyTimberPath), isNotNull);
    expect(cache.imageFor(journeyStonePath), isNotNull);
    await tester.pumpWidget(
      _shell(key, model, ads, billing, const CampaignJourneyView()),
    );
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(find.byType(ListView).first);
    final scroll = list.controller!;
    final landmarks = <String>{};
    for (final biome in BiomeKind.values) {
      final atlas = cache.imageFor(journeyTerrainPath(biome))!;
      expect(atlas.width * 2, atlas.height * journeySceneCount);
      for (var visit = 0; visit < journeyVariants; visit++) {
        final chapter = visit * BiomeKind.values.length + biome.index;
        for (var section = 0; section < journeySceneCount; section++) {
          final panel = journeyPanel(chapter, section).column;
          final scene = journeyScenes(biome)[panel];
          if (visit == 0) {
            expect(landmarks.add(scene.landmark), isTrue);
            expect(cache.imageFor(scene.landmark), isNotNull);
            expect(cache.imageFor(scene.prop), isNotNull);
          }
          final rows = (chapterSize + 2) ~/ journeySceneCount;
          final middle = rows * section + rows ~/ 2;
          if (biome == BiomeKind.ocean) {
            expect(
              journeyLandmarkPath(chapter * chapterSize + middle),
              scene.landmark,
            );
          }
          final center =
              (chapter * (chapterSize + 2) + middle + .5) * list.itemExtent!;
          scroll.jumpTo(
            (center - scroll.position.viewportDimension / 2).clamp(
              0.0,
              double.infinity,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text(chapterName(chapter)), findsOneWidget);
          await _snap(
            tester,
            key,
            visit == 0
                ? 'terrain-${biome.name}-$section'
                : 'terrain-${biome.name}-$visit-$section',
          );
        }
      }
    }
    // Reverse direction while the previous fling is still moving.
    for (final dy in [180.0, -180.0, 180.0, -180.0]) {
      final before = scroll.offset;
      await tester.fling(find.byType(ListView).first, Offset(0, dy), 6500);
      await tester.pump(const Duration(milliseconds: 120));
      expect((scroll.offset - before) * dy, greaterThan(0));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    // Chapter 49 bends toward the opposite shore from chapter 1.
    scroll.jumpTo(
      (48 * 27 + 5.5) * list.itemExtent! -
          scroll.position.viewportDimension / 2,
    );
    await tester.pumpAndSettle();
    expect(find.text('1205'), findsOneWidget);
    await _snap(tester, key, 'coast-chapter-49');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  final screenThemes = {
    ..._themes,
    for (final theme in PathwiseTheme.values)
      if (!_themes.containsValue(theme)) theme.name: theme,
  };
  for (final MapEntry(key: label, value: theme) in screenThemes.entries) {
    testWidgets('every screen renders cleanly on the $label theme', (
      tester,
    ) async {
      await _screens(
        tester,
        theme: theme,
        label: label,
        size: const Size(390, 844),
      );
    });
  }

  for (final theme in PathwiseTheme.values) {
    testWidgets('achievement screen on ${theme.name}', (tester) async {
      await _screens(
        tester,
        theme: theme,
        label: theme.name,
        size: const Size(390, 844),
        only: {'achievements'},
      );
    });
  }

  for (final (name, size, scale) in [
    ('small', const Size(360, 640), 1.0),
    ('large', const Size(430, 932), 1.0),
    ('text', const Size(360, 640), 1.5),
    ('tiny', const Size(320, 568), 1.0),
    ('tablet', const Size(800, 1000), 1.0),
    ('cover', const Size(320, 840), 1.15),
    ('fold', const Size(720, 740), 1.0),
    ('landscape', const Size(844, 390), 1.0),
    ('large tablet', const Size(1280, 800), 1.25),
  ]) {
    testWidgets('key screens fit the $name viewport', (tester) async {
      await _screens(
        tester,
        theme: PathwiseTheme.field,
        label: 'field-$name',
        size: size,
        textScale: scale,
        only: {
          'home',
          'level-completion',
          'puzzle',
          'achievements',
          'store-themes',
          'store-tips',
          'store-coins',
          'store-hints',
          'store-upgrades',
          'research',
          'journey',
          'boosts',
          'wheel',
        },
      );
    });
  }

  testWidgets('every tip renders on every theme and forms a contact sheet', (
    tester,
  ) async {
    expect(PathTip.values.length, 19);
    await tester.binding.setSurfaceSize(const Size(760, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final MapEntry(key: label, value: theme) in _themes.entries) {
      final palette = BoardPalette.palettes[theme]!;
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: palette.canvas,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final tip in PathTip.values)
                      SizedBox(
                        width: 130,
                        child: Column(
                          children: [
                            Container(
                              width: 120,
                              height: 120,
                              color: palette.surface,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Container(
                                    width: 46,
                                    height: 120,
                                    decoration: BoxDecoration(
                                      color: palette.route,
                                      borderRadius: BorderRadius.circular(23),
                                    ),
                                  ),
                                  TipArtwork(tip: tip, palette: palette),
                                ],
                              ),
                            ),
                            Text(
                              tip.label,
                              style: TextStyle(
                                color: palette.ink,
                                fontSize: 12,
                                fontFamily: 'Bricolage',
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: label);
      await _snap(tester, key, 'tips-$label');
    }
  });
  testWidgets('the production artwork renders labeled inventory sheets', (
    tester,
  ) async {
    final field = BoardPalette.palettes[PathwiseTheme.field]!;
    Future<void> sheet(
      String name,
      List<(String, Widget)> entries, {
      BoardPalette? colors,
      int columns = 5,
      double width = 150,
      double height = 86,
    }) async {
      final palette = colors ?? field;
      final key = GlobalKey();
      final rows = (entries.length / columns).ceil();
      await tester.binding.setSurfaceSize(
        Size(columns * width + 32, rows * (height + 52) + 32),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: palette.theme,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: GridView.count(
                  crossAxisCount: columns,
                  mainAxisExtent: height + 52,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (final (label, art) in entries)
                      Column(
                        children: [
                          SizedBox(
                            height: height,
                            child: Center(child: art),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            style: const TextStyle(fontSize: 14),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: name);
      await _snap(tester, key, name);
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    await sheet(
      'controls',
      [
        for (final icon in PathGlyph.values)
          (
            icon.name,
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PathIcon(icon, size: 36, color: field.ink),
                const SizedBox(width: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: field.route,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(7),
                    child: PathIcon(icon, size: 22, color: field.onRoute),
                  ),
                ),
              ],
            ),
          ),
      ],
      columns: 6,
      width: 118,
      height: 44,
    );
    await sheet('resources', [
      for (final kind in SemanticAsset.values)
        (kind.name, SemanticAssetImage(kind, size: 54)),
    ], columns: 5);
    await sheet('boost-art', [
      for (final boost in Boost.values)
        (
          '${boost.multiplier}× · ${boost.minutes} min',
          SemanticAssetImage(semanticAssetForBoost(boost), size: 62),
        ),
    ], columns: 4);
    await sheet(
      'theme-backgrounds',
      [
        for (final theme in PathwiseTheme.values)
          (
            theme.label,
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                themeBackground(theme),
                height: 90,
                width: 280,
                fit: BoxFit.cover,
              ),
            ),
          ),
      ],
      columns: 2,
      width: 340,
      height: 110,
    );
    await sheet('mystery-silhouettes', [
      for (final (index, tip) in PathTip.values.skip(1).indexed)
        (
          'Unknown ${index + 1}',
          SizedBox.square(
            dimension: 62,
            child: TipArtwork(tip: tip, palette: field, concealed: true),
          ),
        ),
    ]);
    await sheet(
      'reward-illustrations',
      [
        for (final kind in [
          SemanticAsset.coinPackSilver,
          SemanticAsset.mysteryDiscovery,
          SemanticAsset.supplyCrate,
          SemanticAsset.premium,
        ])
          (kind.name, SemanticAssetImage(kind, size: 96)),
      ],
      columns: 4,
      height: 106,
    );
    for (final theme in [
      PathwiseTheme.field,
      PathwiseTheme.blackwater,
      PathwiseTheme.signal,
    ]) {
      final palette = BoardPalette.palettes[theme]!;
      final model = _model(theme);
      await model.open(const PuzzleId.level(1));
      model.begin(0);
      for (final (step, pose) in [
        (1, 'horizontal'),
        (2, 'checkpoint'),
        (5, 'corner-vertical'),
      ]) {
        model.step(step);
        await sheet(
          'board-${theme.name}-$pose',
          [
            for (final tip in PathTip.values)
              (
                tip.label,
                SizedBox.square(
                  dimension: 216,
                  child: PuzzleBoard(
                    model: model,
                    puzzle: fixture().puzzle,
                    palette: palette,
                    tipStyle: tip,
                  ),
                ),
              ),
          ],
          colors: palette,
          columns: 5,
          width: 224,
          height: 216,
        );
      }
      model.end();
      await tester.pumpWidget(const SizedBox.shrink());
      await model.flush();
      model.dispose();
    }
    for (final theme in [PathwiseTheme.field, PathwiseTheme.blackwater]) {
      final palette = BoardPalette.palettes[theme]!;
      for (final (direction, name) in ['right', 'down', 'left', 'up'].indexed) {
        int rotate(int cell) {
          for (var step = 0; step < direction; step++) {
            cell = (cell % 3) * 3 + 2 - cell ~/ 3;
          }
          return cell;
        }

        final solution = [4, 5, 2, 1, 0, 3, 6, 7, 8].map(rotate).toList();
        final board = Puzzle(
          3,
          [solution.first, solution.last],
          walls: [(4, rotate(1)), (4, rotate(3)), (4, rotate(7))],
        );
        final model = AppModel(
          storage: MemoryStorage(),
          snapshot: {
            'mechanicTutorials': {'walls': 'completed'},
          },
          loader: (_) async => VerifiedPuzzle(board, solution),
        );
        await model.open(const PuzzleId.level(1));
        expect(model.canStep(solution[1]), isTrue);
        await sheet(
          'board-${theme.name}-rest-$name',
          [
            for (final tip in PathTip.values)
              (
                tip.label,
                SizedBox.square(
                  dimension: 216,
                  child: PuzzleBoard(
                    model: model,
                    puzzle: board,
                    palette: palette,
                    tipStyle: tip,
                  ),
                ),
              ),
          ],
          colors: palette,
          columns: 5,
          width: 224,
          height: 216,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        model.dispose();
      }
    }
  });
}
