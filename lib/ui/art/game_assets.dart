import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/mechanic_tutorials.dart';
import '../../model/journey.dart' show chapterFor, chapterSize;
import '../../model/native_achievements.dart';
import '../../model/path_tips.dart';
import '../../model/progression.dart';
import '../../model/user_preferences.dart';

import 'semantic_asset.dart';

export 'semantic_asset.dart';

enum BiomeKind { ocean, forest, winter, desert }

BiomeKind biomeForChapter(int chapter) =>
    BiomeKind.values[chapter % BiomeKind.values.length];

/// Each horizontal atlas holds three portrait scenes. Keep the artwork for
/// each scene together so the painter and the preload cache agree.
const journeyTimberPath = 'assets/art/journey/bridge_wood.webp';
const journeyStonePath = 'assets/art/journey/bridge_stone.webp';
const journeyRiverPath = 'assets/art/journey/river_terrain.webp';
const journeySceneCount = 3;
const journeyPalmPath = 'assets/art/journey/prop_ocean_palm.webp';
const journeyShellsPath = 'assets/art/journey/prop_ocean_shells.webp';

typedef JourneyScene = ({String landmark, String prop});

List<JourneyScene> journeyScenes(BiomeKind biome) => switch (biome) {
  BiomeKind.ocean => const [
    (
      landmark: 'assets/art/journey/iso_ocean_cove.png',
      prop: journeyShellsPath,
    ),
    (landmark: 'assets/art/journey/iso_ocean_boat.webp', prop: journeyPalmPath),
    (
      landmark: 'assets/art/journey/iso_ocean_beacon.webp',
      prop: journeyShellsPath,
    ),
  ],
  BiomeKind.forest => const [
    (
      landmark: 'assets/art/journey/iso_forest_grove.png',
      prop: 'assets/art/journey/prop_forest_mushroom.webp',
    ),
    (
      landmark: 'assets/art/journey/iso_forest_cottage.webp',
      prop: 'assets/art/journey/prop_forest_rocks.webp',
    ),
    (
      landmark: 'assets/art/journey/iso_forest_mill.webp',
      prop: 'assets/art/journey/prop_forest_trees.png',
    ),
  ],
  BiomeKind.winter => const [
    (
      landmark: 'assets/art/journey/iso_winter_glacier.png',
      prop: 'assets/art/journey/prop_winter_pine.webp',
    ),
    (
      landmark: 'assets/art/journey/iso_winter_snowman.webp',
      prop: 'assets/art/journey/prop_winter_ice.webp',
    ),
    (
      landmark: 'assets/art/journey/iso_winter_cabin.webp',
      prop: 'assets/art/journey/prop_winter_sled.webp',
    ),
  ],
  BiomeKind.desert => const [
    (
      landmark: 'assets/art/journey/iso_desert_mesa.png',
      prop: 'assets/art/journey/prop_desert_plant.webp',
    ),
    (
      landmark: 'assets/art/journey/iso_desert_temple.webp',
      prop: 'assets/art/journey/prop_desert_cactus.webp',
    ),
    (
      landmark: 'assets/art/journey/iso_desert_oasis.webp',
      prop: 'assets/art/journey/prop_desert_plant.webp',
    ),
  ],
};

String journeyLandmarkPath(int level) {
  final chapter = chapterFor(level);
  final biome = biomeForChapter(chapter);
  if (biome != BiomeKind.ocean) return journeyScenes(biome).first.landmark;
  final slot = level - chapter * chapterSize;
  final section = slot ~/ ((chapterSize + 2) ~/ journeySceneCount);
  return journeyScenes(biome)[journeyPanel(chapter, section).column].landmark;
}

// Nine visits per biome, four biomes and 25 levels per chapter.
const journeyViewsPerBackground = 3;
const journeyVariants = journeySceneCount * journeyViewsPerBackground;
final journeyCycleChapters = journeyVariants * BiomeKind.values.length;

enum JourneyTrail {
  shorelineCove,
  forestClearing,
  steppedRidge,
  canyonPass,
  glacialBridge,
  ruinTerrace,
  lowFord,
  highTraverse,
  twinFalls,
}

/// The three columns of each atlas, with framing anchored to the painted
/// details. Reflections affect the terrain only, never labels or buildings.
enum JourneyPanel {
  a(0),
  b(1),
  c(2),
  aWest(0, mirrored: true),
  bWest(1, mirrored: true),
  cWest(2, mirrored: true),
  aTop(0, zoom: 1.15, focusY: -1),
  bFoot(1, mirrored: true, zoom: 1.15, focusY: 1),
  cFoot(2, mirrored: true, zoom: 1.12, focusY: 1);

