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
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../viewmodels/home_viewmodel.dart';
import '../viewmodels/streak_viewmodel.dart';
import '../viewmodels/time_attack_viewmodel.dart';
import 'campaign_journey_view.dart';
import 'cloud_save_section.dart';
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
          content: Text('Time Attack could not start. Try again.'),
        ),
      );
      return;
    }
  } else {
    unawaited(vm.preparePuzzle(id, replay: replay));
  }
  final navigator = Navigator.of(context);
  final origin = ModalRoute.of(context);
  MaterialPageRoute<void>? journey;
  var returning = false;
  late final MaterialPageRoute<void> puzzle;
  puzzle = MaterialPageRoute(
    builder: (routeContext) => PuzzleView(
      onReturnToLevels: () async {
        if (returning) return;
        returning = true;
        try {
          await CampaignJourneyView.prepare(routeContext);
          if (!routeContext.mounted || !puzzle.isCurrent) return;
          if (fromJourney) {
            navigator.pop();
          } else {
            // Replacing the results keeps them in the transition until the
            // map is ready to paint. A pop followed by a push exposes Home.
            journey = MaterialPageRoute(
              builder: (_) => const CampaignJourneyView(),
            );
            unawaited(navigator.pushReplacement<void, void>(journey!));
          }
        } finally {
          returning = false;
        }
      },
    ),
  );
  await navigator.push(puzzle);
  // Clearing the active puzzle earlier makes the exiting route rebuild as an
  // empty widget while Android can still see it.
  await puzzle.completed;
  final finished = model.completedThisVisit;
  bool canPresent() =>
      context.mounted &&
      !model.adFree &&
      (journey ?? origin)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  await vm.handlePuzzleExit(
    completedBeforeExit: !timeAttack && finished,
    canPresentAd: canPresent(),
    stillPresent: () => canPresent() && model.activeId == null,
  );
  if (!timeAttack && finished && canPresent()) {
    unawaited(
      ads.prepare(canPresent: () => canPresent() && model.activeId == null),
    );
  }
}

Future<void> _openJourney(BuildContext context) async {
  if (ModalRoute.isCurrentOf(context) != true) return;
  await Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const CampaignJourneyView()));
}

class MainMenuView extends StatefulWidget {
  const MainMenuView({
    this.offerPendingFortune = false,
    this.offerLevelOneDemo = false,
    super.key,
  });

