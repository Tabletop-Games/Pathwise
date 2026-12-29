import '../../model/economy.dart' show Achievement;
import '../../model/native_achievements.dart';

/// Stable semantic IDs for illustrations. Screens ask for the meaning
/// ("streak flame", "freeze", "research: coin magnet"), never for a file, so
/// artwork is registered here without touching any screen. Every ID maps to a
/// finished bundled illustration.
enum SemanticAsset {
  // Streaks and daily play.
  streakEmbers('assets/art/ui/embers.webp'),
  streakRekindling('assets/art/ui/rekindle.webp'),
  streakFlame('assets/art/ui/flame.webp'),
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
  mysteryDiscovery('assets/art/ui/gift.webp'),

  // Generic achievement emblem, used for notifications that name no category.
  achievementTrophy('assets/art/ui/trophy.webp'),
  achievementResearch('assets/art/ui/research.webp'),

  // Individual achievement badges.
  achievementFirstSteps('assets/art/ui/badge_firstSteps.webp'),
  achievementGettingStarted('assets/art/ui/badge_gettingStarted.webp'),
  achievementApprentice('assets/art/ui/badge_apprentice.webp'),
  achievementEnthusiast('assets/art/ui/badge_enthusiast.webp'),
  achievementExpert('assets/art/ui/badge_expert.webp'),
  achievementMaster('assets/art/ui/badge_master.webp'),
  achievementLegend('assets/art/ui/badge_legend.webp'),
  achievementImmortal('assets/art/ui/badge_immortal.webp'),
  achievementStarFive('assets/art/ui/badge_starFive.webp'),
  achievementStarTen('assets/art/ui/badge_starTen.webp'),
  achievementStarTwenty('assets/art/ui/badge_starTwenty.webp'),
  achievementStarFifty('assets/art/ui/badge_starFifty.webp'),
  achievementStarHundred('assets/art/ui/badge_starHundred.webp'),
  achievementStarFiveHundred('assets/art/ui/badge_starFiveHundred.webp'),
  achievementIndependent('assets/art/ui/badge_independent.webp'),
  achievementCleanSweep('assets/art/ui/badge_cleanSweep.webp'),
  achievementUntouchable('assets/art/ui/badge_untouchable.webp'),
  achievementPureLogic('assets/art/ui/badge_pureLogic.webp'),
  achievementFirstTry('assets/art/ui/badge_firstTry.webp'),
  achievementPrecision('assets/art/ui/badge_precision.webp'),
  achievementDailyDiscovery('assets/art/ui/badge_dailyDiscovery.webp'),
  achievementDailyRoutine('assets/art/ui/badge_dailyRoutine.webp'),
  achievementDailyDevotion('assets/art/ui/badge_dailyDevotion.webp'),
  achievementDailyVeteran('assets/art/ui/badge_dailyVeteran.webp'),
  achievementDailyLegend('assets/art/ui/badge_dailyLegend.webp'),
  achievementAgainstTheClock('assets/art/ui/badge_againstTheClock.webp'),
  achievementQuickDraw('assets/art/ui/badge_quickDraw.webp'),
  achievementSpeedSolver('assets/art/ui/badge_speedSolver.webp'),
  achievementTimeLord('assets/art/ui/badge_timeLord.webp'),
  achievementFirstInvestment('assets/art/ui/badge_firstInvestment.webp'),
  achievementResearcher('assets/art/ui/badge_researcher.webp'),
  achievementMasterResearcher('assets/art/ui/badge_masterResearcher.webp'),
  achievementThemeCollector('assets/art/ui/badge_themeCollector.webp'),
  achievementStyleMaster('assets/art/ui/badge_styleMaster.webp'),
  achievementLuckyFind('assets/art/ui/badge_luckyFind.webp'),
  achievementSolvesMilestone25000(
    'assets/art/ui/badge_solvesMilestone25000.webp',
  ),
  achievementSolvesMilestone50000(
    'assets/art/ui/badge_solvesMilestone50000.webp',
  ),
  achievementSolvesMilestone100000(
    'assets/art/ui/badge_solvesMilestone100000.webp',
  ),
  achievementSolvesMilestone250000(
    'assets/art/ui/badge_solvesMilestone250000.webp',
  ),
  achievementSolvesMilestone500000(
    'assets/art/ui/badge_solvesMilestone500000.webp',
  ),
  achievementSolvesMilestone1000000(
    'assets/art/ui/badge_solvesMilestone1000000.webp',
  ),
  achievementThreeStarMilestone1000(
    'assets/art/ui/badge_threeStarMilestone1000.webp',
  ),
  achievementThreeStarMilestone5000(
    'assets/art/ui/badge_threeStarMilestone5000.webp',
  ),
  achievementThreeStarMilestone10000(
    'assets/art/ui/badge_threeStarMilestone10000.webp',
  ),
  achievementThreeStarMilestone25000(
    'assets/art/ui/badge_threeStarMilestone25000.webp',
  ),
  achievementThreeStarMilestone50000(
    'assets/art/ui/badge_threeStarMilestone50000.webp',
  ),
  achievementThreeStarMilestone100000(
    'assets/art/ui/badge_threeStarMilestone100000.webp',
  ),
  achievementThreeStarMilestone250000(
    'assets/art/ui/badge_threeStarMilestone250000.webp',
  ),
  achievementThreeStarMilestone500000(
    'assets/art/ui/badge_threeStarMilestone500000.webp',
  ),
  achievementThreeStarMilestone1000000(
    'assets/art/ui/badge_threeStarMilestone1000000.webp',
  ),
  achievementHintFreeMilestone1000(
    'assets/art/ui/badge_hintFreeMilestone1000.webp',
  ),
  achievementHintFreeMilestone5000(
    'assets/art/ui/badge_hintFreeMilestone5000.webp',
  ),
  achievementHintFreeMilestone10000(
    'assets/art/ui/badge_hintFreeMilestone10000.webp',
  ),
  achievementHintFreeMilestone25000(
    'assets/art/ui/badge_hintFreeMilestone25000.webp',
  ),
  achievementHintFreeMilestone50000(
    'assets/art/ui/badge_hintFreeMilestone50000.webp',
  ),
  achievementHintFreeMilestone100000(
    'assets/art/ui/badge_hintFreeMilestone100000.webp',
  ),
  achievementHintFreeMilestone250000(
    'assets/art/ui/badge_hintFreeMilestone250000.webp',
  ),
  achievementHintFreeMilestone500000(
    'assets/art/ui/badge_hintFreeMilestone500000.webp',
  ),
  achievementHintFreeMilestone1000000(
    'assets/art/ui/badge_hintFreeMilestone1000000.webp',
  ),
  achievementPrecisionMilestone500(
    'assets/art/ui/badge_precisionMilestone500.webp',
  ),
  achievementPrecisionMilestone1000(
    'assets/art/ui/badge_precisionMilestone1000.webp',
  ),
  achievementPrecisionMilestone5000(
    'assets/art/ui/badge_precisionMilestone5000.webp',
  ),
  achievementPrecisionMilestone10000(
    'assets/art/ui/badge_precisionMilestone10000.webp',
  ),
  achievementPrecisionMilestone25000(
    'assets/art/ui/badge_precisionMilestone25000.webp',
  ),
  achievementPrecisionMilestone50000(
    'assets/art/ui/badge_precisionMilestone50000.webp',
  ),
  achievementPrecisionMilestone100000(
    'assets/art/ui/badge_precisionMilestone100000.webp',
  ),
  achievementPrecisionMilestone250000(
    'assets/art/ui/badge_precisionMilestone250000.webp',
  ),
  achievementPrecisionMilestone500000(
    'assets/art/ui/badge_precisionMilestone500000.webp',
  ),
  achievementPrecisionMilestone1000000(
    'assets/art/ui/badge_precisionMilestone1000000.webp',
  ),
  achievementDailyMilestone730('assets/art/ui/badge_dailyMilestone730.webp'),
  achievementDailyMilestone1825('assets/art/ui/badge_dailyMilestone1825.webp'),
  achievementDailyMilestone3650('assets/art/ui/badge_dailyMilestone3650.webp'),
  achievementTipsMilestone1('assets/art/ui/badge_tipsMilestone1.webp'),
  achievementTipsMilestone3('assets/art/ui/badge_tipsMilestone3.webp'),
  achievementTipsMilestone5('assets/art/ui/badge_tipsMilestone5.webp'),
  achievementTipsMilestone10('assets/art/ui/badge_tipsMilestone10.webp'),
  achievementTipsMilestone18('assets/art/ui/badge_tipsMilestone18.webp'),
  achievementCratesMilestone5('assets/art/ui/badge_cratesMilestone5.webp'),
  achievementCratesMilestone10('assets/art/ui/badge_cratesMilestone10.webp'),
  achievementCratesMilestone25('assets/art/ui/badge_cratesMilestone25.webp'),
  achievementAutoTrailhead('assets/art/ui/badge_autoTrailhead.webp'),
  achievementAutoTrailblazer('assets/art/ui/badge_autoTrailblazer.webp'),
  achievementAutoPathfinder('assets/art/ui/badge_autoPathfinder.webp'),
  achievementAutoDailyHabit('assets/art/ui/badge_autoDailyHabit.webp'),
  achievementAutoWeeklyRitual('assets/art/ui/badge_autoWeeklyRitual.webp'),
  achievementAutoUnaided('assets/art/ui/badge_autoUnaided.webp'),
  achievementAutoCollector('assets/art/ui/badge_autoCollector.webp'),
  achievementAutoTimeTrial('assets/art/ui/badge_autoTimeTrial.webp'),
  achievementAutoTwentyFive('assets/art/ui/badge_autoTwentyFive.webp'),
  achievementAutoHundred('assets/art/ui/badge_autoHundred.webp'),
  achievementAutoFiveHundred('assets/art/ui/badge_autoFiveHundred.webp'),
  achievementAutoThousand('assets/art/ui/badge_autoThousand.webp'),
  achievementAutoResearcher('assets/art/ui/badge_autoResearcher.webp'),
  achievementAutoLegendaryCrate('assets/art/ui/badge_autoLegendaryCrate.webp'),

