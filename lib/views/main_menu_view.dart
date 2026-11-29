import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../logic/connectivity_service.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/game_state.dart';
import '../model/journey.dart';
import '../model/native_achievements.dart';
import '../model/progression.dart';
import '../model/user_preferences.dart';
import '../ui/art/control_art.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_ui.dart';
import '../viewmodels/home_viewmodel.dart';
import 'campaign_journey_view.dart';
import 'components/chapter_reward_dialog.dart';
import 'connection_view.dart';
import 'developer_view.dart';
import 'fortune_view.dart';
import 'level_one_demo.dart';
import 'play_games_view.dart';
import 'progression_view.dart';
import 'puzzle_view.dart';
import 'settings_view.dart';
import 'store_view.dart';
import 'streak_view.dart';

Future<void> openPuzzle(
  BuildContext context,
  PuzzleId id, {
  bool replay = false,
  bool timeAttack = false,
  bool fromJourney = false,
}) async {
  final model = context.read<AppModel>();
  final ads = context.read<AdService>();
  final vm = HomeViewModel(model: model, ads: ads);
  if (!vm.canOpenPuzzle(id)) return;
  if (timeAttack) {
    final started = await vm.preparePuzzle(id);
    if (!context.mounted) return;
    if (!started) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Time Attack needs the device clock and local storage.',
          ),
        ),
      );
      return;
    }
  } else {
    unawaited(vm.preparePuzzle(id, replay: replay));
  }
  final returnToLevels = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (routeContext) =>
          PuzzleView(onReturnToLevels: () => Navigator.pop(routeContext, true)),
    ),
  );
  final finished = model.completedThisVisit;
  await vm.handlePuzzleExit(
    completedBeforeExit: !timeAttack && finished,
    canPresentAd:
        context.mounted &&
        ModalRoute.isCurrentOf(context) == true &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    stillPresent: () =>
        context.mounted &&
        !model.adFree &&
        model.activeId == null &&
        ModalRoute.isCurrentOf(context) == true &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
  );
  if (!timeAttack && finished && !model.adFree && context.mounted) {
    bool canPresent() =>
        context.mounted &&
        !model.adFree &&
        model.activeId == null &&
        ModalRoute.isCurrentOf(context) == true &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (canPresent()) unawaited(ads.prepare(canPresent: canPresent));
  }
  if (returnToLevels == true &&
      !fromJourney &&
      context.mounted &&
      ModalRoute.isCurrentOf(context) == true) {
    await _openJourney(context);
  }
}

Future<void> _prepareJourney(BuildContext context) async {
  final chapter = chapterFor(context.read<AppModel>().highestUnlocked);
  await Future.wait([
    GameAssetCache.instance.preloadJourneyChapter(chapter),
    for (final path in const [
      'assets/art/journey/iso_platform_completed.png',
      'assets/art/journey/iso_platform_current.png',
      'assets/art/journey/iso_platform_locked.png',
    ])
      precacheImage(ResizeImage(AssetImage(path), width: 256), context),
    for (final path in const [
      'assets/art/journey/prop_signpost.webp',
      'assets/art/journey/iso_pedestal.png',
    ])
      precacheImage(AssetImage(path), context),
  ]);
}

Future<void> _openJourney(BuildContext context) async {
  await _prepareJourney(context);
  if (!context.mounted) return;
  await Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const CampaignJourneyView()));
}

class MainMenuView extends StatefulWidget {
  const MainMenuView({
    this.offerDailySpin = false,
    this.offerLevelOneDemo = false,
    super.key,
  });

  final bool offerLevelOneDemo;
  final bool offerDailySpin;

  @override
  State<MainMenuView> createState() => _MainMenuViewState();
}