  final bool offerLevelOneDemo;
  final bool offerPendingFortune;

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
      unawaited(CampaignJourneyView.prepare(context));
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
        (!widget.offerPendingFortune && !widget.offerLevelOneDemo) ||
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
    if (widget.offerPendingFortune && model.pendingFortune != null) {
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
        model.dailyRecoveryDate,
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
    final vm = HomeViewModel(model: model, ads: context.read<AdService>());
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
    final streakPresentation = StreakViewModel(model);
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
                        style: GameText.display(palette)
                            .copyWith(letterSpacing: -0.8),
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
                    icon: const Icon(Icons.bar_chart_rounded),
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsView()),
                    ),
                    icon: const Icon(Icons.settings_rounded),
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
                  if (model.storageError) ...[
                    GameCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              model.storage.isProtected
                                  ? 'This device’s save couldn’t be read.'
                                  : 'Progress couldn’t be saved. Try again when storage is available.',
                              style: GameText.label(palette),
                            ),
                          ),
                          if (model.storage.isProtected)
                            GameButton(
                              label: 'Open cloud save',
                              variant: GameButtonVariant.secondary,
                              expand: false,
                              onPressed: () => openCloudSave(context),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: GameTokens.spaceXs),
                  ],
                  _CampaignHeroCard(
                    palette: palette,
                    theme: model.theme,
                    equippedTip: model.equippedTip,
                    chapter: chapter,
                    chapterNameText: chapterName(chapter),
                    chapterProgress: chapterProgress,
                    playLabel: model.highestUnlocked == 1
                        ? 'Play level 1'
                        : 'Continue · Level ${model.highestUnlocked}',
                    onPlay: () => openPuzzle(
                      context,
                      PuzzleId.level(model.highestUnlocked),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _CounterChip(
                        key: const ValueKey('streak-chip'),
                        art: streakPresentation.flameAsset,
                        muted: streakPresentation.flameMuted,
                        palette: palette,
                        value: '${model.streak.count}',
                        label: recoveryDay == null
                            ? 'Daily streak, ${_dayCount(model.streak.count)}'
                            : 'Daily streak on hold, ${_dayCount(model.streak.count)}',
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(builder: (_) => const StreakView()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _CounterChip(
                        key: const ValueKey('hint-chip'),
                        art: SemanticAsset.hint,
                        palette: palette,
                        value: '${model.hintsRemaining}',
                        label:
                            '${model.hintsRemaining} ${model.hintsRemaining == 1 ? 'hint' : 'hints'}. Get hints',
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
                            unavailable: model.storageError,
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
                      status: vm.dailyStatus(
                        hasResult: result != null,
                        current: currentDaily,
                      ),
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
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: _MenuSection('Your progress', palette),
                  ),
                  const SizedBox(height: 10),
                  _ShortcutRow(
                    children: [
                      _ActivityTile(
                        palette: palette,
                        title: 'Journey',
                        subtitle: '${model.levelsSolved} solved',
                        icon: const SemanticAssetImage(
                          SemanticAsset.journeyCompass,
                          size: 38,
                        ),
                        onTap: () => _openJourney(context),
                      ),
                      _ActivityTile(
                        palette: palette,
                        title: 'Achievements',
                        subtitle: availableAchievements == 0
                            ? 'No rewards waiting'
                            : availableAchievements == 1
                            ? '1 reward ready'
                            : '$availableAchievements rewards ready',
                        icon: const SemanticAssetImage(
                          SemanticAsset.achievementTrophy,
                          size: 34,
                        ),
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PlayGamesView(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: _MenuSection('Explore', palette),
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
                            ? '$researched ${researched == 1 ? 'upgrade' : 'upgrades'} unlocked'
                            : 'Permanent upgrades',
                        icon: SemanticAssetImage(
                          SemanticAsset.achievementResearch,
                          size: 30,
                        ),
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
                            ? '$active active'
                            : owned > 0
                            ? '$owned ready to use'
                            : '2×–4× multipliers',
                        icon: const SemanticAssetImage(
                          SemanticAsset.boostsNavigation,
                          size: 30,
                        ),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuSection extends StatelessWidget {
  const _MenuSection(this.label, this.palette);
  final String label;
  final BoardPalette palette;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(flex: 4, child: Text(label, style: GameText.heading(palette))),
      const SizedBox(width: 12),
      Expanded(
        child: Divider(color: palette.ink.withValues(alpha: .18), height: 1),
      ),
    ],
  );
}

class _CampaignHeroCard extends StatelessWidget {
  const _CampaignHeroCard({
    required this.palette,
    required this.theme,
    required this.equippedTip,
    required this.chapter,
    required this.chapterNameText,
    required this.chapterProgress,
    required this.playLabel,
    required this.onPlay,
  });

  final BoardPalette palette;
  final PathwiseTheme theme;
  final PathTip equippedTip;
  final int chapter;
  final String chapterNameText;
  final int chapterProgress;
  final String playLabel;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final tipPath = tipAssetPath(equippedTip);
    final contrast =
        MediaQuery.highContrastOf(context) || theme == PathwiseTheme.signal;
    final ink = contrast ? palette.ink : const Color(0xfffffaf0);
    final scene = vistaAssetPath(biomeForChapter(chapter));
    return Material(
      color: contrast ? palette.surface : const Color(0xff132d29),
      elevation: contrast ? 0 : 4,
      shadowColor: Colors.black38,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: palette.cardEdge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (!contrast)
            Positioned.fill(
              child: Image.asset(
                scene,
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                excludeFromSemantics: true,
              ),
            ),
          if (!contrast)
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xf5102724),
                      Color(0xd518302c),
                      Color(0x2014302b),
                      Color(0x0014302b),
                    ],
                    stops: [0, .41, .76, 1],
                  ),
                ),
              ),
            ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CHAPTER ${chapter + 1}',
                            style: TextStyle(
                              fontSize: 11.5,
                              letterSpacing: 1.45,
                              fontWeight: FontWeight.w800,
                              color: contrast ? ink : const Color(0xffffdf95),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            chapterNameText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GameText.display(palette)
                                .copyWith(fontSize: 28, color: ink),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$chapterProgress / $chapterSize puzzles',
                            style: GameText.numeric(
                              GameText.label(palette).copyWith(color: ink),
                            ),
                          ),
                          const SizedBox(height: 5),
                          LinearProgressIndicator(
                            value: chapterProgress / chapterSize,
                            semanticsLabel: 'Chapter progress',
                            minHeight: 5,
                            borderRadius: BorderRadius.circular(4),
                            backgroundColor: ink.withValues(alpha: .26),
                            color: contrast
                                ? palette.route
                                : const Color(0xffffd36e),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Image.asset(
                      tipPath,
                      width: 88,
                      height: 88,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: GameButton(
                  label: playLabel,
                  icon: Icons.play_arrow_rounded,
                  onPressed: onPlay,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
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
        SemanticAssetImage(SemanticAsset.treasureClosed, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            count == 1
                ? 'Chapter treasure ready to claim'
                : '$count chapter treasures ready to claim',
            style: GameText.label(palette)
                .copyWith(fontWeight: FontWeight.w800),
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
    semanticLabel: subtitle == null ? title : '$title. $subtitle',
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

  final SemanticAsset art;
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
              color: palette.surface,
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
                    child: SemanticAssetImage(art, size: 20),
                  )
                else
                  SemanticAssetImage(art, size: 20),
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
          child: const SemanticAssetImage(SemanticAsset.streakFlame, size: 44),
        ),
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
    required this.status,
    required this.time,
    required this.action,
    required this.onTap,
  });

  final BoardPalette palette;
  final int done;
  final DailyStatus status;
  final String? time;
  final String action;
  final VoidCallback onTap;

  String get statusText => switch (status) {
    DailyStatus.completed => 'Completed${time == null ? '' : ' in $time'}',
    DailyStatus.inProgress =>
      'In progress, $done of $dailyCheckpointCount solved',
    DailyStatus.notStarted => 'Not started, $dailyCheckpointCount puzzles',
  };

  @override
  Widget build(BuildContext context) => GameCard(
    onTap: onTap,
    semanticLabel: 'Daily Challenge. $statusText. $action',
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
                'Daily Challenge',
                maxLines: 1,
                style: GameText.heading(palette),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              statusText,
              style: GameText.numeric(
                GameText.caption(palette).copyWith(
                  color: status == DailyStatus.completed
                      ? palette.route
                      : palette.mutedInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _OnRoutePips(done: done, palette: palette),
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
            const SemanticAssetImage(SemanticAsset.dailyChallenge, size: 36),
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
    container: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < dailyCheckpointCount; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          CheckpointIndicator(
            number: i + 1,
            size: 22,
            state: i < done
                ? CheckpointState.reached
                : i == done
                ? CheckpointState.current
                : CheckpointState.upcoming,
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
    semanticLabel: running
        ? 'Time Attack. Run in progress. Resume'
        : 'Time Attack. ${best > 0 ? 'Best $best points' : 'Not played yet'}. Start',
    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
    child: Row(
      children: [
        SemanticAssetImage(SemanticAsset.timeAttack, size: 36),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Time Attack', style: GameText.heading(palette)),
              const SizedBox(height: 2),
              Text(
                running
                    ? 'Run in progress'
                    : best > 0
                    ? 'Best $best points'
                    : '1, 3 or 5 minutes',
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
    semanticLabel: 'Store. Themes, path tips and more',
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    child: Row(
      children: [
        SemanticAssetImage(SemanticAsset.store, size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Store', style: GameText.heading(palette)),
              const SizedBox(height: 2),
              Text(
                'Themes, path tips & more',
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
    required this.unavailable,
    required this.waitSeconds,
    required this.onTap,
    super.key,
  });

  final BoardPalette palette;
  final bool spinReady;
  final bool unavailable;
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
    final status = widget.unavailable
        ? 'Unavailable'
        : wait < 0
        ? 'Free spin paused'
        : ready
        ? 'Free spin'
        : fortuneCountdown(wait);
    return Semantics(
      button: true,
      enabled: !widget.unavailable,
      label: 'Fortune Wheel, $status',
      child: GameCard(
        selected: ready && !widget.unavailable,
        onTap: widget.unavailable ? null : widget.onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SemanticAssetImage(SemanticAsset.fortuneWheel, size: 30),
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
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GameText.numeric(
                      TextStyle(
                        color: ready && !widget.unavailable
                            ? widget.palette.route
                            : widget.palette.mutedInk,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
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
    final vm = TimeAttackViewModel(model);
    final palette = BoardPalette.palettes[model.theme]!;
    return Scaffold(
      appBar: AppBar(
        leading: pageBackButton(context),
        title: const Text('Time Attack'),
      ),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: GameTokens.contentWidth,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(GameTokens.margin),
                      children: [
                        GameCard(
                          padding: const EdgeInsets.all(GameTokens.margin),
                          child: Row(
                            children: [
                              const SemanticAssetImage(
                                SemanticAsset.timeAttack,
                                size: 48,
                              ),
                              const SizedBox(width: GameTokens.spaceSm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Beat the clock',
                                      style: GameText.title(palette),
                                    ),
                                    const SizedBox(height: GameTokens.space2xs),
                                    Text(
                                      vm.running
                                          ? 'Resume your run where you left off.'
                                          : 'Solve as many puzzles as you can before time runs out.',
                                      style: GameText.body(palette),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: GameTokens.spaceMd),
                        if (!vm.running)
                          Semantics(
                            header: true,
                            child: Text(
                              'Choose a duration',
                              style: GameText.heading(palette),
                            ),
                          ),
                        const SizedBox(height: GameTokens.spaceXs),
                        for (final option in vm.options)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: GameTokens.spaceXs,
                            ),
                            child: GameCard(
                              selected: vm.selectedMinutes == option.minutes,
                              onTap: vm.running
                                  ? null
                                  : () => vm.select(option.minutes),
                              padding: const EdgeInsets.symmetric(
                                horizontal: GameTokens.margin,
                                vertical: GameTokens.spaceSm,
                              ),
                              semanticLabel:
                                  '${option.minutes} ${option.minutes == 1 ? 'minute' : 'minutes'}. ${option.best == null ? 'No record yet' : 'Best ${option.best} points'}',
                              child: Row(
                                children: [
                                  Icon(
                                    vm.selectedMinutes == option.minutes
                                        ? Icons.radio_button_checked_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    color: palette.route,
                                  ),
                                  const SizedBox(width: GameTokens.spaceSm),
                                  Expanded(
                                    child: Text(
                                      '${option.minutes} ${option.minutes == 1 ? 'minute' : 'minutes'}',
                                      style: GameText.title(palette),
                                    ),
                                  ),
                                  const SemanticAssetImage(
                                    SemanticAsset.achievementTrophy,
                                    size: 22,
                                  ),
                                  const SizedBox(width: GameTokens.space2xs),
                                  Text(
                                    option.best == null
                                        ? 'No record yet'
                                        : 'Best ${option.best}',
                                    style: GameText.numeric(
                                      GameText.label(palette)
                                          .copyWith(color: palette.mutedInk),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      GameTokens.margin,
                      GameTokens.spaceXs,
                      GameTokens.margin,
                      GameTokens.spaceMd,
                    ),
                    child: GameButton(
                      label: vm.startLabel,
                      icon: Icons.play_arrow_rounded,
                      onPressed: () => openPuzzle(
                        context,
                        const PuzzleId.attack('start/0'),
                        timeAttack: true,
                      ),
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

String _dayCount(int count) => count == 1 ? '1 day' : '$count days';