  // One ID and distinct illustration per research item (see
  // [semanticAssetForResearch]).
  researchMagnet('assets/art/ui/research_magnet.webp'),
  researchGolden('assets/art/ui/research_golden.webp'),
  researchFortune('assets/art/ui/research_fortune.webp'),
  researchMastery('assets/art/ui/research_mastery.webp'),
  researchHunter('assets/art/ui/research_hunter.webp'),
  researchCollector('assets/art/ui/research_collector.webp'),
  researchEfficiency('assets/art/ui/research_efficiency.webp'),
  researchSavings('assets/art/ui/research_savings.webp'),
  researchMomentum('assets/art/ui/research_momentum.webp'),
  researchSpecialist('assets/art/ui/research_specialist.webp'),
  researchTuning('assets/art/ui/research_tuning.webp'),
  researchProcurement('assets/art/ui/research_procurement.webp'),
  researchScout('assets/art/ui/research_scout.webp'),

  // One ID per boost (see [semanticAssetForBoost]).
  boostQuickCharge('assets/art/ui/boost_2x_fast.webp'),
  boostEndurance('assets/art/ui/boost_2x_long.webp'),
  boostPowerSurge('assets/art/ui/boost_3x.webp'),
  boostRoyalRush('assets/art/ui/boost_4x.webp'),
  boostsNavigation('assets/art/ui/boosts_nav.webp'),