class _MainMenuViewState extends State<MainMenuView>
    with WidgetsBindingObserver {
  bool _launchChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLaunch();
      if (!mounted) return;
      final model = context.read<AppModel>();
      unawaited(_prepareJourney(context));
      if (!model.adFree && model.onlineReady) {
        unawaited(
          context.read<AdService>().prepare(
            canPresent: () =>
                mounted &&
                !model.adFree &&
                model.activeId == null &&
                ModalRoute.isCurrentOf(context) == true,
          ),
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_launchChecked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkLaunch();
        if (!mounted) return;
        final model = context.read<AppModel>();
        if (!model.adFree && model.onlineReady) {
          unawaited(
            context.read<AdService>().prepare(
              canPresent: () =>
                  mounted &&
                  !model.adFree &&
                  model.activeId == null &&
                  ModalRoute.isCurrentOf(context) == true,
            ),
          );
        }
      });
    }
  }

  Future<void> _checkLaunch() async {
    if (!mounted ||
        _launchChecked ||
        (!widget.offerDailySpin && !widget.offerLevelOneDemo) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    _launchChecked = true;
    final model = context.read<AppModel>();
    if (ModalRoute.isCurrentOf(context) != true ||
        model.activeId != null ||
        model.attack?.finished == false ||
        model.storageError) {
      return;
    }
    if (widget.offerLevelOneDemo && model.shouldOfferLevelOneDemo) {
      if (await model.markLevelOneDemoSeen() &&
          mounted &&
          ModalRoute.isCurrentOf(context) == true) {
        await openLevelOneDemo(context);
      }
      return;
    }
    if (widget.offerDailySpin &&
        (model.fortuneWait == 0 || model.pendingFortune != null)) {
      _openWheel();
    }
  }

  void _openWheel() =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => const FortuneView()));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.select(
      (AppModel model) => (
        model.theme,
        model.equippedTip,
        model.streak.count,
        model.hintsRemaining,
        model.dailyCurrent(model.daily.value as String).key,
        model.highestUnlocked,
        model.levelsSolved,
        model.pendingChapterChests.length,
        model.developerMode,
        model.progression,
        model.coinBalance,
        model.attack?.finished,
        model.attackBest,
        model.storageError,
        model.result(model.daily),
        model.activeId == null,
        model.achievementRevision,
      ),
    );
    final model = context.read<AppModel>();
    final achievementCounters = model.achievementCounters;
    final availableAchievements = nativeAchievements
        .where(
          (item) =>
              item.earned(achievementCounters) &&
              !model.nativeAchievementRewardClaimed(item),
        )
        .length;
    final palette = BoardPalette.palettes[model.theme]!;
    final chapter = chapterFor(model.highestUnlocked);
    final chapterProgress = model.chapterClears(chapter);
    final daily = model.daily;
    final result = model.result(daily);
    final recoveryDay = model.dailyRecoveryDate;
    final currentDaily = model.dailyCurrent(
      recoveryDay ?? daily.value as String,
    );
    final researched = Research.values
        .where((item) => model.progression.rank(item) > 0)
        .length;
    final owned = model.progression.inventory.values.fold<int>(
      0,
      (sum, quantity) => sum + quantity,
    );
    final active = Boost.values
        .where(
          (boost) =>
              model.progression.remaining(boost, model.progressionTime) > 0,
        )
        .length;
    final spinReady = model.fortuneWait == 0 && !model.storageError;
    final dailyDone = recoveryDay == null && result != null
        ? dailyCheckpointCount
        : currentDaily.checkpoint == null
        ? dailyCheckpointCount - 1
        : currentDaily.checkpoint! - 1;
    final attackRunning = model.attack != null && !model.attack!.finished;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 530),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Pathwise',
                        maxLines: 1,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                            ),
                      ),
                    ),
                  ),
                  BalanceChip(
                    coins: model.coinBalance,
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            const StoreView(section: StoreSection.coins),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Statistics',
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => const StatisticsView()),
                    ),
                    icon: const PathIcon(ControlGlyph.statistics),
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsView()),
                    ),
                    icon: const PathIcon(ControlGlyph.settings),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 530),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Row(
                    children: [
                      _CounterChip(
                        key: const ValueKey('streak-chip'),
                        art: ArtKind.flame,
                        muted: recoveryDay != null,
                        palette: palette,
                        value: '${model.streak.count}',
                        label: recoveryDay == null
                            ? '${model.streak.count}-day streak'
                            : '${model.streak.count}-day streak on hold',
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(builder: (_) => const StreakView()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _CounterChip(
                        key: const ValueKey('hint-chip'),
                        art: ArtKind.hint,
                        palette: palette,
                        value: '${model.hintsRemaining}',
                        label: '${model.hintsRemaining} hints. Get hints',
                        onTap: () => showHintShop(context, model),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _WheelCard(
                            key: const ValueKey('wheel-tile'),
                            palette: palette,
                            spinReady: spinReady,
                            waitSeconds: model.fortuneWait,
                            onTap: _openWheel,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (context.select<ConnectivityService?, bool>(
                    (service) => service?.state == ConnectivityState.offline,
                  )) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OfflineStatusChip(palette: palette),
                    ),
                  ],
                  const SizedBox(height: 10),
                  _CampaignHeroCard(
                    palette: palette,
                    theme: model.theme,
                    equippedTip: model.equippedTip,
                    chapterNameText: chapterName(chapter),
                    chapterProgress: chapterProgress,
                    playLabel: model.levelsSolved == 0
                        ? 'Play level 1'
                        : 'Continue · Level ${model.highestUnlocked}',
                    onPlay: () => openPuzzle(
                      context,
                      PuzzleId.level(model.highestUnlocked),
                    ),
                  ),
                  if (model.pendingChapterChests.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _PendingTreasureBanner(
                      palette: palette,
                      count: model.pendingChapterChests.length,
                      onTap: () => showChapterReward(
                        context,
                        model.pendingChapterChests.first,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (recoveryDay != null)
                    _StreakRecoveryCard(
                      palette: palette,
                      count: model.streak.count,
                      onTap: () => openPuzzle(context, currentDaily),
                    )
                  else
                    _DailyCard(
                      palette: palette,
                      done: dailyDone,
                      time: result == null
                          ? null
                          : formatTime(
                              Duration(milliseconds: result.milliseconds),
                            ),
                      action: result != null
                          ? 'View result'
                          : model.hasAttempt(currentDaily)
                          ? 'Resume'
                          : 'Play daily',
                      onTap: () => openPuzzle(context, currentDaily),
                    ),
                  const SizedBox(height: 10),
                  _TimeAttackCard(
                    palette: palette,
                    running: attackRunning,
                    best: model.attackBest,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const _AttackSetup()),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Your progress',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: palette.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ShortcutRow(
                    children: [
                      _ActivityTile(
                        palette: palette,
                        title: 'Journey',
                        subtitle: '${model.levelsSolved} solved',
                        icon: _UiArtIcon(
                          assetPath: 'assets/art/ui/compass.webp',
                          fallback: GameArt(ArtKind.levels, size: 32),
                          size: 32,
                        ),
                        onTap: () => _openJourney(context),
                      ),
                      _ActivityTile(
                        palette: palette,
                        title: 'Achievements',
                        subtitle: availableAchievements == 0
                            ? 'Rewards'
                            : '$availableAchievements ready',
                        icon: const GameArt(ArtKind.trophy, size: 34),
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PlayGamesView(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Explore',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: palette.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _StoreCard(
                    palette: palette,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => const StoreView()),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ShortcutRow(
                    children: [
                      _ActivityTile(
                        palette: palette,
                        title: 'Research',
                        subtitle: researched > 0
                            ? '$researched unlocked'
                            : 'Permanent upgrades',
                        icon: GameArt(ArtKind.research, size: 30),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const ProgressionView(),
                          ),
                        ),
                      ),
                      _ActivityTile(
                        palette: palette,
                        title: 'Boosts',
                        featured: active > 0,
                        subtitle: active > 0
                            ? '$active on'
                            : owned > 0
                            ? '$owned ready'
                            : '2×–4× multipliers',
                        icon: GameArt(ArtKind.bolt, size: 30),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const ProgressionView(boosts: true),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (model.developerMode) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => const DeveloperView(),
                        ),
                      ),
                      icon: const Icon(Icons.bug_report_outlined),
                      label: const Text('Developer dashboard'),
                    ),
                  ],
                  if (model.storageError)
                    const Padding(
                      padding: EdgeInsets.only(top: 14),
                      child: Text('Local progress is temporarily unavailable.'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CampaignHeroCard extends StatelessWidget {
  const _CampaignHeroCard({
    required this.palette,
    required this.theme,
    required this.equippedTip,
    required this.chapterNameText,
    required this.chapterProgress,
    required this.playLabel,
    required this.onPlay,
  });

  final BoardPalette palette;
  final PathwiseTheme theme;
  final PathTip equippedTip;
  final String chapterNameText;
  final int chapterProgress;
  final String playLabel;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final tipPath = tipAssetPath(equippedTip);
    final biomePath = biomeAssetPath(biomeForTheme(theme));
    final scrimLeft = palette.surface.withValues(
      alpha: palette.dark ? .92 : .94,
    );
    final scrimMid = palette.surface.withValues(
      alpha: palette.dark ? .76 : .80,
    );
    final scrimRight = palette.surface.withValues(
      alpha: palette.dark ? .26 : .30,
    );

    return Material(
      color: palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GameTokens.cardRadius),
        side: BorderSide(color: palette.cardEdge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            children: [
              Positioned.fill(
                child: Image.asset(
                  biomePath,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          palette.route.withValues(alpha: .22),
                          palette.surface,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [scrimLeft, scrimMid, scrimRight],
                      stops: const [0.0, 0.56, 1.0],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 14, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            chapterNameText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: palette.ink,
                                  fontWeight: FontWeight.w800,
                                  height: 1.12,
                                ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '$chapterProgress / $chapterSize puzzles',
                            style: TextStyle(
                              color: palette.mutedInk,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              GameTokens.pillRadius,
                            ),
                            child: LinearProgressIndicator(
                              minHeight: 8,
                              value: (chapterProgress / chapterSize).clamp(
                                0.0,
                                1.0,
                              ),
                              backgroundColor: palette.track,
                              color: palette.route,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 82,
                      height: 82,
                      child: Image.asset(
                        tipPath,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: _TactilePlayButton(
              palette: palette,
              label: playLabel,
              onPressed: onPlay,
            ),
          ),
        ],
      ),
    );
  }
}

class _TactilePlayButton extends StatelessWidget {
  const _TactilePlayButton({
    required this.palette,
    required this.label,
    required this.onPressed,
  });

  final BoardPalette palette;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [palette.buttonTop, palette.buttonBottom],
      ),
      borderRadius: BorderRadius.circular(14),
      boxShadow: [
        BoxShadow(
          color: palette.route.withValues(alpha: palette.dark ? .14 : .12),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        shadowColor: Colors.transparent,
        foregroundColor: palette.onRoute,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: onPressed,
      icon: const PathIcon(ControlGlyph.play),
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
  );
}

class _PendingTreasureBanner extends StatelessWidget {
  const _PendingTreasureBanner({
    required this.palette,
    required this.count,
    required this.onTap,
  });

  final BoardPalette palette;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    selected: true,
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(
      children: [
        GameArt(ArtKind.treasure, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Chapter treasures · $count',
            style: TextStyle(
              color: palette.ink,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
        ),
        ActionPill(label: 'Claim', tone: ActionTone.primary, onTap: onTap),
      ],
    ),
  );
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(15) > 18) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [children.first, const SizedBox(height: 10), children.last],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: children.first),
            const SizedBox(width: 10),
            Expanded(child: children.last),
          ],
        ),
      );
    },
  );
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({
    required this.palette,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.featured = false,
  });

  final BoardPalette palette;
  final String title;
  final String? subtitle;
  final Widget icon;
  final bool featured;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    selected: featured,
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    child: Row(
      children: [
        icon,
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: featured ? palette.route : palette.mutedInk,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _UiArtIcon extends StatelessWidget {
  const _UiArtIcon({
    required this.assetPath,
    required this.fallback,
    this.size = 32,
  });

  final String assetPath;
  final Widget fallback;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    ),
  );
}

/// Compact icon-and-number counter in the header row.
class _CounterChip extends StatelessWidget {
  const _CounterChip({
    required this.art,
    required this.palette,
    required this.value,
    required this.label,
    required this.onTap,
    this.muted = false,
    super.key,
  });

  final ArtKind art;
  final bool muted;
  final BoardPalette palette;
  final String value, label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkResponse(
      onTap: onTap,
      radius: 32,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: GameTokens.minTouch),
        child: Center(
          widthFactor: 1,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: palette.quiet,
              borderRadius: BorderRadius.circular(GameTokens.pillRadius),
              border: Border.all(color: palette.cardEdge),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (muted)
                  ColorFiltered(
                    colorFilter: const ColorFilter.matrix([
                      .2126,
                      .7152,
                      .0722,
                      0,
                      0,
                      .2126,
                      .7152,
                      .0722,
                      0,
                      0,
                      .2126,
                      .7152,
                      .0722,
                      0,
                      0,
                      0,
                      0,
                      0,
                      1,
                      0,
                    ]),
                    child: GameArt(art, size: 20),
                  )
                else
                  GameArt(art, size: 20),
                const SizedBox(width: 6),
                Text(
                  value,
                  style: TextStyle(
                    color: palette.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _StreakRecoveryCard extends StatelessWidget {
  const _StreakRecoveryCard({
    required this.palette,
    required this.count,
    required this.onTap,
  });

  final BoardPalette palette;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    onTap: onTap,
    selected: true,
    color: Color.alphaBlend(
      palette.accent.withValues(alpha: .22),
      palette.card,
    ),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        const GameArt(ArtKind.flame, size: 44),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Restore your $count-day streak',
            style: TextStyle(
              color: palette.ink,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Icon(Icons.arrow_forward_rounded, color: palette.ink, size: 26),
      ],
    ),
  );
}

class _DailyCard extends StatelessWidget {
  const _DailyCard({
    required this.palette,
    required this.done,
    required this.time,
    required this.action,
    required this.onTap,
  });

  final BoardPalette palette;
  final int done;
  final String? time;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    onTap: onTap,
    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 268 ||
            (constraints.maxWidth < 290 &&
                MediaQuery.textScalerOf(context).scale(1) > 1.2);
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Daily challenge',
                maxLines: 1,
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 4,
              children: [
                _OnRoutePips(done: done, palette: palette),
                if (time != null)
                  Text(
                    time!,
                    style: TextStyle(
                      color: palette.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],
        );
        final pill = ActionPill(
          label: action,
          tone: done >= dailyCheckpointCount
              ? ActionTone.selected
              : ActionTone.primary,
          onTap: onTap,
        );
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              info,
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerRight, child: pill),
            ],
          );
        }
        return Row(
          children: [
            GameArt(ArtKind.calendar, size: 36),
            const SizedBox(width: 12),
            Expanded(child: info),
            const SizedBox(width: 8),
            pill,
          ],
        );
      },
    ),
  );
}

