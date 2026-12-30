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
import '../model/user_preferences.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import '../viewmodels/home_viewmodel.dart';
import '../viewmodels/streak_viewmodel.dart';
import '../viewmodels/time_attack_viewmodel.dart';
import 'campaign_journey_view.dart';
import 'cloud_save_section.dart';
import 'components/chapter_reward_dialog.dart';
import 'connection_view.dart';
import 'developer_view.dart';
import 'fortune_view.dart';
import 'game_navigation.dart';
import 'level_one_demo.dart';
import 'play_games_view.dart';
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
  if (!fromJourney &&
      id.mode == PlayMode.levels &&
      !replay &&
      id.level == model.highestUnlocked &&
      id.level > 1 &&
      (id.level - 1) % chapterSize == 0 &&
      model.chapterReady(chapterFor(id.level) - 1)) {
    await _openJourney(context);
    return;
  }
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
          // Start decoding during the transition without blocking navigation.
          if (!fromJourney)
            unawaited(CampaignJourneyView.prepare(routeContext));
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
  unawaited(CampaignJourneyView.prepare(context));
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
  final _scroll = ScrollController();
  bool _launchChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLaunch();
    });
  }

  bool _eligibleForWarmup = false;
  bool _wasOnline = false;

  void _warmAds() {
    if (!mounted) return;
    final model = context.read<AppModel>();
    bool current() =>
        mounted &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        !model.adFree &&
        model.onlineReady &&
        model.activeId == null &&
        ModalRoute.isCurrentOf(context) == true;
    if (model.onlineReady &&
        !model.adFree &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      // A quick Start tap may already have covered Home. Only Home can
      // present a form, but previously granted consent can still warm ads.
      unawaited(context.read<AdService>().prepare(canPresent: current));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkLaunch();
        _warmAds();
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
    _scroll.dispose();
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
    // Connectivity usually finishes checking after the first frame.
    final online = context.select((AppModel m) => m.onlineReady && !m.adFree);
    final eligible =
        ModalRoute.isCurrentOf(context) == true &&
        online &&
        model.activeId == null;
    if ((online && !_wasOnline) || (eligible && !_eligibleForWarmup)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _warmAds());
    }
    _wasOnline = online;
    _eligibleForWarmup = eligible;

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
    final dailyDone = recoveryDay == null && result != null
        ? dailyCheckpointCount
        : currentDaily.checkpoint == null
        ? dailyCheckpointCount - 1
        : currentDaily.checkpoint! - 1;
    final attackRunning = model.attack != null && !model.attack!.finished;

    void push(Widget page) =>
        Navigator.of(context)
            .push<void>(MaterialPageRoute(builder: (_) => page));
    final window = MediaQuery.sizeOf(context);
    final usable = window.width - MediaQuery.paddingOf(context).horizontal;
    final wide = usable >= 740 && window.width > window.height;
    // Keep the hero above the activities on portrait tablets.
    final homeWidth = wide
        ? 1060.0
        : usable >= 600
        ? 680.0
        : 530.0;
    final campaign = <Widget>[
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
        onPlay: () =>
            openPuzzle(context, PuzzleId.level(model.highestUnlocked)),
      ),
      const SizedBox(height: 10),
      _WheelCard(
        key: const ValueKey('wheel-tile'),
        palette: palette,
        unavailable: model.storageError,
        waitMs: model.fortuneWait,
        onTap: _openWheel,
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
          onTap: () =>
              showChapterReward(context, model.pendingChapterChests.first),
        ),
      ],
    ];
    final activities = <Widget>[
      _ShortcutRow(
        children: [
          _ModeCard(
            palette: palette,
            art: recoveryDay == null
                ? SemanticAsset.dailyChallenge
                : SemanticAsset.streakRekindling,
            title: recoveryDay == null
                ? 'Daily Challenge'
                : 'Restore your ${model.streak.count}-day streak',
            detail: recoveryDay != null
                ? 'Missed challenge'
                : result != null
                ? 'Solved in ${formatTime(Duration(milliseconds: result.milliseconds))}'
                : '$dailyDone of $dailyCheckpointCount solved',
            action: result != null && recoveryDay == null
                ? 'View result'
                : model.hasAttempt(currentDaily)
                ? 'Resume'
                : 'Play daily',
            onTap: () => openPuzzle(context, currentDaily),
          ),
          _ModeCard(
            palette: palette,
            art: SemanticAsset.timeAttack,
            title: 'Time Attack',
            detail: attackRunning
                ? 'Run in progress'
                : model.attackBest > 0
                ? 'Best ${model.attackBest} points'
                : '1, 3 or 5 minutes',
            action: attackRunning ? 'Resume' : 'Start',
            onTap: () => push(const _AttackSetup()),
          ),
        ],
      ),
      const SizedBox(height: 14),
      if (chapterProgress < chapterSize && !model.chapterClaimed(chapter)) ...[
        _ChapterGoal(
          chapter: chapter,
          palette: palette,
          cleared: chapterProgress,
          onTap: () => _openJourney(context),
        ),
        const SizedBox(height: 8),
      ],
      if (availableAchievements > 0)
        ListTile(
          leading: const SemanticAssetImage(
            SemanticAsset.achievementTrophy,
            size: 30,
          ),
          title: Text('Achievements', style: GameText.label(palette)),
          subtitle: Text(
            '$availableAchievements ready to claim',
            style: GameText.caption(palette),
          ),
          trailing: const PathIcon(PathGlyph.chevron),
          onTap: () => push(const PlayGamesView()),
        ),
      if (model.developerMode) ...[
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const DeveloperView()),
          ),
          icon: const PathIcon(PathGlyph.bug),
          label: const Text('Developer dashboard'),
        ),
      ],
    ];
    return Scaffold(
      bottomNavigationBar: GameNavigation(
        tab: GameTab.home,
        onHome: () {
          if (MediaQuery.disableAnimationsOf(context)) {
            _scroll.jumpTo(0);
          } else {
            _scroll.animateTo(
              0,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOut,
            );
          }
        },
      ),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: homeWidth),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          BalanceChip(
                            coins: model.coinBalance,
                            onTap: () => Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const StoreView(
                                  section: StoreSection.coins,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _CounterChip(
                            key: const ValueKey('streak-chip'),
                            art: streakPresentation.flameAsset,
                            palette: palette,
                            value: '${model.streak.count}',
                            label: recoveryDay == null
                                ? 'Daily streak, ${_dayCount(model.streak.count)}'
                                : 'Daily streak on hold, ${_dayCount(model.streak.count)}',
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => const StreakView(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _CounterChip(
                            key: const ValueKey('hint-chip'),
                            art: SemanticAsset.hint,
                            palette: palette,
                            value: '${model.hintsRemaining}',
                            label:
                                '${model.hintsRemaining} ${model.hintsRemaining == 1 ? 'hint' : 'hints'}. Get hints',
                            onTap: () => showHintShop(context, model),
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Statistics',
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => const StatisticsView()),
                    ),
                    icon: const PathIcon(PathGlyph.chart),
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsView()),
                    ),
                    icon: const PathIcon(PathGlyph.settings),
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
              constraints: BoxConstraints(maxWidth: homeWidth),
              child: LayoutBuilder(
                builder: (context, bounds) => ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (wide && bounds.maxWidth >= 740)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Column(children: campaign)),
                          const SizedBox(width: GameTokens.margin),
                          Expanded(child: Column(children: activities)),
                        ],
                      )
                    else ...[
                      ...campaign,
                      const SizedBox(height: 16),
                      ...activities,
                    ],
                  ],
                ),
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
    const inset = GameTokens.spaceMd;
    const playRadius = 16.0;
    final showCompanion =
        equippedTip != PathTip.classic &&
        MediaQuery.textScalerOf(context).scale(16) <= 20;
    final contrast =
        MediaQuery.highContrastOf(context) || theme == PathwiseTheme.signal;
    final ink = contrast ? palette.ink : const Color(0xfffffaf0);
    final scene = themeBackground(theme);
    return Material(
      color: contrast ? palette.surface : const Color(0xff132d29),
      elevation: contrast ? 0 : 1,
      shadowColor: Colors.black38,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          GameTokens.outerRadius(playRadius, inset),
        ),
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
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Color(0xf5102724),
                      Color(0xda18302c),
                      Color(0x2014302b),
                      Color(0x0014302b),
                    ],
                    stops: [0, .31, .66, 1],
                  ),
                ),
              ),
            ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  22,
                  contrast
                      ? 32
                      : (MediaQuery.sizeOf(context).height * .25).clamp(
                          92.0,
                          218.0,
                        ),
                  16,
                  20,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chapter ${chapter + 1}  ·  $chapterProgress/$chapterSize solved',
                            style: GameText.numeric(
                              GameText.caption(palette).copyWith(
                                fontSize: 13,
                                color: contrast ? ink : const Color(0xffffe4aa),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            chapterNameText,
                            style: GameText.display(palette)
                                .copyWith(fontSize: 32, color: ink),
                          ),
                        ],
                      ),
                    ),
                    if (showCompanion) ...[
                      const SizedBox(width: 12),
                      Image.asset(
                        tipAssetPath(equippedTip),
                        width: 56,
                        height: 56,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(inset, 0, inset, inset),
                child: GameButton(
                  cornerRadius: playRadius,
                  label: playLabel,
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

class _ChapterGoal extends StatelessWidget {
  final int chapter;
  const _ChapterGoal({
    required this.chapter,
    required this.palette,
    required this.cleared,
    required this.onTap,
  });

  final BoardPalette palette;
  final int cleared;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GameCard(
    onTap: onTap,
    semanticLabel:
        'Chapter treasure. $cleared of $chapterSize puzzles solved. ${chapterRewardCoins(chapter)} coins and $chapterRewardHints hint. Open Journey',
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Row(
      children: [
        const SemanticAssetImage(SemanticAsset.treasureClosed, size: 66),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Chapter treasure', style: GameText.heading(palette)),
              const SizedBox(height: 3),
              Text(
                '${chapterRewardCoins(chapter)} coins · $chapterRewardHints hint',
                style: GameText.caption(palette),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: cleared / chapterSize,
                      color: palette.route,
                      backgroundColor: palette.cardEdge,
                      borderRadius: BorderRadius.circular(6),
                      minHeight: 7,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$cleared/$chapterSize',
                    style: GameText.caption(palette),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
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

/// Compact icon-and-number counter in the header row.
class _CounterChip extends StatelessWidget {
  const _CounterChip({
    required this.art,
    required this.palette,
    required this.value,
    required this.label,
    required this.onTap,
    super.key,
  });

  final SemanticAsset art;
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
      radius: 28,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: GameTokens.minTouch,
          minWidth: GameTokens.minTouch,
        ),
        child: Center(
          widthFactor: 1,
          child: ResourcePill(
            icon: SemanticAssetImage(
              art,
              size: art == SemanticAsset.hint ? 20 : 25,
            ),
            value: Text(value, style: ResourcePill.style(palette)),
          ),
        ),
      ),
    ),
  );
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.palette,
    required this.art,
    required this.title,
    required this.detail,
    required this.action,
    required this.onTap,
  });
  final BoardPalette palette;
  final SemanticAsset art;
  final String title, detail, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GameCard(
    onTap: onTap,
    semanticLabel: '$title. $detail. $action',
    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
    child: Column(
      children: [
        SemanticAssetImage(art, size: 60),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: GameText.heading(palette).copyWith(fontSize: 17),
        ),
        const SizedBox(height: 4),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: GameText.caption(palette),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                action,
                style: GameText.label(palette).copyWith(color: palette.route),
              ),
            ),
            PathIcon(PathGlyph.chevron, size: 18, color: palette.route),
          ],
        ),
      ],
    ),
  );
}