  // Store. One ID per coin pack, in ascending size.
  hintPocket('assets/art/resources/hints_12.webp'),
  hintSack('assets/art/resources/hints_32.webp'),
  hintChest('assets/art/resources/hints_80.webp'),
  coinPackStarter('assets/art/resources/coin_stack_1.webp'),
  coinPackBronze('assets/art/resources/coin_stack_2.webp'),
  coinPackSilver('assets/art/resources/coin_stack_3.webp'),
  coinPackGold('assets/art/resources/coin_stack_4.webp'),
  coinPackDiamond('assets/art/resources/coin_stack_5.webp'),
  premium('assets/art/ui/premium.webp'),
  themesForever('assets/art/ui/themes_forever.webp'),
  removeAds('assets/art/ui/remove_ads.webp'),
  pathTipsForever('assets/art/ui/path_tips_forever.webp'),
  completeCosmetics('assets/art/ui/complete_cosmetics.webp'),

  // Board mechanic emblems (see [semanticAssetForMechanic]).
  mechanicWalls('assets/art/ui/mechanic_walls.webp'),
  mechanicIce('assets/art/ui/mechanic_ice.webp'),
  mechanicGate('assets/art/ui/mechanic_gate.webp'),
  mechanicPortal('assets/art/ui/mechanic_portal.webp'),

