import 'dart:async';
import 'dart:math' as math;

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
        model.daily.key,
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
        model.hasAttempt(StreakViewModel(model).dailyTarget),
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
    final currentDaily = streakPresentation.dailyTarget;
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
    Widget cardColumn(List<Widget> cards) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: GameTokens.spaceSm,
      children: cards,
    );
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
      ],
      _CampaignHeroCard(
        key: const ValueKey('campaign-hero'),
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
        Align(
          alignment: Alignment.centerLeft,
          child: OfflineStatusChip(palette: palette),
        ),
      ],
      if (model.pendingChapterChests.isNotEmpty) ...[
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
        key: const ValueKey('home-challenges'),
        children: [
          _DailyChallengeCard(
            key: const ValueKey('daily-challenge-card'),
            palette: palette,
            recoveryDay: recoveryDay,
            streakCount: model.streak.count,
            completed: recoveryDay == null && result != null,
            inProgress:
                (recoveryDay != null || result == null) &&
                model.hasAttempt(currentDaily),
            onOpen: () => openPuzzle(context, currentDaily),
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
      if (chapterProgress < chapterSize && !model.chapterClaimed(chapter)) ...[
        _ChapterGoal(
          key: const ValueKey('chapter-goal'),
          chapter: chapter,
          palette: palette,
          cleared: chapterProgress,
          onTap: () => _openJourney(context),
        ),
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
                          Expanded(child: cardColumn(campaign)),
                          const SizedBox(width: GameTokens.spaceSm),
                          Expanded(child: cardColumn(activities)),
                        ],
                      )
                    else
                      cardColumn([...campaign, ...activities]),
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
    super.key,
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
    super.key,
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
  const _ShortcutRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(15) > 18) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: GameTokens.spaceSm,
          children: children,
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: children.first),
            const SizedBox(width: GameTokens.spaceSm),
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
    this.numericDetail = false,
    this.semanticLabel,
  });

  final BoardPalette palette;
  final SemanticAsset art;
  final String title;
  final String? detail;
  final String action;
  final VoidCallback onTap;
  final bool numericDetail;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => GameCard(
    onTap: onTap,
    semanticLabel:
        semanticLabel ??
        (detail == null ? '$title. $action' : '$title. $detail. $action'),
    padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
    child: _ModeCardBody(
      palette: palette,
      art: art,
      title: title,
      detail: detail,
      action: action,
      numericDetail: numericDetail,
    ),
  );
}

class _ModeCardBody extends StatelessWidget {
  const _ModeCardBody({
    required this.palette,
    required this.art,
    required this.title,
    required this.detail,
    required this.action,
    this.numericDetail = false,
  });

  final BoardPalette palette;
  final SemanticAsset art;
  final String title;
  final String? detail;
  final String action;
  final bool numericDetail;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SemanticAssetImage(art, size: 60),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GameText.heading(palette).copyWith(fontSize: 17),
          ),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: numericDetail
                  ? GameText.numeric(GameText.caption(palette))
                  : GameText.caption(palette),
            ),
          ],
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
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
      ),
    ],
  );
}

class _DailyChallengeCard extends StatefulWidget {
  const _DailyChallengeCard({
    required this.palette,
    required this.recoveryDay,
    required this.streakCount,
    required this.completed,
    required this.inProgress,
    required this.onOpen,
    super.key,
  });

  final BoardPalette palette;
  final String? recoveryDay;
  final int streakCount;
  final bool completed;
  final bool inProgress;
  final VoidCallback onOpen;

  bool get available => recoveryDay == null && !completed;

  @override
  State<_DailyChallengeCard> createState() => _DailyChallengeCardState();
}

