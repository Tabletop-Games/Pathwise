import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/mechanic_tutorials.dart';
import '../../model/economy.dart';
import '../../model/native_achievements.dart';
import '../../model/path_tips.dart';
import '../../model/progression.dart';
import '../../model/user_preferences.dart';

enum BiomeKind { ocean, forest, winter, desert }

/// Maps each of the 23 themes to its corresponding illustrated environment.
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
  PathwiseTheme.highPass => BiomeKind.forest,
  PathwiseTheme.glacier ||
  PathwiseTheme.chalk ||
  PathwiseTheme.amoledCarbon ||
  PathwiseTheme.royalVelvet ||
  PathwiseTheme.violet ||
  PathwiseTheme.signal => BiomeKind.winter,
  PathwiseTheme.terracotta ||
  PathwiseTheme.warmWalnut ||
  PathwiseTheme.canyon ||
  PathwiseTheme.parchment ||
  PathwiseTheme.gilded ||
  PathwiseTheme.basinGold ||
  PathwiseTheme.copperSky => BiomeKind.desert,
};

String biomeAssetPath(BiomeKind biome) => switch (biome) {
  BiomeKind.ocean => 'assets/art/biomes/ocean.webp',
  BiomeKind.forest => 'assets/art/biomes/forest.webp',
  BiomeKind.winter => 'assets/art/biomes/winter.webp',
  BiomeKind.desert => 'assets/art/biomes/desert.webp',
};

String journeyTerrainPath(BiomeKind biome) => switch (biome) {
  BiomeKind.ocean => 'assets/art/journey/ocean_terrain.webp',
  BiomeKind.forest => 'assets/art/journey/forest_terrain.webp',
  BiomeKind.winter => 'assets/art/journey/winter_terrain.webp',
  BiomeKind.desert => 'assets/art/journey/desert_terrain.webp',
};

const journeyPropPaths = <String>[
  'assets/art/journey/prop_forest_trees.png',
  'assets/art/journey/prop_forest_rocks.webp',
  'assets/art/journey/prop_winter_pine.webp',
  'assets/art/journey/prop_winter_ice.webp',
  'assets/art/journey/prop_ocean_palm.webp',
  'assets/art/journey/prop_desert_cactus.webp',
  'assets/art/journey/prop_signpost.webp',
  'assets/art/journey/iso_platform_completed.png',
  'assets/art/journey/iso_platform_current.png',
  'assets/art/journey/iso_platform_locked.png',
  'assets/art/journey/iso_pedestal.png',
  'assets/art/journey/iso_ruin_terrace.png',
  'assets/art/journey/iso_ocean_cove.png',
  'assets/art/journey/iso_forest_grove.png',
  'assets/art/journey/iso_winter_glacier.png',
  'assets/art/journey/iso_desert_mesa.png',
];

String tipAssetPath(PathTip tip) => 'assets/art/tips/${tip.name}.webp';

String boostAssetPath(Boost boost) => switch (boost) {
  Boost.doubleTen => 'assets/art/ui/boost_2x_fast.webp',
  Boost.doubleSixty => 'assets/art/ui/boost_2x_long.webp',
  Boost.tripleFifteen => 'assets/art/ui/boost_3x.webp',
  Boost.quadrupleTen => 'assets/art/ui/boost_4x.webp',
};

/// The single transparent 1x1 image shared by every semantic asset that does
/// not have dedicated artwork yet. It renders nothing and can never be broken.
const transparentPlaceholderPath = 'assets/placeholders/transparent.png';

/// Stable semantic IDs for illustrations. Screens ask for the meaning
/// ("streak flame", "freeze", "research: coin magnet"), never for a file, so
/// new artwork replaces a [path] here without touching any screen. An ID whose
/// path is [transparentPlaceholderPath] has no dedicated art yet; show it with
/// `SemanticAssetImage` and a `fallback` so the slot is never blank or broken.
enum SemanticAsset {
  // Streaks and daily play. The flame is the streak; momentum is a distinct
  // reward and must not reuse it.
  streakFlame('assets/art/ui/flame.webp'),
  momentum(transparentPlaceholderPath),
  freeze('assets/art/ui/freeze.webp'),
  dailyChallenge('assets/art/ui/daily.webp'),
  timeAttack('assets/art/ui/timer.webp'),

  // Rewards and supplies.
  fortuneWheel('assets/art/ui/wheel_ticket.webp'),
  supplyCrate('assets/art/resources/crate.webp'),
  treasureClosed('assets/art/resources/chest_closed.webp'),
  treasureOpen('assets/art/resources/chest_open.webp'),
  hint('assets/art/resources/hint.webp'),
  coin('assets/art/resources/coin.webp'),
  videoReward('assets/art/ui/video_reward.webp'),
  mysteryDiscovery('assets/art/ui/gift.webp'),