/// Three stage pips drawn on the daily card.
class _OnRoutePips extends StatelessWidget {
  const _OnRoutePips({required this.done, required this.palette});
  final int done;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$done of $dailyCheckpointCount puzzles solved today',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < dailyCheckpointCount; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < done ? palette.accent : Colors.transparent,
              border: Border.all(
                color: i < done
                    ? palette.accent
                    : palette.route.withValues(alpha: .6),
                width: 2,
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _TimeAttackCard extends StatelessWidget {
  const _TimeAttackCard({
    required this.palette,
    required this.running,
    required this.best,
    required this.onTap,
  });

  final BoardPalette palette;
  final bool running;
  final int best;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    selected: running,
    onTap: onTap,
    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
    child: Row(
      children: [
        GameArt(ArtKind.timer, size: 36),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Time Attack',
                style: TextStyle(
                  color: palette.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                running
                    ? 'Run in progress'
                    : best > 0
                    ? 'Best $best'
                    : '1 · 3 · 5 min rush',
                style: TextStyle(
                  color: running ? palette.route : palette.mutedInk,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        ActionPill(
          label: running ? 'Resume' : 'Start',
          tone: running ? ActionTone.primary : ActionTone.quiet,
          onTap: onTap,
        ),
      ],
    ),
  );
}

/// Full-width illustrated Store destination.
class _StoreCard extends StatelessWidget {
  const _StoreCard({required this.palette, required this.onTap});
  final BoardPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    key: const ValueKey('store-card'),
    onTap: onTap,
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: Row(
      children: [
        GameArt(ArtKind.store, size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Store',
                style: TextStyle(
                  color: palette.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Themes, tips & more',
                style: TextStyle(
                  color: palette.mutedInk,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: palette.mutedInk),
      ],
    ),
  );
}

class _WheelCard extends StatefulWidget {
  const _WheelCard({
    required this.palette,
    required this.spinReady,
    required this.waitSeconds,
    required this.onTap,
    super.key,
  });

  final BoardPalette palette;
  final bool spinReady;
  final int waitSeconds;
  final VoidCallback onTap;

  @override
  State<_WheelCard> createState() => _WheelCardState();
}

class _WheelCardState extends State<_WheelCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _WheelCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.waitSeconds != widget.waitSeconds ||
        oldWidget.spinReady != widget.spinReady) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    if (!widget.spinReady && widget.waitSeconds > 0) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wait = context.read<AppModel>().fortuneWait;
    final ready = widget.spinReady || wait == 0;
    return Semantics(
      button: true,
      label: ready
          ? 'Fortune Wheel, free spin ready'
          : 'Fortune Wheel, ${fortuneCountdown(wait)}',
      child: GameCard(
        selected: ready,
        onTap: widget.onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _UiArtIcon(
              assetPath: 'assets/art/ui/wheel_ticket.webp',
              fallback: const GameArt(ArtKind.wheel, size: 30),
              size: 30,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Fortune Wheel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.palette.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    ready ? 'Free spin' : fortuneCountdown(wait),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ready
                          ? widget.palette.route
                          : widget.palette.mutedInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttackSetup extends StatelessWidget {
  const _AttackSetup();

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final running = model.attack?.finished == false;
    return Scaffold(
      appBar: AppBar(title: const Text('Time Attack')),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  GameCard(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        GameArt(ArtKind.timer, size: 48),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Beat the clock',
                                style: TextStyle(
                                  color: palette.ink,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Solve as many puzzles as you can before time runs out.',
                                style: TextStyle(
                                  color: palette.mutedInk,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final minutes in [1, 3, 5])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GameCard(
                        selected: model.attackMinutes == minutes,
                        onTap: running
                            ? null
                            : () => model.selectAttackMinutes(minutes),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        semanticLabel:
                            '$minutes minutes. Best ${model.attackBestFor(minutes)} points',
                        child: Row(
                          children: [
                            GameArt(ArtKind.timer, size: 34),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                '$minutes min',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22,
                                ),
                              ),
                            ),
                            GameArt(ArtKind.trophy, size: 22),
                            const SizedBox(width: 6),
                            Text(
                              '${model.attackBestFor(minutes)} pts',
                              style: TextStyle(
                                color: palette.mutedInk,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  _TactilePlayButton(
                    palette: palette,
                    label: running ? 'Resume' : 'Play',
                    onPressed: () => openPuzzle(
                      context,
                      const PuzzleId.attack('start/0'),
                      timeAttack: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