  const JourneyPanel(
    this.column, {
    this.mirrored = false,
    this.zoom = 1,
    this.focusY = 0,
  });
  final int column;
  final bool mirrored;
  final double zoom;
  final double focusY;
}

class JourneyLayout {
  const JourneyLayout(this.trail, this.base, this.middle, this.summit);
  final JourneyTrail trail;
  final JourneyPanel base, middle, summit;
  JourneyPanel panel(int section) => switch (section) {
    0 => base,
    1 => middle,
    2 => summit,
    _ => throw RangeError.index(section, [base, middle, summit]),
  };
}

/// Each row follows the trail from its entrance to the chapter treasure.
const _layouts = <BiomeKind, List<JourneyLayout>>{
  // Beach, tide pools, dunes. Keep broad surf on the outside of bends.
  BiomeKind.ocean: [
    JourneyLayout(.shorelineCove, .a, .bWest, .c),
    JourneyLayout(.lowFord, .b, .cWest, .aWest),
    JourneyLayout(.steppedRidge, .c, .aTop, .b),
    JourneyLayout(.highTraverse, .aWest, .cFoot, .bFoot),
    JourneyLayout(.forestClearing, .bFoot, .a, .cWest),
    JourneyLayout(.canyonPass, .cWest, .b, .a),
    JourneyLayout(.twinFalls, .aTop, .bFoot, .cFoot),
    JourneyLayout(.ruinTerrace, .bWest, .c, .aTop),
    JourneyLayout(.glacialBridge, .cFoot, .aWest, .bWest),
  ],
  // Fern glade, tree roots, mill stream. Frame the stream beside crossings.
  BiomeKind.forest: [
    JourneyLayout(.ruinTerrace, .a, .b, .c),
    JourneyLayout(.forestClearing, .b, .c, .aTop),
    JourneyLayout(.twinFalls, .c, .aWest, .bFoot),
    JourneyLayout(.steppedRidge, .bFoot, .a, .cWest),
    JourneyLayout(.lowFord, .cWest, .bFoot, .a),
    JourneyLayout(.highTraverse, .aTop, .cWest, .b),
    JourneyLayout(.glacialBridge, .cFoot, .aTop, .bWest),
    JourneyLayout(.shorelineCove, .aWest, .bWest, .cFoot),
    JourneyLayout(.canyonPass, .bWest, .cFoot, .aWest),
  ],
  // Pines, frozen pools, crystal banks. Alternate open snow and ice crossings.
  BiomeKind.winter: [
    JourneyLayout(.glacialBridge, .a, .b, .c),
    JourneyLayout(.steppedRidge, .cWest, .aTop, .bWest),
    JourneyLayout(.highTraverse, .b, .cFoot, .aTop),
    JourneyLayout(.forestClearing, .aWest, .c, .bFoot),
    JourneyLayout(.twinFalls, .bFoot, .a, .cWest),
    JourneyLayout(.ruinTerrace, .c, .bWest, .a),
    JourneyLayout(.lowFord, .aTop, .bFoot, .cFoot),
    JourneyLayout(.canyonPass, .cFoot, .aWest, .b),
    JourneyLayout(.shorelineCove, .bWest, .cWest, .aWest),
  ],
  // Cactus ledges, fallen columns, oasis. Place the upper pool near stone spans.
  BiomeKind.desert: [
    JourneyLayout(.canyonPass, .a, .b, .c),
    JourneyLayout(.ruinTerrace, .b, .c, .aWest),
    JourneyLayout(.shorelineCove, .c, .aTop, .b),
    JourneyLayout(.twinFalls, .bWest, .a, .cFoot),
    JourneyLayout(.steppedRidge, .aTop, .cWest, .bFoot),
    JourneyLayout(.glacialBridge, .cFoot, .bWest, .a),
    JourneyLayout(.forestClearing, .bFoot, .cFoot, .aTop),
    JourneyLayout(.lowFord, .cWest, .aWest, .bWest),
    JourneyLayout(.highTraverse, .aWest, .bFoot, .cWest),
  ],
};

JourneyLayout journeyLayout(int chapter) {
  final visit = chapter ~/ BiomeKind.values.length;
  return _layouts[biomeForChapter(chapter)]![visit % journeyVariants];
}

JourneyPanel journeyPanel(int chapter, int section) =>
    journeyLayout(chapter).panel(section);