  // Achievement categories (see [semanticAssetForAchievement]).
  achievementProgress('assets/art/ui/compass.webp'),
  achievementStreak('assets/art/ui/flame.webp'),
  achievementSkill('assets/art/ui/check.webp'),
  achievementCollection('assets/art/ui/themes_forever.webp'),
  achievementTime('assets/art/ui/timer.webp'),
  achievementResearch('assets/art/ui/research.webp'),
  achievementSupply('assets/art/resources/crate.webp'),
  achievementTrophy('assets/art/ui/trophy.webp'),

  // Native achievement groups and tiers (see
  // [semanticAssetForNativeAchievement]). No dedicated art yet.
  achievementCampaign(transparentPlaceholderPath),
  achievementStarTier1(transparentPlaceholderPath),
  achievementStarTier2(transparentPlaceholderPath),
  achievementStarTier3(transparentPlaceholderPath),
  achievementHintFree(transparentPlaceholderPath),
  achievementPrecision(transparentPlaceholderPath),
  achievementDaily(transparentPlaceholderPath),
  achievementTimeAttackFirst(transparentPlaceholderPath),
  achievementTimeAttackTier1(transparentPlaceholderPath),
  achievementTimeAttackTier2(transparentPlaceholderPath),
  achievementTimeAttackTier3(transparentPlaceholderPath),
  achievementThemes(transparentPlaceholderPath),
  achievementPathTips(transparentPlaceholderPath),
  achievementCrates(transparentPlaceholderPath),

  // One ID per research item (see [semanticAssetForResearch]).
  researchMagnet('assets/art/resources/coin.webp'),
  researchGolden('assets/art/ui/check.webp'),
  researchFortune('assets/art/ui/daily.webp'),
  researchMastery('assets/art/ui/achievement.webp'),
  researchHunter('assets/art/resources/crate.webp'),
  researchCollector('assets/art/resources/chest_open.webp'),
  researchEfficiency('assets/art/ui/timer.webp'),
  researchSavings('assets/art/resources/coin_stack_1.webp'),
  researchMomentum(transparentPlaceholderPath),
  researchSpecialist('assets/art/resources/coin_stack_3.webp'),
  researchTuning('assets/art/ui/boost.webp'),
  researchProcurement('assets/art/ui/store.webp'),
  researchScout('assets/art/ui/compass.webp'),

  // One ID per boost (see [semanticAssetForBoost]).
  boostQuickCharge('assets/art/ui/boost_2x_fast.webp'),
  boostEndurance('assets/art/ui/boost_2x_long.webp'),
  boostPowerSurge('assets/art/ui/boost_3x.webp'),
  boostRoyalRush('assets/art/ui/boost_4x.webp'),
  boostGeneric('assets/art/ui/boost.webp'),
  boostsNavigation(transparentPlaceholderPath),

  // Store. One ID per coin pack, in ascending size.
  coinPackStarter('assets/art/resources/coin_stack_1.webp'),
  coinPackBronze('assets/art/resources/coin_stack_2.webp'),
  coinPackSilver('assets/art/resources/coin_stack_3.webp'),
  coinPackGold('assets/art/resources/coin_stack_4.webp'),
  coinPackDiamond('assets/art/resources/coin_stack_5.webp'),
  premium('assets/art/ui/premium.webp'),
  themesForever('assets/art/ui/themes_forever.webp'),
  removeAds('assets/art/ui/remove_ads.webp'),
  pathTipsForever(transparentPlaceholderPath),
  completeCosmetics(transparentPlaceholderPath),
  completePremium(transparentPlaceholderPath),
  store('assets/art/ui/store.webp'),

  // Board mechanic emblems (see [semanticAssetForMechanic]). No dedicated art
  // yet: pair with a vector fallback.
  mechanicWalls(transparentPlaceholderPath),
  mechanicIce(transparentPlaceholderPath),
  mechanicGate(transparentPlaceholderPath),
  mechanicPortal(transparentPlaceholderPath),

  // Misc.
  lock('assets/art/ui/lock.webp'),
  check('assets/art/ui/check.webp');

  const SemanticAsset(this.path);

  final String path;

  /// True when the ID has no dedicated artwork and renders as nothing.
  bool get isPlaceholder => path == transparentPlaceholderPath;
}

