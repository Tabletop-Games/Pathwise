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

/// Maps each of the 27 themes to its corresponding illustrated environment.
BiomeKind biomeForTheme(PathwiseTheme theme) => switch (theme) {
  PathwiseTheme.oceanicBreeze ||
  PathwiseTheme.blackwater ||
  PathwiseTheme.midnightSlate ||
  PathwiseTheme.tidal ||
  PathwiseTheme.crt ||
  PathwiseTheme.neon => BiomeKind.ocean,
  PathwiseTheme.field ||
  PathwiseTheme.forestMint ||
  PathwiseTheme.koi ||
  PathwiseTheme.sakura ||
  PathwiseTheme.highPass => BiomeKind.forest,
  PathwiseTheme.glacier ||
  PathwiseTheme.chalk ||
  PathwiseTheme.amoledCarbon ||
  PathwiseTheme.royalVelvet ||
  PathwiseTheme.violet ||
  PathwiseTheme.orchidNight ||
  PathwiseTheme.signal => BiomeKind.winter,
  PathwiseTheme.terracotta ||
  PathwiseTheme.warmWalnut ||
  PathwiseTheme.canyon ||
  PathwiseTheme.parchment ||
  PathwiseTheme.gilded ||
  PathwiseTheme.emberGlow ||
  PathwiseTheme.citrusGrove ||
  PathwiseTheme.basinGold ||
  PathwiseTheme.copperSky => BiomeKind.desert,
};

String vistaAssetPath(BiomeKind biome) => switch (biome) {
  BiomeKind.ocean => 'assets/art/biomes/ocean_vista.webp',
  BiomeKind.forest => 'assets/art/biomes/forest_vista.webp',
  BiomeKind.winter => 'assets/art/biomes/winter_vista.webp',
  BiomeKind.desert => 'assets/art/biomes/desert_vista.webp',
};

String biomeAssetPath(BiomeKind biome) => switch (biome) {
  BiomeKind.ocean => 'assets/art/biomes/ocean.webp',
  BiomeKind.forest => 'assets/art/biomes/forest.webp',
  BiomeKind.winter => 'assets/art/biomes/winter.webp',
  BiomeKind.desert => 'assets/art/biomes/desert.webp',
};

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
  return journeyScenes(biome)[journeyPanel(chapter, section).index].landmark;
}

// Nine visits per biome, four biomes and 25 levels per chapter.
const journeyVariants = 9;
final journeyCycleChapters = journeyVariants * BiomeKind.values.length;

typedef JourneyPanel = ({int index, bool mirrored, double zoom, double focusY});

/// Read bottom to top. Use each painting once per chapter and give each
/// section three distinct views of it over a full cycle.
JourneyPanel journeyPanel(int chapter, int section) {
  final visit = chapter ~/ BiomeKind.values.length % journeyVariants;
  final rotation = visit % journeySceneCount;
  final reverse = visit >= 3 && visit < 6;
  final index = (rotation + (reverse ? -section : section)) % journeySceneCount;
  final close = visit >= 6;
  final ocean = biomeForChapter(chapter) == BiomeKind.ocean;
  // The tide-pool panel is normally reflected to face the opening beach.
  final mirror = reverse || (close && section == 1);
  return (
    index: index,
    mirrored: mirror != (ocean && index == 1),
    zoom: close ? 1.16 : 1.0,
    focusY: close ? const [-.8, .6, -.35][index] : 0.0,
  );
}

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

  /// Preloads lightweight shared coin art at startup; tip art loads lazily on
  /// demand so unused tip textures do not occupy startup CPU/memory.
  Future<void> preloadAll() async {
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
  int _journeyGeneration = 0;

  void evictJourneyAssets() {
    _journeyGeneration++;
    final keys = <String>[
      for (final biome in BiomeKind.values) journeyTerrainPath(biome),
      ...journeyPropPaths,
    ];
    for (final key in keys) {
      final image = _images.remove(key);
      image?.dispose();
    }
  }

  static bool _isJourneyAsset(String assetPath) =>
      assetPath.startsWith('assets/art/biomes/') ||
      assetPath.startsWith('assets/art/journey/');

  Future<void> _load(
    String assetPath, {
    int? targetWidth,
    int? targetHeight,
  }) async {
    final generation = _isJourneyAsset(assetPath) ? _journeyGeneration : -1;
    try {
      final data = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (generation != -1 && generation != _journeyGeneration) {
        frame.image.dispose();
        return;
      }
      _images[assetPath] = frame.image;
      notifyListeners();
    } catch (_) {
      // Headless unit tests without asset bundle fall back to vector painters.
    }
  }
}