String journeyTerrainPath(BiomeKind biome) => switch (biome) {
  BiomeKind.ocean => 'assets/art/journey/ocean_terrain.webp',
  BiomeKind.forest => 'assets/art/journey/forest_terrain.webp',
  BiomeKind.winter => 'assets/art/journey/winter_terrain.webp',
  BiomeKind.desert => 'assets/art/journey/desert_terrain.webp',
};

final journeyPropPaths = <String>{
  journeyRiverPath,
  journeyTimberPath,
  journeyStonePath,
  for (final biome in BiomeKind.values)
    for (final scene in journeyScenes(biome)) ...[scene.landmark, scene.prop],
  'assets/art/journey/prop_signpost.webp',
  'assets/art/journey/iso_platform_completed.png',
  'assets/art/journey/iso_platform_current.png',
  'assets/art/journey/iso_platform_locked.png',
  'assets/art/journey/iso_pedestal.png',
  'assets/art/journey/iso_ruin_terrace.png',
};

String tipAssetPath(PathTip tip) => 'assets/art/tips/${tip.name}.webp';

SemanticAsset semanticAssetForResearch(Research research) => switch (research) {
  Research.magnet => SemanticAsset.researchMagnet,
  Research.golden => SemanticAsset.researchGolden,
  Research.fortune => SemanticAsset.researchFortune,
  Research.mastery => SemanticAsset.researchMastery,
  Research.hunter => SemanticAsset.researchHunter,
  Research.collector => SemanticAsset.researchCollector,
  Research.efficiency => SemanticAsset.researchEfficiency,
  Research.savings => SemanticAsset.researchSavings,
  Research.momentum => SemanticAsset.researchMomentum,
  Research.specialist => SemanticAsset.researchSpecialist,
  Research.tuning => SemanticAsset.researchTuning,
  Research.procurement => SemanticAsset.researchProcurement,
  Research.scout => SemanticAsset.researchScout,
};

SemanticAsset semanticAssetForBoost(Boost boost) => switch (boost) {
  Boost.doubleTen => SemanticAsset.boostQuickCharge,
  Boost.doubleSixty => SemanticAsset.boostEndurance,
  Boost.tripleFifteen => SemanticAsset.boostPowerSurge,
  Boost.quadrupleTen => SemanticAsset.boostRoyalRush,
};

SemanticAsset semanticAssetForMechanic(MechanicTutorial mechanic) =>
    switch (mechanic) {
      MechanicTutorial.walls => SemanticAsset.mechanicWalls,
      MechanicTutorial.ice => SemanticAsset.mechanicIce,
      MechanicTutorial.gate => SemanticAsset.mechanicGate,
      MechanicTutorial.portal => SemanticAsset.mechanicPortal,
    };

/// Coin pack product ID to its artwork. Unknown IDs get the plain coin.
SemanticAsset semanticAssetForCoinPack(String productId) => switch (productId) {
  'pathwise_coins_500' => SemanticAsset.coinPackStarter,
  'pathwise_coins_1250' => SemanticAsset.coinPackBronze,
  'pathwise_coins_3000' => SemanticAsset.coinPackSilver,
  'pathwise_coins_7500' => SemanticAsset.coinPackGold,
  'pathwise_coins_18000' => SemanticAsset.coinPackDiamond,
  _ => SemanticAsset.coin,
};

/// Display groups for the native achievements. Only groups that contain a
/// visible achievement are offered as filters.
enum AchievementGroup {
  campaign('Campaign'),
  stars('Stars'),
  hintFree('Hint-free'),
  precision('Precision'),
  daily('Daily'),
  timeAttack('Time Attack'),
  research('Research'),
  collection('Collection'),
  supplies('Supplies');

  const AchievementGroup(this.label);
  final String label;
}

AchievementGroup achievementGroupFor(AchievementMetric metric) =>
    switch (metric) {
      AchievementMetric.solves => AchievementGroup.campaign,
      AchievementMetric.threeStar => AchievementGroup.stars,
      AchievementMetric.hintFree => AchievementGroup.hintFree,
      AchievementMetric.precision => AchievementGroup.precision,
      AchievementMetric.daily => AchievementGroup.daily,
      AchievementMetric.attackFinished ||
      AchievementMetric.attackScore => AchievementGroup.timeAttack,
      AchievementMetric.research => AchievementGroup.research,
      AchievementMetric.themes ||
      AchievementMetric.tips => AchievementGroup.collection,
      AchievementMetric.crates => AchievementGroup.supplies,
    };