class _DailyChallengeCardState extends State<_DailyChallengeCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Timer? _timer;
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _sheenInitialized = false;
  late String _lastDayKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastDayKey = context.read<AppModel>().todayKey;
    _syncTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_sheenInitialized) {
      _sheenInitialized = true;
      if (widget.available) {
        _triggerEntranceSheen();
      } else {
        _sheen.value = 1;
      }
    } else if (_reducedMotion && _sheen.isAnimating) {
      _sheen.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant _DailyChallengeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _lastDayKey = context.read<AppModel>().todayKey;
    if (widget.available && !oldWidget.available) {
      _triggerEntranceSheen();
    } else if (!widget.available) {
      _sheen.stop();
    }
    _syncTimer();
  }

  bool get _reducedMotion =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.highContrastOf(context);

  void _triggerEntranceSheen() {
    if (_reducedMotion) {
      _sheen.value = 1;
    } else {
      _sheen.forward(from: 0);
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    if (!widget.completed) return;
    final model = context.read<AppModel>();
    final delay = delayUntilNextDailyCountdownTick(model.utcNow);
    _timer = Timer(delay, _onCountdownTick);
  }

  void _onCountdownTick() {
    if (!mounted) return;
    final model = context.read<AppModel>();
    if (model.todayKey != _lastDayKey) {
      _lastDayKey = model.todayKey;
      model.refreshDate();
      return;
    }
    setState(() {});
    _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final model = context.read<AppModel>();
    if (model.todayKey != _lastDayKey) {
      _lastDayKey = model.todayKey;
      model.refreshDate();
    } else {
      setState(() {});
    }
    _syncTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sheen.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    if (widget.recoveryDay != null) {
      return _ModeCard(
        palette: p,
        art: SemanticAsset.streakRekindling,
        title: 'Restore your ${widget.streakCount}-day streak',
        detail: 'Missed challenge',
        action: widget.inProgress ? 'Resume' : 'Play daily',
        onTap: widget.onOpen,
      );
    }
    if (widget.completed) {
      final countdown = formatDailyCountdown(
        durationUntilNextUtcMidnight(context.read<AppModel>().utcNow),
      );
      return _ModeCard(
        palette: p,
        art: SemanticAsset.dailyChallenge,
        title: 'Daily Challenge',
        detail: countdown,
        numericDetail: true,
        action: 'View result',
        semanticLabel:
            'Daily Challenge. Completed. Next challenge $countdown. View result',
        onTap: widget.onOpen,
      );
    }
    final action = widget.inProgress ? 'Resume' : 'Play daily';
    final semanticLabel = widget.inProgress
        ? 'Daily Challenge. In progress. Resume'
        : 'Daily Challenge. Available today. Play daily';
    final highContrast =
        MediaQuery.highContrastOf(context) ||
        p == BoardPalette.palettes[PathwiseTheme.signal];
    final edgeColor = highContrast
        ? p.accent
        : Color.lerp(p.accent, p.route, p.dark ? 0.12 : 0.18)!;
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: _ModeCardBody(
        palette: p,
        art: SemanticAsset.dailyChallenge,
        title: 'Daily Challenge',
        detail: null,
        action: action,
      ),
    );
    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GameTokens.cardRadius),
        boxShadow: highContrast
            ? null
            : [
                BoxShadow(
                  color: p.accent.withValues(alpha: p.dark ? 0.24 : 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Material(
        elevation: highContrast ? 0 : 2,
        shadowColor: p.ink.withValues(alpha: p.dark ? .12 : .22),
        surfaceTintColor: Colors.transparent,
        color: p.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GameTokens.cardRadius),
          side: BorderSide(color: edgeColor, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: highContrast ? p.card : null,
            gradient: highContrast
                ? null
                : RadialGradient(
                    center: const Alignment(0, -0.45),
                    radius: 1.05,
                    colors: [
                      Color.lerp(p.cardTop, p.accent, p.dark ? 0.20 : 0.26)!,
                      Color.lerp(p.card, p.accent, p.dark ? 0.06 : 0.08)!,
                      p.cardBottom,
                    ],
                    stops: const [0.0, 0.58, 1.0],
                  ),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              if (!highContrast)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _sheen,
                      builder: (context, _) => CustomPaint(
                        painter: _DailyRadiancePainter(
                          palette: p,
                          progress: _sheen.value,
                        ),
                      ),
                    ),
                  ),
                ),
              InkWell(onTap: widget.onOpen, child: content),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      child: ExcludeSemantics(child: card),
    );
  }
}

class _DailyRadiancePainter extends CustomPainter {
  const _DailyRadiancePainter({required this.palette, required this.progress});

  final BoardPalette palette;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = progress.clamp(0.0, 1.0);
    if (fade <= 0) return;

    const centerY = 46.0;
    final center = Offset(size.width / 2, centerY);
    const radius = 66.0;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    final rayPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.accent.withValues(alpha: (palette.dark ? 0.18 : 0.24) * fade),
          palette.accent.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));
    const rayCount = 14;
    final beam = Path()
      ..lineTo(-5.5, -radius)
      ..lineTo(5.5, -radius)
      ..close();
    const step = (2 * math.pi) / rayCount;
    for (var i = 0; i < rayCount; i++) {
      canvas.drawPath(beam, rayPaint);
      canvas.rotate(step);
    }
    canvas.restore();

    final sparkleColor =
        (palette.dark
                ? Color.lerp(palette.accent, Colors.white, 0.35)!
                : Color.lerp(palette.accent, palette.route, 0.22)!)
            .withValues(alpha: 0.78 * fade);
    final sparklePaint = Paint()..color = sparkleColor;
    for (final (x, y, r) in const [
      (-.30, 34.0, 4.5),
      (.29, 52.0, 4.0),
      (.23, 22.0, 2.8),
      (-.24, 64.0, 2.8),
    ]) {
      canvas.save();
      canvas.translate(size.width * (0.5 + x), y);
      final spark = Path()
        ..moveTo(0, -r * 1.4)
        ..quadraticBezierTo(0, 0, r, 0)
        ..quadraticBezierTo(0, 0, 0, r * 1.4)
        ..quadraticBezierTo(0, 0, -r, 0)
        ..quadraticBezierTo(0, 0, 0, -r * 1.4);
      canvas.drawPath(spark, sparklePaint);
      canvas.restore();
    }

    if (progress > 0 && progress < 1) {
      final envelope = math.sin(progress * math.pi);
      final sweepX = size.width * (-0.4 + 1.8 * progress);
      final bandRect = Offset.zero & size;
      final sweepPaint = Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.transparent,
                palette.accent.withValues(alpha: 0.14 * envelope),
                Colors.transparent,
              ],
              stops: const [0.35, 0.5, 0.65],
            ).createShader(
              Rect.fromCenter(
                center: Offset(sweepX, size.height / 2),
                width: size.width * 1.2,
                height: size.height * 1.2,
              ),
            );
      canvas.drawRect(bandRect, sweepPaint);
    }
  }

  @override
  bool shouldRepaint(_DailyRadiancePainter oldDelegate) =>
      oldDelegate.palette != palette || oldDelegate.progress != progress;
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