  boardKey('assets/art/ui/board_key.webp'),
  boardLock('assets/art/ui/board_lock.webp'),
  boardUnlocked('assets/art/ui/board_unlocked.webp'),
  boardPortal('assets/art/ui/board_portal.webp'),
  boardStone('assets/art/ui/board_stone.webp'),
  boardGold('assets/art/ui/board_gold.webp'),
  boardIvory('assets/art/ui/board_ivory.webp'),
  boardJade('assets/art/ui/board_jade.webp'),
  journeyCompass('assets/art/ui/compass.webp');

  const SemanticAsset(this.path);

  final String path;
}

/// Keyed by persistent IDs so reordering the catalogue cannot move a badge.
const nativeAchievementArt = <String, SemanticAsset>{
  'firstSteps': SemanticAsset.achievementFirstSteps,
  'gettingStarted': SemanticAsset.achievementGettingStarted,
  'apprentice': SemanticAsset.achievementApprentice,
  'enthusiast': SemanticAsset.achievementEnthusiast,
  'expert': SemanticAsset.achievementExpert,
  'master': SemanticAsset.achievementMaster,
  'legend': SemanticAsset.achievementLegend,
  'immortal': SemanticAsset.achievementImmortal,
  'starFive': SemanticAsset.achievementStarFive,
  'starTen': SemanticAsset.achievementStarTen,
  'starTwenty': SemanticAsset.achievementStarTwenty,
  'starFifty': SemanticAsset.achievementStarFifty,
  'starHundred': SemanticAsset.achievementStarHundred,
  'starFiveHundred': SemanticAsset.achievementStarFiveHundred,
  'independent': SemanticAsset.achievementIndependent,
  'cleanSweep': SemanticAsset.achievementCleanSweep,
  'untouchable': SemanticAsset.achievementUntouchable,
  'pureLogic': SemanticAsset.achievementPureLogic,
  'firstTry': SemanticAsset.achievementFirstTry,
  'precision': SemanticAsset.achievementPrecision,
  'dailyDiscovery': SemanticAsset.achievementDailyDiscovery,
  'dailyRoutine': SemanticAsset.achievementDailyRoutine,
  'dailyDevotion': SemanticAsset.achievementDailyDevotion,
  'dailyVeteran': SemanticAsset.achievementDailyVeteran,
  'dailyLegend': SemanticAsset.achievementDailyLegend,
  'againstTheClock': SemanticAsset.achievementAgainstTheClock,
  'quickDraw': SemanticAsset.achievementQuickDraw,
  'speedSolver': SemanticAsset.achievementSpeedSolver,
  'timeLord': SemanticAsset.achievementTimeLord,
  'firstInvestment': SemanticAsset.achievementFirstInvestment,
  'researcher': SemanticAsset.achievementResearcher,
  'masterResearcher': SemanticAsset.achievementMasterResearcher,
  'themeCollector': SemanticAsset.achievementThemeCollector,
  'styleMaster': SemanticAsset.achievementStyleMaster,
  'luckyFind': SemanticAsset.achievementLuckyFind,
  'solvesMilestone25000': SemanticAsset.achievementSolvesMilestone25000,
  'solvesMilestone50000': SemanticAsset.achievementSolvesMilestone50000,
  'solvesMilestone100000': SemanticAsset.achievementSolvesMilestone100000,
  'solvesMilestone250000': SemanticAsset.achievementSolvesMilestone250000,
  'solvesMilestone500000': SemanticAsset.achievementSolvesMilestone500000,
  'solvesMilestone1000000': SemanticAsset.achievementSolvesMilestone1000000,
  'threeStarMilestone1000': SemanticAsset.achievementThreeStarMilestone1000,
  'threeStarMilestone5000': SemanticAsset.achievementThreeStarMilestone5000,
  'threeStarMilestone10000': SemanticAsset.achievementThreeStarMilestone10000,
  'threeStarMilestone25000': SemanticAsset.achievementThreeStarMilestone25000,
  'threeStarMilestone50000': SemanticAsset.achievementThreeStarMilestone50000,
  'threeStarMilestone100000': SemanticAsset.achievementThreeStarMilestone100000,
  'threeStarMilestone250000': SemanticAsset.achievementThreeStarMilestone250000,
  'threeStarMilestone500000': SemanticAsset.achievementThreeStarMilestone500000,
  'threeStarMilestone1000000':
      SemanticAsset.achievementThreeStarMilestone1000000,
  'hintFreeMilestone1000': SemanticAsset.achievementHintFreeMilestone1000,
  'hintFreeMilestone5000': SemanticAsset.achievementHintFreeMilestone5000,
  'hintFreeMilestone10000': SemanticAsset.achievementHintFreeMilestone10000,
  'hintFreeMilestone25000': SemanticAsset.achievementHintFreeMilestone25000,
  'hintFreeMilestone50000': SemanticAsset.achievementHintFreeMilestone50000,
  'hintFreeMilestone100000': SemanticAsset.achievementHintFreeMilestone100000,
  'hintFreeMilestone250000': SemanticAsset.achievementHintFreeMilestone250000,
  'hintFreeMilestone500000': SemanticAsset.achievementHintFreeMilestone500000,
  'hintFreeMilestone1000000': SemanticAsset.achievementHintFreeMilestone1000000,
  'precisionMilestone500': SemanticAsset.achievementPrecisionMilestone500,
  'precisionMilestone1000': SemanticAsset.achievementPrecisionMilestone1000,
  'precisionMilestone5000': SemanticAsset.achievementPrecisionMilestone5000,
  'precisionMilestone10000': SemanticAsset.achievementPrecisionMilestone10000,
  'precisionMilestone25000': SemanticAsset.achievementPrecisionMilestone25000,
  'precisionMilestone50000': SemanticAsset.achievementPrecisionMilestone50000,
  'precisionMilestone100000': SemanticAsset.achievementPrecisionMilestone100000,
  'precisionMilestone250000': SemanticAsset.achievementPrecisionMilestone250000,
  'precisionMilestone500000': SemanticAsset.achievementPrecisionMilestone500000,
  'precisionMilestone1000000':
      SemanticAsset.achievementPrecisionMilestone1000000,
  'dailyMilestone730': SemanticAsset.achievementDailyMilestone730,
  'dailyMilestone1825': SemanticAsset.achievementDailyMilestone1825,
  'dailyMilestone3650': SemanticAsset.achievementDailyMilestone3650,
  'tipsMilestone1': SemanticAsset.achievementTipsMilestone1,
  'tipsMilestone3': SemanticAsset.achievementTipsMilestone3,
  'tipsMilestone5': SemanticAsset.achievementTipsMilestone5,
  'tipsMilestone10': SemanticAsset.achievementTipsMilestone10,
  'tipsMilestone18': SemanticAsset.achievementTipsMilestone18,
  'cratesMilestone5': SemanticAsset.achievementCratesMilestone5,
  'cratesMilestone10': SemanticAsset.achievementCratesMilestone10,
  'cratesMilestone25': SemanticAsset.achievementCratesMilestone25,
};