/// Normalized visible vertical bounds `(top, bottom)` inside each 200x200 tip
/// WebP (excluding transparent padding) so bottom-to-top discovery reveals map
/// directly to the visible collectible height.
const tipVisibleVerticalBounds = <PathTip, (double, double)>{
  PathTip.classic: (0.050, 0.945),
  PathTip.bee: (0.015, 0.980),
  PathTip.cat: (0.080, 0.920),
  PathTip.crystal: (0.050, 0.950),
  PathTip.dog: (0.070, 0.930),
  PathTip.dragon: (0.015, 0.985),
  PathTip.flame: (0.010, 0.990),
  PathTip.fox: (0.010, 0.990),
  PathTip.frog: (0.090, 0.910),
  PathTip.ghost: (0.045, 0.950),
  PathTip.panda: (0.010, 0.980),
  PathTip.penguin: (0.050, 0.950),
  PathTip.phoenix: (0.010, 0.985),
  PathTip.rabbit: (0.020, 0.975),
  PathTip.robot: (0.010, 0.985),
  PathTip.rocket: (0.030, 0.970),
  PathTip.star: (0.035, 0.955),
  PathTip.turtle: (0.060, 0.935),
  PathTip.ufo: (0.090, 0.905),
};

/// Asynchronous decoded [ui.Image] cache for high-frequency [CustomPainter]s
/// such as the live gameplay board tip layer.
final class GameAssetCache extends ChangeNotifier {
  GameAssetCache._();
  static final instance = GameAssetCache._();

  final _images = <String, ui.Image>{};
  final _loading = <String, Future<void>>{};

  ui.Image? imageFor(String assetPath) {
    final cached = _images[assetPath];
    if (cached != null) return cached;
    unawaited(_ensureLoaded(assetPath));
    return null;
  }

  // Start alongside storage and catalogue I/O. Both gate states must be
  // ready before input because collecting a key changes them mid-drag.
  Future<void> preloadBoard() => Future.wait([
    for (final art in const [
      SemanticAsset.boardStone,
      SemanticAsset.boardGold,
      SemanticAsset.boardIvory,
      SemanticAsset.boardJade,
      SemanticAsset.boardKey,
      SemanticAsset.boardLock,
      SemanticAsset.boardUnlocked,
      SemanticAsset.boardPortal,
      SemanticAsset.mechanicIce,
    ])
      _ensureLoaded(art.path),
  ]);

  Future<void> preloadTip(PathTip tip) => _ensureLoaded(tipAssetPath(tip));

  Future<void> preloadCoin() async {
    const coinPath = 'assets/art/resources/coin.webp';
    if (!_images.containsKey(coinPath)) {
      await _ensureLoaded(coinPath, targetWidth: 96, targetHeight: 96);
    }
  }

  /// Decodes the shared Journey terrains and props ahead of rendering.
  Future<void> preloadBiomes() => Future.wait([
    for (final biome in BiomeKind.values)
      if (!_images.containsKey(journeyTerrainPath(biome)))
        _ensureLoaded(journeyTerrainPath(biome)),
    for (final prop in journeyPropPaths)
      if (!_images.containsKey(prop)) _ensureLoaded(prop),
  ]);

  /// Warms only the scenery around the chapter that will be visible.
  Future<void> preloadJourneyChapter(int chapter) {
    final biomes = <BiomeKind>{
      for (final index in [chapter - 1, chapter, chapter + 1])
        if (index >= 0) BiomeKind.values[index % BiomeKind.values.length],
    };
    final paths = <String>{
      journeyRiverPath,
      journeyTimberPath,
      journeyStonePath,
      for (final biome in biomes) journeyTerrainPath(biome),
      'assets/art/journey/iso_ruin_terrace.png',
      for (final biome in biomes)
        for (final scene in journeyScenes(biome)) ...[
          if (biome != BiomeKind.ocean) scene.landmark,
          scene.prop,
        ],
    };
    return Future.wait(paths.map(_ensureLoaded));
  }

  Future<void> _ensureLoaded(
    String path, {
    int? targetWidth,
    int? targetHeight,
  }) {
    if (_images.containsKey(path)) return Future.value();
    final existing = _loading[path];
    if (existing != null) return existing;
    final completer = Completer<void>();
    _loading[path] = completer.future;
    () async {
      try {
        await _load(path, targetWidth: targetWidth, targetHeight: targetHeight);
      } finally {
        if (identical(_loading[path], completer.future)) _loading.remove(path);
        completer.complete();
      }
    }();
    return completer.future;
  }

  /// Evicts Journey-specific terrain and prop textures when leaving the Journey
  /// screen so decoded bitmaps do not remain pinned across other views.
  int _journeyUsers = 0;
  void retainJourney() => _journeyUsers++;
  void releaseJourney() {
    assert(_journeyUsers > 0);
    if (--_journeyUsers == 0) evictJourneyAssets();
  }