SemanticAsset semanticAssetForResearch(Research research) =>
    switch (research) {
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

/// Achievement categories group the 14 achievements for display.
enum AchievementCategory {
  progress('Progress'),
  streak('Streaks'),
  skill('Skill'),
  collection('Collection'),
  time('Time Attack'),
  research('Research'),
  supply('Supplies');

  const AchievementCategory(this.label);
  final String label;

  SemanticAsset get asset => switch (this) {
    progress => SemanticAsset.achievementProgress,
    streak => SemanticAsset.achievementStreak,
    skill => SemanticAsset.achievementSkill,
    collection => SemanticAsset.achievementCollection,
    time => SemanticAsset.achievementTime,
    research => SemanticAsset.achievementResearch,
    supply => SemanticAsset.achievementSupply,
  };
}

AchievementCategory achievementCategory(Achievement achievement) =>
    switch (achievement) {
      Achievement.trailhead ||
      Achievement.trailblazer ||
      Achievement.pathfinder ||
      Achievement.twentyFive ||
      Achievement.hundred ||
      Achievement.fiveHundred ||
      Achievement.thousand => AchievementCategory.progress,
      Achievement.dailyHabit ||
      Achievement.weeklyRitual => AchievementCategory.streak,
      Achievement.unaided => AchievementCategory.skill,
      Achievement.collector => AchievementCategory.collection,
      Achievement.timeTrial => AchievementCategory.time,
      Achievement.researcher => AchievementCategory.research,
      Achievement.legendaryCrate => AchievementCategory.supply,
    };

SemanticAsset semanticAssetForAchievement(Achievement achievement) =>
    achievementCategory(achievement).asset;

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

/// Art for a native achievement: one ID per group, with distinct tiers for
/// star mastery (by target) and Time Attack (first run and each score tier).
SemanticAsset semanticAssetForNativeAchievement(NativeAchievement item) =>
    switch (item.metric) {
      AchievementMetric.solves => SemanticAsset.achievementCampaign,
      AchievementMetric.threeStar =>
        item.target <= 20
            ? SemanticAsset.achievementStarTier1
            : item.target <= 1000
            ? SemanticAsset.achievementStarTier2
            : SemanticAsset.achievementStarTier3,
      AchievementMetric.hintFree => SemanticAsset.achievementHintFree,
      AchievementMetric.precision => SemanticAsset.achievementPrecision,
      AchievementMetric.daily => item.target >= 30
          ? SemanticAsset.achievementStreak
          : SemanticAsset.achievementDaily,
      AchievementMetric.attackFinished => SemanticAsset.achievementTimeAttackFirst,
      AchievementMetric.attackScore =>
        item.target <= 300
            ? SemanticAsset.achievementTimeAttackTier1
            : item.target <= 600
            ? SemanticAsset.achievementTimeAttackTier2
            : SemanticAsset.achievementTimeAttackTier3,
      AchievementMetric.research => SemanticAsset.achievementResearch,
      AchievementMetric.themes => SemanticAsset.achievementThemes,
      AchievementMetric.tips => SemanticAsset.achievementPathTips,
      AchievementMetric.crates => SemanticAsset.achievementCrates,
    };

/// Normalized visible vertical bounds `(top, bottom)` inside each 192x192 tip
/// PNG (excluding transparent padding) so bottom-to-top discovery reveals map
/// directly to the visible collectible height.
const tipVisibleVerticalBounds = <PathTip, (double, double)>{
  PathTip.classic: (0.040, 0.960),
  PathTip.bee: (0.010, 0.990),
  PathTip.cat: (0.104, 0.896),
  PathTip.crystal: (0.010, 0.990),
  PathTip.dog: (0.135, 0.865),
  PathTip.dragon: (0.042, 0.958),
  PathTip.flame: (0.010, 0.990),
  PathTip.fox: (0.052, 0.948),
  PathTip.frog: (0.047, 0.953),
  PathTip.ghost: (0.010, 0.990),
  PathTip.panda: (0.073, 0.927),
  PathTip.penguin: (0.036, 0.964),
  PathTip.phoenix: (0.010, 0.990),
  PathTip.rabbit: (0.010, 0.990),
  PathTip.robot: (0.057, 0.943),
  PathTip.rocket: (0.010, 0.990),
  PathTip.star: (0.010, 0.990),
  PathTip.turtle: (0.010, 0.990),
  PathTip.ufo: (0.083, 0.917),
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
      for (final biome in biomes) journeyTerrainPath(biome),
      'assets/art/journey/prop_forest_rocks.webp',
      'assets/art/journey/iso_ruin_terrace.png',
      for (final biome in biomes)
        ...switch (biome) {
          BiomeKind.ocean => [
            'assets/art/journey/prop_ocean_palm.webp',
            'assets/art/journey/iso_ocean_cove.png',
          ],
          BiomeKind.forest => [
            'assets/art/journey/prop_forest_trees.png',
            'assets/art/journey/iso_forest_grove.png',
          ],
          BiomeKind.winter => [
            'assets/art/journey/prop_winter_pine.webp',
            'assets/art/journey/prop_winter_ice.webp',
            'assets/art/journey/iso_winter_glacier.png',
          ],
          BiomeKind.desert => [
            'assets/art/journey/prop_desert_cactus.webp',
            'assets/art/journey/iso_desert_mesa.png',
          ],
        },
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