class _WheelCard extends StatefulWidget {
  const _WheelCard({
    required this.palette,
    required this.unavailable,
    required this.waitMs,
    required this.onTap,
    super.key,
  });

  final BoardPalette palette;
  final bool unavailable;
  final int waitMs;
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
    if (oldWidget.waitMs != widget.waitMs) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    final wait = context.read<AppModel>().fortuneWait;
    if (wait > 0) {
      final interval = wait >= 3600000 ? 60000 : 1000;
      _timer = Timer(Duration(milliseconds: (wait - 1) % interval + 1), () {
        if (!mounted) return;
        setState(() {});
        _syncTimer();
      });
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
    final status = widget.unavailable || wait < 0
        ? 'Paused'
        : wait > 0
        ? fortuneCountdown(wait)
        : 'Free spin';
    final ready = !widget.unavailable && wait == 0;
    final p = widget.palette;
    return GameCard(
      onTap: widget.onTap,
      semanticLabel: 'Fortune Wheel, $status',
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          const SemanticAssetImage(SemanticAsset.fortuneWheel, size: 48),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 5,
              children: [
                Text(
                  'Fortune Wheel',
                  style: GameText.label(p)
                      .copyWith(fontWeight: FontWeight.w800),
                ),

                DecoratedBox(
                  decoration: BoxDecoration(
                    color: ready ? p.route : p.tile,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            status,
                            style: GameText.label(p)
                                .copyWith(color: ready ? p.onRoute : p.ink),
                          ),
                        ),
                        PathIcon(
                          PathGlyph.chevron,
                          size: 18,
                          color: ready ? p.onRoute : p.ink,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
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
      bottomNavigationBar: const GameNavigation(tab: GameTab.home),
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
                                  PathIcon(
                                    vm.selectedMinutes == option.minutes
                                        ? PathGlyph.selected
                                        : PathGlyph.unselected,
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
                      icon: PathGlyph.play,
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