  @visibleForTesting
  int get journeyImageCount => _images.keys.where(_isJourneyAsset).length;
  int _journeyGeneration = 0;
  int _revision = 0;
  int get revision => _revision;

  void evictJourneyAssets() {
    _journeyGeneration++;
    _revision++;
    // A new visit must not join a decode from the previous generation.
    _loading.removeWhere((path, _) => _isJourneyAsset(path));
    final keys = _images.keys.where(_isJourneyAsset).toList();
    for (final key in keys) {
      final image = _images.remove(key);
      image?.dispose();
    }
  }

  static bool _isJourneyAsset(String assetPath) =>
      assetPath.startsWith('assets/art/journey/') ||
      journeyPropPaths.contains(assetPath);

  Future<void> _load(
    String assetPath, {
    int? targetWidth,
    int? targetHeight,
  }) async {
    final generation = _isJourneyAsset(assetPath) ? _journeyGeneration : -1;
    try {
      final data = await rootBundle.load(assetPath);
      if (generation != -1 && generation != _journeyGeneration) return;
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      late final ui.FrameInfo frame;
      try {
        frame = await codec.getNextFrame();
      } finally {
        codec.dispose();
      }
      if (generation != -1 && generation != _journeyGeneration) {
        frame.image.dispose();
        return;
      }
      _images[assetPath] = frame.image;
      _revision++;
      notifyListeners();
    } catch (_) {
      // Headless unit tests without asset bundle fall back to vector painters.
    }
  }
}

String attackArtwork(int minutes) => switch (minutes) {
  1 => 'assets/art/ui/rank_attack1.webp',
  3 => 'assets/art/ui/rank_attack3.webp',
  5 => 'assets/art/ui/rank_attack5.webp',
  // Older saves can contain ten-minute runs.
  _ => 'assets/art/ui/timer.webp',
};

String themeBackground(PathwiseTheme theme) => switch (theme) {
  PathwiseTheme.field => 'assets/art/biomes/theme_field.webp',
  PathwiseTheme.oceanicBreeze => 'assets/art/biomes/theme_oceanic_breeze.webp',
  PathwiseTheme.canyon => 'assets/art/biomes/theme_canyon.webp',
  PathwiseTheme.glacier => 'assets/art/biomes/theme_glacier.webp',
  PathwiseTheme.sakura => 'assets/art/biomes/theme_sakura.webp',
  PathwiseTheme.royalVelvet => 'assets/art/biomes/theme_royal_velvet.webp',
  PathwiseTheme.crt => 'assets/art/biomes/theme_crt.webp',
  PathwiseTheme.gilded => 'assets/art/biomes/theme_gilded.webp',
  PathwiseTheme.citrusGrove => 'assets/art/biomes/theme_citrus_grove.webp',
  PathwiseTheme.blackwater => 'assets/art/biomes/theme_blackwater.webp',
  PathwiseTheme.terracotta => 'assets/art/biomes/theme_terracotta.webp',
  PathwiseTheme.forestMint => 'assets/art/biomes/theme_forest_mint.webp',
  PathwiseTheme.midnightSlate => 'assets/art/biomes/theme_midnight_slate.webp',
  PathwiseTheme.orchidNight => 'assets/art/biomes/theme_orchid_night.webp',
  PathwiseTheme.warmWalnut => 'assets/art/biomes/theme_warm_walnut.webp',
  PathwiseTheme.chalk => 'assets/art/biomes/theme_chalk.webp',
  PathwiseTheme.amoledCarbon => 'assets/art/biomes/theme_amoled_carbon.webp',
  PathwiseTheme.neon => 'assets/art/biomes/theme_neon.webp',
  PathwiseTheme.tidal => 'assets/art/biomes/theme_tidal.webp',
  PathwiseTheme.parchment => 'assets/art/biomes/theme_parchment.webp',
  PathwiseTheme.violet => 'assets/art/biomes/theme_violet.webp',
  PathwiseTheme.koi => 'assets/art/biomes/theme_koi.webp',
  PathwiseTheme.basinGold => 'assets/art/biomes/theme_basin_gold.webp',
  PathwiseTheme.copperSky => 'assets/art/biomes/theme_copper_sky.webp',
  PathwiseTheme.highPass => 'assets/art/biomes/theme_high_pass.webp',
  PathwiseTheme.emberGlow => 'assets/art/biomes/theme_ember_glow.webp',
  PathwiseTheme.signal => 'assets/art/biomes/theme_signal.webp',
};