SemanticAsset semanticAssetForNativeAchievement(NativeAchievement item) =>
    nativeAchievementArt[item.id] ??
    (throw StateError('Missing badge for ${item.id}'));

SemanticAsset semanticAssetForAchievement(Achievement item) => switch (item) {
  Achievement.trailhead => SemanticAsset.achievementAutoTrailhead,
  Achievement.trailblazer => SemanticAsset.achievementAutoTrailblazer,
  Achievement.pathfinder => SemanticAsset.achievementAutoPathfinder,
  Achievement.dailyHabit => SemanticAsset.achievementAutoDailyHabit,
  Achievement.weeklyRitual => SemanticAsset.achievementAutoWeeklyRitual,
  Achievement.unaided => SemanticAsset.achievementAutoUnaided,
  Achievement.collector => SemanticAsset.achievementAutoCollector,
  Achievement.timeTrial => SemanticAsset.achievementAutoTimeTrial,
  Achievement.twentyFive => SemanticAsset.achievementAutoTwentyFive,
  Achievement.hundred => SemanticAsset.achievementAutoHundred,
  Achievement.fiveHundred => SemanticAsset.achievementAutoFiveHundred,
  Achievement.thousand => SemanticAsset.achievementAutoThousand,
  Achievement.researcher => SemanticAsset.achievementAutoResearcher,
  Achievement.legendaryCrate => SemanticAsset.achievementAutoLegendaryCrate,
};
