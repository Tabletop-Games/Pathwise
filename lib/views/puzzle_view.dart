import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../catalogue/sync.dart';
import '../logic/ad_service.dart';
import '../logic/haptic_service.dart';
import '../logic/social_sharing.dart';
import '../logic/sound_service.dart';
import '../logic/star_rating.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/game_state.dart';
import '../model/journey.dart';
import '../model/play_streak.dart';
import '../model/user_preferences.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import '../viewmodels/streak_viewmodel.dart';
import '../viewmodels/time_attack_viewmodel.dart';
import 'components/ad_banner.dart';
import 'components/economy_navigation.dart';
import 'components/puzzle_board.dart';
import 'falling_crate.dart';
import 'game_navigation.dart';
import 'journey_rewards.dart';
import 'mechanic_tutorial_view.dart';
import 'play_games_view.dart';

String formatTime(Duration value) {
  final minutes = value.inMinutes;
  final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// Shown when the level being opened is in a pack that is not on the device.
/// It says so plainly and offers the download; the rest of the game, and every
/// level already installed, keeps working.
class _LevelsUnavailable extends StatelessWidget {
  const _LevelsUnavailable({required this.message, required this.model});

  final String message;
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final status = model.catalogueStatus;
    final busy =
        status != null &&
        (status.phase == SyncPhase.checking ||
            status.phase == SyncPhase.downloading);
    final fraction = status?.fraction;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PathIcon(
                busy ? PathGlyph.download : PathGlyph.cloudOff,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                'More levels',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              if (busy) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: fraction),
              ],
              if (status?.phase == SyncPhase.failed) ...[
                const SizedBox(height: 8),
                Text(
                  'The download did not finish. You can try again.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : model.retryUnavailable,
                child: Text(busy ? 'Downloading…' : 'Download levels'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PuzzleView extends StatelessWidget {
  const PuzzleView({this.onReturnToLevels, super.key});

  final VoidCallback? onReturnToLevels;

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final id = model.activeId;
    if (id == null) return const SizedBox.shrink();
    final palette = BoardPalette.palettes[model.theme]!;
    final puzzle = model.puzzle;
    if (model.pendingMechanicTutorials.isNotEmpty) {
      return MechanicTutorialView(
        key: ValueKey(model.pendingMechanicTutorials.first.id),
        mechanic: model.pendingMechanicTutorials.first,
        onAcknowledge: (skipped) => model.acknowledgeMechanic(
          model.pendingMechanicTutorials.first,
          skipped: skipped,
        ),
      );
    }
    final timed = id.mode == PlayMode.attack;
    final attackFinished = timed && model.attack?.finished == true;
    if (attackFinished && puzzle == null) {
      return Scaffold(
        bottomNavigationBar: const GameNavigation(),
        appBar: AppBar(
          leading: pageBackButton(context),
          title: const Text('Time Attack'),
        ),
        body: _AttackResults(model: model),
      );
    }
    final results = !timed && model.complete && model.fallingCrate == null;
    final levelResults = results && id.mode == PlayMode.levels;
    final showNavigation = attackFinished || (results && !levelResults);
    return Scaffold(
      // Let the landscape continue under a loading or empty banner.
      extendBody: !showNavigation,
      bottomNavigationBar: showNavigation
          ? const GameNavigation()
          : timed || levelResults
          ? null
          : const AdBanner(),
      appBar: levelResults
          ? AppBar(
              automaticallyImplyLeading: false,
              leading: model.completionSaved
                  ? pageBackButton(context, onPressed: onReturnToLevels)
                  : null,
            )
          : results
          ? null
          : AppBar(
              leading: pageBackButton(context),
              title: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  id.title,
                  maxLines: 1,
                  style: GameText.title(palette),
                ),
              ),
              actions: [
                if (model.developerMode && !timed && model.puzzle != null)
                  IconButton(
                    tooltip: 'Debug: drop crate',
                    onPressed: model.forceCrateForDebug,
                    icon: const PathIcon(PathGlyph.bug),
                  ),
                if (timed && !attackFinished)
                  IconButton(
                    tooltip: 'Stop Time Attack',
                    onPressed: () => _confirmStopAttack(context, model),
                    icon: const PathIcon(PathGlyph.stop),
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: ValueListenableBuilder<Duration>(
                    valueListenable: timed
                        ? model.attackRemaining
                        : model.elapsed,
                    builder: (context, value, child) => Semantics(
                      label: timed ? 'Time remaining' : 'Elapsed time',
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PathIcon(
                              PathGlyph.clock,
                              size: 16,
                              color: timed && value.inSeconds < 10
                                  ? palette.route
                                  : palette.muted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              formatTime(
                                timed
                                    ? value + const Duration(milliseconds: 999)
                                    : model.displayElapsed(value),
                              ),
                              style: GameText.numeric(
                                GameText.heading(palette).copyWith(
                                  // Low time darkens to the route colour and
                                  // heavier weight; nothing flashes or moves.
                                  color: timed && value.inSeconds < 10
                                      ? palette.route
                                      : null,
                                  fontWeight: timed && value.inSeconds < 10
                                      ? FontWeight.w900
                                      : FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
      body: AtmosphericBackdrop(
        scenic: true,
        child: SafeArea(
          top: false,
          child: switch ((model.loading, model.loadError, puzzle)) {
            (true, _, _) => const GameStatePanel.loading(
              title: 'Preparing puzzle',
            ),
            (_, final String message, _) when model.levelUnavailable != null =>
              _LevelsUnavailable(message: message, model: model),
            (_, final String message, _) => GameStatePanel.error(
              title: 'Couldn’t open this puzzle',
              message: message,
              onAction: () => model.open(id),
            ),
            (_, _, null) => const SizedBox.shrink(),
            (_, _, final board?) => Stack(
              fit: StackFit.expand,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final extraHeader =
                        (timed ? 28.0 : 0.0) +
                        (id.mode == PlayMode.daily ? 26.0 : 0.0);
                    final reservedVertical = 176.0 + extraHeader;
                    final width = constraints.maxWidth;
                    final height = constraints.maxHeight;
                    // In a short or wide window, keep the complete hit surface
                    // stationary and scroll only the controls if needed.
                    final split = width >= 560 && width > height;
                    final controlsWidth = (width * .32).clamp(200.0, 360.0);
                    final boardLimit = width >= 600
                        ? math.min(680.0, width * .84)
                        : 490.0;
                    final side = split
                        ? math.min(
                            boardLimit,
                            math.min(
                              width - controlsWidth - 48,
                              math.max(0.0, height - 24),
                            ),
                          )
                        : math.max(
                            0.0,
                            math.min(
                              math.min(width - 32, boardLimit),
                              math.max(200.0, height - reservedVertical),
                            ),
                          );
                    const frameInset = 6.0;
                    final boardSide = math.max(0.0, side - 2 * frameInset);
                    final controls = <Widget>[
                      if (timed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: _AttackHud(
                            score: model.attack!.score,
                            solved: model.attack!.clears.length,
                            palette: palette,
                          ),
                        ),
                      if (id.mode == PlayMode.daily)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            _dailyStatusLine(context, id),
                            textAlign: TextAlign.center,
                            style: GameText.caption(palette),
                          ),
                        ),
                      if (model.activeStarThresholds
                          case final thresholds?) ...[
                        _StarDepletionBar(
                          model: model,
                          thresholds: thresholds,
                          palette: palette,
                        ),
                        const SizedBox(height: 14),
                      ],
                      _BoardControls(
                        undo: _ControlButton(
                          icon: PathGlyph.undo,
                          label: 'Undo',
                          onPressed: model.canUndo ? model.undo : null,
                        ),
                        hint: _HintAction(model: model),
                        end: timed || id.mode == PlayMode.daily
                            ? _ControlButton(
                                icon: PathGlyph.clear,
                                label: 'Clear',
                                onPressed: model.canClear ? model.clear : null,
                              )
                            : _ControlButton(
                                icon: PathGlyph.replay,
                                label: 'Restart',
                                onPressed: () =>
                                    _confirmPuzzleRestart(context, model),
                              ),
                      ),
                      const SizedBox(height: 12),
                    ];
                    final grid = DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [palette.surface, palette.quiet],
                        ),
                        borderRadius: BorderRadius.circular(
                          boardFrameRadius(boardSide / board.size, frameInset),
                        ),
                        border: Border.all(color: palette.cardEdge),
                        boxShadow: [
                          BoxShadow(
                            color: Color.lerp(palette.tile, palette.ink, .24)!,
                            offset: const Offset(0, 4),
                          ),
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: palette.dark ? .30 : .10,
                            ),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(frameInset),
                        child: SizedBox(
                          width: boardSide,
                          height: boardSide,
                          child: PuzzleBoard(
                            key: ObjectKey(board),
                            model: model,
                            puzzle: board,
                            palette: palette,
                            tipStyle: model.equippedTip,
                          ),
                        ),
                      ),
                    );
                    final feedback = <Widget>[
                      if (model.endedEarly)
                        _EarlyFinishCard(
                          remaining: board.area - model.path.length,
                          finish: board.checkpoints.length,
                          undo: model.canUndo ? model.undo : null,
                        )
                      else
                        // Fixed-height status line: the hint message never
                        // moves the board or the rules button.
                        SizedBox(
                          height: 36,
                          child: Center(
                            child: model.hintCell != null
                                ? Material(
                                    color: palette.surface,
                                    borderRadius: BorderRadius.circular(18),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 3,
                                      ),
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          model.correctedByHint
                                              ? 'Route corrected'
                                              : _hintDirection(model),
                                          style: GameText.label(palette)
                                              .copyWith(
                                                color: palette.mutedInk,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      BoardRulesButton(puzzle: board, palette: palette),
                      if (model.storageError)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text('Progress couldn’t be saved.'),
                        ),
                    ];
                    if (split) {
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          grid,
                          const SizedBox(width: 16),
                          SizedBox(
                            width: controlsWidth,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [...controls, ...feedback],
                              ),
                            ),
                          ),
                        ],
                      );
                    }
                    final extra = height - side - reservedVertical;
                    return Align(
                      alignment: Alignment.topCenter,
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          (extra * .22).clamp(8.0, 36.0),
                          16,
                          18,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: boardLimit),
                          child: Column(
                            children: [...controls, grid, ...feedback],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (attackFinished) ...[
                  Positioned.fill(
                    child: BlockSemantics(child: _AttackResults(model: model)),
                  ),
                ],
                if (model.complete && !timed) ...[
                  Positioned.fill(
                    child: AtmosphericBackdrop(
                      scenic: true,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  BlockSemantics(
                    child: SafeArea(
                      bottom: false,
                      child: !model.completionSaved
                          ? model.completionSaving
                                ? const GameStatePanel.loading(
                                    title: 'Saving your progress…',
                                  )
                                : GameStatePanel.error(
                                    title: 'Progress couldn’t be saved',
                                    message: 'Retry to save this solve and its rewards.',
                                    onAction: model.retryCompletionSave,
                                  )
                          : _Completion(
                              key: ValueKey(id),
                              onReturnToLevels: onReturnToLevels,
                              model: model,
                              id: id,
                              palette: palette,
                            ),
                    ),
                  ),
                ],
                if (!timed)
                  if (model.fallingCrate case final crate?)
                    Positioned.fill(
                      key: ValueKey(crate.id),
                      child: FallingCrate(crate: crate),
                    ),
              ],
            ),
          },
        ),
      ),
    );
  }
}

/// "Checkpoint 2 of 3 · Mon, Mar 9" for a Daily puzzle. The final puzzle is the
/// last checkpoint.
String _dailyStatusLine(BuildContext context, PuzzleId id) {
  final date = PlayStreak.calendarDate(id.value as String);
  final readable = MaterialLocalizations.of(context).formatMediumDate(date);
  return 'Checkpoint ${id.checkpoint ?? dailyCheckpointCount} of '
      '$dailyCheckpointCount · $readable';
}

/// Score and solved count above the board during Time Attack.
class _AttackHud extends StatelessWidget {
  const _AttackHud({
    required this.score,
    required this.solved,
    required this.palette,
  });

  final int score;
  final int solved;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    Widget item(String label, int value) => Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label ', style: GameText.caption(palette)),
          Text('$value', style: GameText.numeric(GameText.heading(palette))),
        ],
      ),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: GameTokens.spaceMd,
      children: [item('Score', score), item('Solved', solved)],
    );
  }
}

Future<void> _confirmPuzzleRestart(BuildContext context, AppModel model) async {
  final id = model.activeId;
  if (id == null) return;
  final accepted = await showGameDialog<bool>(
    context,
    animationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 240),
      reverseDuration: Duration(milliseconds: 170),
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    ),
    builder: (dialog) => GameDialog(
      art: PathIcon(PathGlyph.replay, size: 40, color: context.palette.route),
      title: 'Restart puzzle?',
      body: 'Your route and timer will reset. Spent hints won’t be refunded.',
      actions: [
        ActionPill(
          label: 'Keep playing',
          onTap: () => Navigator.pop(dialog, false),
        ),
        ActionPill(
          label: 'Restart',
          tone: ActionTone.primary,
          onTap: () => Navigator.pop(dialog, true),
        ),
      ],
    ),
  );
  if (accepted == true && context.mounted && model.activeId == id) {
    await model.open(id, replay: true);
  }
}

Future<void> _confirmStopAttack(BuildContext context, AppModel model) async {
  final accepted = await showGameDialog<bool>(
    context,
    builder: (dialog) => GameDialog(
      art: SemanticAssetImage(SemanticAsset.timeAttack, size: 56),
      title: 'Stop Time Attack?',
      body: 'This run’s score and rewards will be discarded.',
      actions: [
        ActionPill(
          label: 'Keep playing',
          onTap: () => Navigator.pop(dialog, false),
        ),
        ActionPill(
          label: 'Stop',
          tone: ActionTone.primary,
          onTap: () => Navigator.pop(dialog, true),
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted || model.attack?.finished != false) {
    return;
  }
  model.stopAttack();
  Navigator.pop(context);
}

class _AttemptStarsRow extends StatelessWidget {
  const _AttemptStarsRow({
    required this.stars,
    required this.previousBest,
    required this.isFirstClear,
    required this.palette,
  });

  final int stars;
  final int previousBest;
  final bool isFirstClear;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final improved = !isFirstClear && stars > previousBest;
    final highContrast =
        palette == BoardPalette.palettes[PathwiseTheme.signal] ||
        MediaQuery.highContrastOf(context);
    return Semantics(
      label: '$stars of 3 stars',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                TweenAnimationBuilder<double>(
                  key: ValueKey('completion-star-$i-$stars'),
                  tween: Tween(begin: reduced ? 1.0 : 0.4, end: 1.0),
                  duration: reduced
                      ? Duration.zero
                      : Duration(milliseconds: 220 + i * 70),
                  curve: Curves.easeOutBack,
                  onEnd: i < stars
                      ? () {
                          try {
                            final model = context.read<AppModel?>();
                            model?.haptic.trigger(HapticEvent.starReveal);
                            model?.sound.play(
                              SoundEvent.starReveal,
                              starIndex: i + 1,
                            );
                          } on ProviderNotFoundException {
                            // Isolated widget tests may omit AppModel.
                          }
                        }
                      : null,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: RatingStar(
                      earned: i < stars,
                      size: 48,
                      highContrast: highContrast,
                      palette: palette,
                    ),
                  ),
                ),
            ],
          ),
          if (!isFirstClear) ...[
            const SizedBox(height: 4),
            Text(
              improved
                  ? 'Improved! Best: $stars/3 ★'
                  : 'Best: $previousBest/3 ★',
              style: TextStyle(
                color: improved ? palette.route : palette.mutedInk,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Completion extends StatefulWidget {
  const _Completion({
    super.key,
    required this.model,
    required this.id,
    required this.palette,
    this.onReturnToLevels,
  });

  final AppModel model;
  final PuzzleId id;
  final BoardPalette palette;
  final VoidCallback? onReturnToLevels;

  @override
  State<_Completion> createState() => _CompletionState();
}

class _CompletionState extends State<_Completion> {
  bool _detailsOpen = false;
  late int _visibleCompletionBonusCoins = widget.model.completionBonusCoins;

  AppModel get model => widget.model;
  PuzzleId get id => widget.id;
  BoardPalette get palette => widget.palette;
  VoidCallback? get onReturnToLevels => widget.onReturnToLevels;

  void _revealCompletionBonus() {
    final latest = model.completionBonusCoins;
    if (!mounted || latest == _visibleCompletionBonusCoins) return;
    setState(() => _visibleCompletionBonusCoins = latest);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || id.mode != PlayMode.levels) return;
      final chapter = chapterFor(id.level);
      if (model.chapterCompletedThisVisit &&
          model.chapterReady(chapter) &&
          !model.storageError &&
          ModalRoute.isCurrentOf(context) == true) {
        onReturnToLevels?.call();
      }
    });
  }

  bool _advancing = false;

  Future<void> _openNextLevel(
    BuildContext context,
    AppModel model,
    PuzzleId next,
  ) async {
    if (_advancing || !model.complete || model.activeId != id) return;
    _advancing = true;
    final completed = id;
    bool onResults() =>
        context.mounted &&
        model.activeId == completed &&
        model.complete &&
        ModalRoute.isCurrentOf(context) == true;
    bool canPresent() =>
        onResults() &&
        !model.adFree &&
        model.onlineReady &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    try {
      // Leave the results mounted until an eligible ad closes. No ad
      // request or consent form is awaited on the way into a puzzle.
      if (completed.mode == PlayMode.levels &&
          model.completedThisVisit &&
          !model.adFree) {
        await context.read<AdService>().afterCompletedExit(
          canPresent: canPresent(),
          stillPresent: canPresent,
        );
      }
      if (!onResults()) return;
      await model.open(
        next,
        replay:
            (next.mode == PlayMode.levels ||
                (next.mode == PlayMode.daily && next.checkpoint == null)) &&
            model.result(next) != null,
      );
    } finally {
      _advancing = false;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _results(context, box.maxHeight),
  );
  Widget _results(BuildContext context, double height) {
    final next = switch (id.mode) {
      PlayMode.levels
          when model.canPlayLevel(id.level + 1) &&
              (id.level % chapterSize != 0 ||
                  !model.chapterReady(chapterFor(id.level))) =>
        PuzzleId.level(id.level + 1),
      PlayMode.daily when id.checkpoint != null => model.dailyCurrent(
        id.value as String,
      ),
      PlayMode.daily
          when model.completedThisVisit && model.dailyRecoveryDate != null =>
        model.dailyCurrent(model.dailyRecoveryDate!),
      _ => null,
    };
    final result = model.result(id);
    final levelCoins = model.firstCampaignClear && id.mode == PlayMode.levels
        ? model.completionCoins
        : id.mode == PlayMode.daily
        ? (model.dailyRewardsSaved
              ? model.completionCoins + model.dailyStreakCoins
              : 0)
        : model.lastReward;
    final milestoneCoins = id.mode == PlayMode.levels
        ? model.lastReward - levelCoins
        : 0;
    final bonusCoins = id.mode == PlayMode.levels
        ? _visibleCompletionBonusCoins
        : model.completionBonusCoins;
    final hints = model.dailyRunHints ?? result?.hints ?? model.hintsUsed;
    final isLevel = id.mode == PlayMode.levels;
    final isFinalDaily = id.mode == PlayMode.daily && id.checkpoint == null;
    final isCampaignMilestone =
        isLevel && SharePromptPolicy.levelMilestone(id.level);
    final title = id.checkpoint != null
        ? 'Checkpoint complete'
        : isLevel
        ? 'Level complete!'
        : 'Daily Challenge complete!';
    final returnLabel = isLevel ? 'Return to Journey' : 'Back';
    final returnAction = isLevel && onReturnToLevels != null
        ? onReturnToLevels
        : () => Navigator.pop(context);
    final recent = model.recentAchievements;
    final dailyBest = result?.milliseconds;
    final dailyRun = model.dailyRunMilliseconds;
    final levelTotal = levelCoins + milestoneCoins + bonusCoins;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final summaryItems = <StatItem>[
      if (isLevel) ...[
        StatItem(value: '$levelTotal', label: 'Coins'),
        StatItem(
          value: model.displayElapsed(model.elapsed.value).inSeconds.toString(),
          label: 'Seconds',
        ),
        StatItem(value: '$hints', label: 'Hints'),
      ] else if (isFinalDaily) ...[
        if (dailyRun != null)
          StatItem(
            value: formatTime(Duration(milliseconds: dailyRun)),
            label: 'Completion time',
            icon: PathGlyph.clock,
          ),
        if (dailyBest != null)
          StatItem(
            value: formatTime(Duration(milliseconds: dailyBest)),
            label: 'Personal best',
            icon: PathGlyph.medal,
            highlight: model.dailyImprovedBest,
          ),
      ] else ...[
        StatItem(
          value: formatTime(model.displayElapsed(model.elapsed.value)),
          label: 'Time',
          icon: PathGlyph.clock,
        ),
      ],
      if (!isLevel && hints > 0)
        StatItem(
          value: '$hints',
          label: hints == 1 ? 'hint used' : 'hints used',
          icon: PathGlyph.hint,
        ),
    ];
    final dailyShare = isFinalDaily
        ? ShareResult.daily(
            id.value as String,
            time: Duration(
              milliseconds:
                  dailyRun ?? dailyBest ?? model.elapsed.value.inMilliseconds,
            ),
            hints: hints,
            newBest: model.dailyImprovedBest,
          )
        : null;

    Widget? hero;
    if (id.checkpoint case final checkpoint?) {
      hero = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SemanticAssetImage(SemanticAsset.dailyChallenge, size: 74),
          const SizedBox(height: 12),
          Semantics(
            label: 'Checkpoint $checkpoint of $dailyCheckpointCount complete',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var step = 1; step <= dailyCheckpointCount; step++) ...[
                  if (step > 1) const SizedBox(width: 10),
                  CheckpointIndicator(
                    number: step,
                    size: 34,
                    state: step <= checkpoint
                        ? CheckpointState.reached
                        : step == checkpoint + 1
                        ? CheckpointState.current
                        : CheckpointState.upcoming,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$checkpoint of $dailyCheckpointCount complete',
            style: GameText.numeric(GameText.label(palette)),
          ),
        ],
      );
    } else if (isLevel) {
      hero = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!largeText && model.latestDiscovery == null && height >= 580)
            SemanticAssetImage.path(
              journeyLandmarkPath(id.level),
              size: height < 660 ? 60 : 80,
            ),
          _AttemptStarsRow(
            stars: model.attemptStars,
            previousBest: model.previousAttemptBestStars,
            isFirstClear: model.firstCampaignClear,
            palette: palette,
          ),
        ],
      );
    }

    final earnedBreakdown = [
      if (milestoneCoins > 0) 'Includes $milestoneCoins milestone coins',
      if (bonusCoins > 0) 'Includes $bonusCoins wheel bonus coins',
    ];
    final showMystery =
        model.firstCampaignClear && isLevel && model.latestDiscovery != null;
    final showProgress =
        model.firstCampaignClear && isLevel && model.latestDiscovery == null;
    final hasDetails =
        isLevel &&
        (showProgress || earnedBreakdown.isNotEmpty || recent.isNotEmpty);
    final rewards = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showProgress)
          CompletionBonus(
            model,
            onRewardFlowFinished: _revealCompletionBonus,
            key: ValueKey(id.level),
          ),
        if (showMystery)
          DiscoveryRow(
            model.latestDiscovery!,
            reveal: true,
            onSkip: () {
              model.skipLatestDiscovery();
              if (next == null) {
                Navigator.pop(context);
              } else {
                _openNextLevel(context, model, next);
              }
            },
            key: ValueKey(model.latestDiscovery!.number),
          ),
        if (hasDetails)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: GameTokens.spaceXs),
            child: Center(
              child: Semantics(
                expanded: _detailsOpen,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: palette.surface,
                    foregroundColor: palette.ink,
                    minimumSize: const Size(48, 48),
                  ),
                  label: Text(
                    _detailsOpen ? 'Hide details' : 'Reward details',
                    style: GameText.label(palette),
                  ),
                  icon: PathIcon(
                    _detailsOpen ? PathGlyph.upChevron : PathGlyph.downChevron,
                  ),
                  onPressed: () => setState(() => _detailsOpen = !_detailsOpen),
                ),
              ),
            ),
          ),
        if (_detailsOpen && earnedBreakdown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: GameTokens.spaceXs),
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Text(
                    earnedBreakdown.join(' · '),
                    textAlign: TextAlign.center,
                    style: GameText.numeric(
                      GameText.caption(palette).copyWith(color: palette.ink),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (isFinalDaily)
          _DailyCelebration(model: model, id: id, palette: palette),
        if (showProgress && _detailsOpen)
          MysteryDiscoveryCard(model: model, palette: palette),
        if (recent.isNotEmpty && (!isLevel || _detailsOpen)) ...[
          const SizedBox(height: GameTokens.spaceXs),
          _NewAchievements(model: model),
        ],
      ],
    );

    final replayAction = GameButton(
      label: 'Replay',
      icon: PathGlyph.replay,
      compact: true,
      variant: isLevel
          ? GameButtonVariant.tertiary
          : GameButtonVariant.secondary,
      onPressed: () => id.mode == PlayMode.daily
          ? model.replayDaily(id.value as String)
          : model.open(id, replay: true),
    );
    final leaveLabel = isFinalDaily
        ? 'Done'
        : isLevel
        ? 'Journey'
        : 'Back';
    final leaveAction = GameButton(
      label: leaveLabel,
      icon: isLevel ? PathGlyph.map : null,
      compact: true,
      variant: isLevel
          ? GameButtonVariant.tertiary
          : GameButtonVariant.secondary,
      semanticLabel: isLevel ? 'Return to Journey' : null,
      onPressed: returnAction,
    );
    final primary = next != null
        ? GameButton(
            label: isLevel
                ? 'Next level'
                : id.checkpoint == null
                ? 'Next Daily Challenge'
                : 'Next checkpoint',
            icon: PathGlyph.next,
            onPressed: () => _openNextLevel(context, model, next),
          )
        : GameButton(
            label: isFinalDaily ? 'Done' : returnLabel,
            icon: isLevel ? PathGlyph.map : null,
            onPressed: returnAction,
          );

    return ResultsScaffold(
      title: title,
      subtitle: isLevel
          ? '${chapterName(chapterFor(id.level))} · Level ${id.level}${isCampaignMilestone ? ' · Campaign milestone' : ''}'
          : null,
      hero: hero,
      summary: isLevel
          ? _AnimatedStatCard(
              items: summaryItems,
              coinTotal: levelTotal,
              animate: !MediaQuery.disableAnimationsOf(context),
            )
          : StatGroupCard(items: summaryItems),
      rewards: rewards,
      compactResults: isLevel,
      navigation: ResultNavigation(
        primary: primary,
        secondary: [
          if (dailyShare != null)
            GameButton(
              label: 'Share result',
              icon: PathGlyph.share,
              compact: true,
              variant: GameButtonVariant.secondary,
              onPressed: () => const ShareDestinationService().open(
                dailyShare,
                ShareDestination.android,
              ),
            ),
          replayAction,
          if (next != null && !isLevel) leaveAction,
          if (isCampaignMilestone)
            Tooltip(
              message: 'Share milestone',
              child: GameButton(
                label: 'Share',
                semanticLabel: 'Share milestone',
                icon: PathGlyph.share,
                compact: true,
                variant: GameButtonVariant.tertiary,
                onPressed: () => const ShareDestinationService().open(
                  ShareResult.level(level: id.level, total: model.levelsSolved),
                  ShareDestination.android,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The campaign stat card whose first value counts up when a credited ad
/// bonus raises the earned total. It never animates ahead of the credit.
class _AnimatedStatCard extends StatefulWidget {
  const _AnimatedStatCard({
    required this.items,
    required this.coinTotal,
    required this.animate,
  });

  final List<StatItem> items;
  final int coinTotal;
  final bool animate;

  @override
  State<_AnimatedStatCard> createState() => _AnimatedStatCardState();
}

class _AnimatedStatCardState extends State<_AnimatedStatCard> {
  late int _fromCoinTotal = widget.coinTotal;
  var _rewardDelta = 0;
  var _rewardAnimationId = 0;

  @override
  void didUpdateWidget(covariant _AnimatedStatCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.coinTotal == oldWidget.coinTotal) return;
    _fromCoinTotal = oldWidget.coinTotal;
    _rewardDelta = widget.coinTotal - oldWidget.coinTotal;
    if (_rewardDelta > 0) {
      _rewardAnimationId++;
    } else {
      _rewardDelta = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<int>(
      key: ValueKey('completion-coins-$_rewardAnimationId'),
      tween: IntTween(begin: _fromCoinTotal, end: widget.coinTotal),
      duration: widget.animate
          ? const Duration(milliseconds: 1600)
          : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, shown, _) => StatGroupCard(
        items: [
          for (final (index, item) in widget.items.indexed)
            index == 0
                ? StatItem(
                    value: '$shown',
                    label: item.label,

                    highlight: _rewardDelta > 0,
                    rewardDelta: _rewardDelta,
                    rewardAnimationId: _rewardAnimationId,
                  )
                : item,
        ],
      ),
    );
  }
}

class _DailyCelebration extends StatelessWidget {
  const _DailyCelebration({
    required this.model,
    required this.id,
    required this.palette,
  });

  final AppModel model;
  final PuzzleId id;
  final BoardPalette palette;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final date = PlayStreak.calendarDate(model.todayKey);
    final count = model.streak.count;
    // The streak animates only when this completion truly raised it.
    final advanced = model.recentStreakDay != null;
    final protectedYesterday =
        model.streak.days[dayKey(date.subtract(const Duration(days: 1)))] ==
        'protected';
    final saved = advanced && protectedYesterday && count > 1;
    final animate = advanced && !MediaQuery.disableAnimationsOf(context);
    final recoveryNext = model.dailyRecoveryDate;
    final headline = recoveryNext != null
        ? 'Continue through today to restore your streak'
        : saved
        ? 'A Streak Freeze kept your streak alive'
        : advanced && count == 1
        ? (model.streak.longest > 1 ? 'A fresh start!' : 'Streak started!')
        : advanced
        ? 'Streak extended'
        : model.streakQualifiedToday
        ? 'Today’s streak is secured'
        : 'Daily streak';
    final week = StreakViewModel(model).week;
    final coinsExtra =
        model.lastReward - model.completionCoins - model.dailyStreakCoins;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: GameTokens.spaceSm),
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: animate ? 0 : 1, end: 1),
            duration: animate
                ? const Duration(milliseconds: 620)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            builder: (context, progress, child) => Column(
              children: [
                Transform.scale(scale: .64 + progress * .36, child: child),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '${animate && progress < .5 ? count - 1 : count}-day streak${recoveryNext == null ? '' : ' on hold'}',
                    style: GameText.numeric(GameText.title(palette)),
                  ),
                ),
              ],
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    (saved ? palette.route : palette.accent).withValues(
                      alpha: .35,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SemanticAssetImage(
                  saved ? SemanticAsset.freeze : SemanticAsset.streakFlame,
                  size: 80,
                ),
              ),
            ),
          ),
          const SizedBox(height: GameTokens.space2xs),
          Text(
            headline,
            textAlign: TextAlign.center,
            style: GameText.body(palette),
          ),
          const SizedBox(height: GameTokens.spaceSm),
          GameCard(
            padding: const EdgeInsets.symmetric(
              horizontal: GameTokens.space2xs,
              vertical: GameTokens.spaceSm,
            ),
            child: Row(
              children: [
                for (final day in week)
                  Expanded(
                    child: WeeklyCalendarCell(
                      weekday: _weekdays[day.date.weekday - 1],
                      date: day.date,
                      isToday: day.date == week.last.date,
                      state: switch (day.kind) {
                        StreakDayKind.played => WeeklyCellState.done,
                        StreakDayKind.protected => WeeklyCellState.frozen,
                        StreakDayKind.recovered => WeeklyCellState.recovered,
                        StreakDayKind.today => WeeklyCellState.today,
                        StreakDayKind.missed => WeeklyCellState.missed,
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (model.dailyImprovedBest) ...[
            const SizedBox(height: GameTokens.spaceSm),
            Semantics(
              liveRegion: true,
              child: GameCard(
                selected: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: GameTokens.spaceMd,
                  vertical: GameTokens.spaceXs,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PathIcon(PathGlyph.medal, color: palette.route),
                    const SizedBox(width: GameTokens.spaceXs),
                    Flexible(
                      child: Text(
                        'New personal best!',
                        textAlign: TextAlign.center,
                        style: GameText.heading(palette)
                            .copyWith(color: palette.route),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (model.dailyRewardsSaved && model.lastReward > 0) ...[
            const SizedBox(height: GameTokens.spaceSm),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: GameTokens.spaceSm,
              runSpacing: GameTokens.space2xs,
              children: [
                if (model.completionCoins > 0)
                  _DailyRewardLabel(
                    label: 'Daily',
                    coins: model.completionCoins,
                    palette: palette,
                  ),
                if (model.dailyStreakCoins > 0)
                  _DailyRewardLabel(
                    label: 'Streak reward',
                    coins: model.dailyStreakCoins,
                    palette: palette,
                  ),
                if (model.dailyStreakHints > 0)
                  Text(
                    '+${model.dailyStreakHints} ${model.dailyStreakHints == 1 ? 'hint' : 'hints'}',
                    style: GameText.numeric(GameText.label(palette)),
                  ),
                if (coinsExtra > 0)
                  _DailyRewardLabel(
                    label: 'Achievements',
                    coins: coinsExtra,
                    palette: palette,
                  ),
              ],
            ),
          ] else if (!model.completedThisVisit &&
              id.value == model.todayKey) ...[
            const SizedBox(height: GameTokens.spaceSm),
            Text(
              'Today’s reward already collected',
              textAlign: TextAlign.center,
              style: GameText.caption(palette),
            ),
          ] else if (model.lastReward > 0 && model.storageError) ...[
            const SizedBox(height: GameTokens.spaceSm),
            Text(
              'Could not save your reward',
              textAlign: TextAlign.center,
              style: GameText.caption(palette),
            ),
          ],
        ],
      ),
    );
  }
}

class _DailyRewardLabel extends StatelessWidget {
  const _DailyRewardLabel({
    required this.label,
    required this.coins,
    required this.palette,
  });

  final String label;
  final int coins;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SemanticAssetImage(SemanticAsset.coin, size: 20),
      const SizedBox(width: GameTokens.space2xs),
      Flexible(
        child: Text(
          '$label · +$coins coins',
          style: GameText.numeric(GameText.label(palette)),
          textAlign: TextAlign.center,
        ),
      ),
    ],
  );
}

Future<void> showHintShop(BuildContext context, AppModel model) async {
  final ads = context.read<AdService>();
  final shortfall = economy.hintPrice - model.coinBalance;
  var busy = false;
  var unavailable = false;
  final action = await showGameDialog<String>(
    context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, refresh) {
        bool current() =>
            dialog.mounted && ModalRoute.isCurrentOf(dialog) == true;
        final canEarn = model.canEarnHintAd;
        final p = dialog.palette;
        final watchLabel = !ads.enabled
            ? 'Ad hint unavailable'
            : !model.onlineReady
            ? 'Connect to watch an ad'
            : !canEarn
            ? 'Ad hint unavailable'
            : busy
            ? 'Preparing video…'
            : unavailable
            ? 'Try video again'
            : 'Watch ad for 1 hint';
        final hintNote = unavailable
            ? ads.message ?? 'No hint was added. You can try again.'
            : null;
        return GameDialog(
          art: const SemanticAssetImage(SemanticAsset.hint, size: 64),
          title: 'Get a hint',
          body:
              'You have ${model.hintsRemaining} '
              '${model.hintsRemaining == 1 ? 'hint' : 'hints'}.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              GameButton(
                key: const ValueKey('hint-watch'),
                variant: GameButtonVariant.rewarded,
                label: watchLabel,
                loading: busy,
                onPressed:
                    !ads.enabled || !model.onlineReady || !canEarn || busy
                    ? null
                    : () async {
                        refresh(() {
                          busy = true;
                          unavailable = false;
                        });
                        if (!ads.readyFor(RewardPlacement.hint) &&
                            model.onlineReady &&
                            current()) {
                          await ads.prepareRewardVideo(
                            RewardPlacement.hint,
                            canPresent: current,
                          );
                        }
                        if (!current()) return;
                        final shown = await ads.watchVideo(
                          model.grantHintAd,
                          placement: RewardPlacement.hint,
                          canPresent: () => current() && model.canEarnHintAd,
                          waitForReward: true,
                        );
                        if (!current()) return;
                        if (shown) {
                          Navigator.pop(dialog, 'video');
                        } else {
                          refresh(() {
                            busy = false;
                            unavailable = true;
                          });
                        }
                      },
              ),
              if (hintNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      hintNote,
                      textAlign: TextAlign.center,
                      style: GameText.caption(p),
                    ),
                  ),
                ),
              const SizedBox(height: GameTokens.spaceSm),
              GameButton(
                key: const ValueKey('hint-buy'),
                variant: GameButtonVariant.purchase,
                label: 'Buy 1 hint',
                price: economy.hintPrice,
                affordable: shortfall <= 0,
                semanticLabel: shortfall > 0
                    ? 'Buy a hint for ${economy.hintPrice} coins. $shortfall more ${shortfall == 1 ? 'coin' : 'coins'} needed'
                    : 'Buy a hint for ${economy.hintPrice} coins',
                onPressed: busy
                    ? null
                    : () => Navigator.pop(
                        dialog,
                        shortfall > 0 ? 'insufficient' : 'coins',
                      ),
              ),
              if (shortfall > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'You need $shortfall more ${shortfall == 1 ? 'coin' : 'coins'}.',
                    textAlign: TextAlign.center,
                    style: GameText.caption(p),
                  ),
                ),
            ],
          ),
          actions: [
            ActionPill(label: 'Close', onTap: () => Navigator.pop(dialog)),
          ],
        );
      },
    ),
  );
  if (!context.mounted) return;
  if (action == 'coins' || action == 'video') {
    final saved = action == 'video' || await model.buyHint();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 2,
        backgroundColor: context.palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: context.palette.cardEdge),
        ),
        duration: Duration(milliseconds: saved ? 1800 : 3500),
        content: Row(
          children: [
            const SemanticAssetImage(SemanticAsset.hint, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                saved ? '1 hint added' : 'Could not buy a hint',
                style: GameText.label(context.palette),
              ),
            ),
            if (saved) PathIcon(PathGlyph.solved, color: context.palette.route),
          ],
        ),
      ),
    );
  }
  if (action == 'insufficient') {
    await showInsufficientCoins(
      context,
      itemName: 'A hint',
      requiredCoins: economy.hintPrice,
      currentBalance: model.coinBalance,
    );
  }
}

String _hintDirection(AppModel model) {
  final target = model.hintCell!;
  final width = model.puzzle!.size;
  final start = model.path.last;
  if (target == start - width) return 'Move up';
  if (target == start + width) return 'Move down';
  if (target ~/ width == start ~/ width) {
    if (target == start - 1) return 'Move left';
    if (target == start + 1) return 'Move right';
  }
  return 'Follow the highlight';
}

class _HintAction extends StatelessWidget {
  const _HintAction({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final enabled = !model.complete && !model.storageError;
    return _ControlButton(
      icon: PathGlyph.hint,
      label: 'Hint · ${model.hintsRemaining} left',
      onPressed: enabled
          ? () {
              // Keep button visually stable while drawing; ignore tap safely.
              if (model.isDrawing) return;
              if (model.hintsRemaining > 0) {
                if (model.canHint) model.hint();
              } else {
                showHintShop(context, model);
              }
            }
          : null,
      primary: true,
    );
  }
}

class _EarlyFinishCard extends StatelessWidget {
  const _EarlyFinishCard({
    required this.remaining,
    required this.finish,
    required this.undo,
  });

  final int remaining;
  final int finish;
  final VoidCallback? undo;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final message = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Almost there!',
          style: GameText.title(palette).copyWith(fontSize: 20),
        ),
        Text(
          "Cover the $remaining highlighted ${remaining == 1 ? 'tile' : 'tiles'} before reaching $finish.",
          style: GameText.body(palette).copyWith(fontSize: 14),
        ),
      ],
    );
    final button = GameButton(
      label: 'Undo',
      icon: PathGlyph.undo,
      compact: true,
      expand: false,
      onPressed: undo,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: TweenAnimationBuilder<double>(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        tween: Tween(begin: reduced ? 0 : 12, end: 0),
        builder: (_, dy, child) =>
            Transform.translate(offset: Offset(0, dy), child: child),
        child: Semantics(
          liveRegion: true,
          child: GameCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 244 ||
                    MediaQuery.textScalerOf(context).scale(14) > 18) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [message, button],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: message),
                    const SizedBox(width: 8),
                    button,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BoardControls extends StatelessWidget {
  const _BoardControls({
    required this.undo,
    required this.hint,
    required this.end,
  });

  final Widget undo;
  final Widget hint;
  final Widget end;

  @override
  Widget build(BuildContext context) {
    final fontSize = GameText.label(context.palette).fontSize!;
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(fontSize) / fontSize,
    );
    const gap = SizedBox(width: GameTokens.spaceXs);
    return LayoutBuilder(
      builder: (context, bounds) {
        // Reserve equal side columns and space for a two-digit hint balance.
        final side = 104 * scale;
        final center = 132 * scale;
        final stacked =
            bounds.maxWidth < side * 2 + center + 2 * GameTokens.spaceXs;
        final actions = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: SizedBox(width: side, child: undo),
            ),
            gap,
            if (!stacked) ...[SizedBox(width: center, child: hint), gap],
            Flexible(
              child: SizedBox(width: side, child: end),
            ),
          ],
        );
        if (!stacked) return actions;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            actions,
            const SizedBox(height: GameTokens.space2xs),
            hint,
          ],
        );
      },
    );
  }
}

/// A compact board control. Hint is the one tinted action.
class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final PathGlyph icon;
  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null;
    final fill = primary && enabled ? p.route : p.quiet;
    final ink = !enabled
        ? p.mutedInk
        : primary
        ? p.onRoute
        : p.ink;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: InkResponse(
        onTap: onPressed,
        radius: 32,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: GameTokens.minTouch),
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: BoxConstraints(
                minHeight: 40,
                minWidth: primary ? 0 : 104,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: primary && enabled ? null : fill,
                gradient: primary && enabled
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [p.buttonTop, p.buttonBottom],
                      )
                    : null,
                borderRadius: BorderRadius.circular(GameTokens.pillRadius),
                border: primary && enabled
                    ? null
                    : Border.all(color: p.cardEdge),
                boxShadow: primary && enabled
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .16),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PathIcon(icon, size: 20, color: ink),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      style: GameText.numeric(
                        GameText.label(p)
                            .copyWith(color: ink, fontWeight: FontWeight.w700),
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

/// Maps elapsed milliseconds to the horizontal star depletion track `[0.0..1.0]`.
///
/// The three stars sit evenly at `0.16` (1★), `0.50` (2★), and `0.84` (3★)
/// with outer track padding so stars never touch the track endpoints.
@visibleForTesting
double starDepletionProgress(int elapsedMs, StarThresholds thresholds) {
  const x1 = 0.16;
  const x2 = 0.50;
  const x3 = 0.84;
  const tailMs = 2000;
  if (elapsedMs <= 0) return 1.0;
  if (elapsedMs < thresholds.threeStarMs) {
    final span = math.max(1, thresholds.threeStarMs);
    return (1.0 - (elapsedMs / span) * (1.0 - x3)).clamp(x3, 1.0);
  }
  if (elapsedMs <= thresholds.twoStarMs) {
    final span = math.max(1, thresholds.twoStarMs - thresholds.threeStarMs);
    return (x3 - ((elapsedMs - thresholds.threeStarMs) / span) * (x3 - x2))
        .clamp(x2, x3);
  }
  if (elapsedMs <= thresholds.oneStarMs) {
    final span = math.max(1, thresholds.oneStarMs - thresholds.twoStarMs);
    return (x2 - ((elapsedMs - thresholds.twoStarMs) / span) * (x2 - x1)).clamp(
      x1,
      x2,
    );
  }
  final pastOne = elapsedMs - thresholds.oneStarMs;
  if (pastOne >= tailMs) return 0.0;
  return (x1 * (1.0 - pastOne / tailMs)).clamp(0.0, x1);
}

/// Time-based horizontal star depletion bar rendered directly above controls.
class _StarDepletionBar extends StatefulWidget {
  const _StarDepletionBar({
    required this.model,
    required this.thresholds,
    required this.palette,
  });

  final AppModel model;
  final StarThresholds thresholds;
  final BoardPalette palette;

  @override
  State<_StarDepletionBar> createState() => _StarDepletionBarState();
}

class _StarDepletionBarState extends State<_StarDepletionBar>
    with SingleTickerProviderStateMixin {
  static const _starPositions = [0.16, 0.50, 0.84];

  late final AnimationController _controller;
  late final ValueNotifier<double> _progressNotifier;
  double _fromProgress = 1.0;
  double _toProgress = 1.0;
  int _activeStars = 3;
  bool _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    )..addListener(_onAnimate);
    final initialMs = widget.model.elapsed.value.inMilliseconds;
    _toProgress = starDepletionProgress(initialMs, widget.thresholds);
    _fromProgress = _toProgress;
    _progressNotifier = ValueNotifier<double>(_toProgress);
    _activeStars = widget.thresholds.rate(initialMs);
    widget.model.elapsed.addListener(_onElapsedChanged);
    widget.model.addListener(_onModelChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion && _controller.isAnimating) {
      _controller.stop();
      _fromProgress = _toProgress;
      _progressNotifier.value = _toProgress;
    }
  }

  @override
  void didUpdateWidget(covariant _StarDepletionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      oldWidget.model.elapsed.removeListener(_onElapsedChanged);
      oldWidget.model.removeListener(_onModelChanged);
      widget.model.elapsed.addListener(_onElapsedChanged);
      widget.model.addListener(_onModelChanged);
    }
    if (oldWidget.model != widget.model ||
        oldWidget.thresholds != widget.thresholds) {
      _snapToCurrent();
    }
  }

  @override
  void dispose() {
    widget.model.elapsed.removeListener(_onElapsedChanged);
    widget.model.removeListener(_onModelChanged);
    _controller.dispose();
    _progressNotifier.dispose();
    super.dispose();
  }

  void _snapToCurrent() {
    _controller.stop();
    final ms = widget.model.elapsed.value.inMilliseconds;
    final progress = starDepletionProgress(ms, widget.thresholds);
    _fromProgress = progress;
    _toProgress = progress;
    _progressNotifier.value = progress;
    final stars = widget.thresholds.rate(ms);
    if (stars != _activeStars && mounted) {
      setState(() => _activeStars = stars);
    }
  }

  void _onAnimate() {
    _progressNotifier.value =
        _fromProgress + (_toProgress - _fromProgress) * _controller.value;
  }

  void _onElapsedChanged() {
    final ms = widget.model.elapsed.value.inMilliseconds;
    final nextProgress = starDepletionProgress(ms, widget.thresholds);
    final stars = widget.thresholds.rate(ms);
    if (stars != _activeStars && mounted) {
      setState(() => _activeStars = stars);
    }
    if (_reducedMotion || widget.model.complete) {
      _controller.stop();
      _fromProgress = nextProgress;
      _toProgress = nextProgress;
      _progressNotifier.value = nextProgress;
      return;
    }
    if ((nextProgress - _toProgress).abs() > 1e-6) {
      _fromProgress = _progressNotifier.value;
      _toProgress = nextProgress;
      _controller.forward(from: 0);
    }
  }

  void _onModelChanged() {
    if (widget.model.complete) {
      _snapToCurrent();
    }
  }

  @override
  Widget build(BuildContext context) {
    const trackHeight = 7.0;
    const starSize = 22.0;
    const barHeight = 26.0;
    final highContrast =
        widget.palette == BoardPalette.palettes[PathwiseTheme.signal] ||
        MediaQuery.highContrastOf(context);

    return Semantics(
      label: '$_activeStars of 3 stars available',
      excludeSemantics: true,
      child: SizedBox(
        height: barHeight,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                CustomPaint(
                  size: Size(width, barHeight),
                  painter: _StarDepletionTrackPainter(
                    progressListenable: _progressNotifier,
                    trackColor: widget.palette.track,
                    fillColor: widget.palette.route,
                    trackHeight: trackHeight,
                  ),
                ),
                for (var i = 0; i < 3; i++)
                  Positioned(
                    left: width * _starPositions[i] - starSize / 2,
                    top: (barHeight - starSize) / 2,
                    child: AnimatedScale(
                      scale: i < _activeStars ? 1.0 : 0.88,
                      duration: _reducedMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      child: RatingStar(
                        earned: i < _activeStars,
                        size: starSize,
                        highContrast: highContrast,
                        palette: widget.palette,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StarDepletionTrackPainter extends CustomPainter {
  _StarDepletionTrackPainter({
    required this.progressListenable,
    required this.trackColor,
    required this.fillColor,
    required this.trackHeight,
  }) : super(repaint: progressListenable);

  final ValueListenable<double> progressListenable;
  final Color trackColor;
  final Color fillColor;
  final double trackHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final top = (size.height - trackHeight) / 2;
    final radius = Radius.circular(trackHeight / 2);
    final trackRect = Rect.fromLTWH(0, top, size.width, trackHeight);
    final trackRRect = RRect.fromRectAndRadius(trackRect, radius);

    canvas.drawRRect(trackRRect, Paint()..color = trackColor);

    final progress = progressListenable.value.clamp(0.0, 1.0);
    if (progress <= 0) return;

    canvas.save();
    canvas.clipRRect(trackRRect);
    final fillWidth = (size.width * progress).clamp(0.0, size.width);
    final fillRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, top, fillWidth, trackHeight),
      radius,
    );
    canvas.drawRRect(fillRRect, Paint()..color = fillColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StarDepletionTrackPainter oldDelegate) =>
      oldDelegate.trackColor != trackColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.trackHeight != trackHeight;
}

/// Keeps the same achievement callout on all three kinds of result.
class _NewAchievements extends StatelessWidget {
  const _NewAchievements({required this.model});

  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final recent = model.recentAchievements;
    final names = recent.length == 1
        ? recent.single.name
        : '${recent.length} achievements';
    return AchievementBanner(
      title: '$names unlocked!',
      description: model.suggestSharing
          ? 'View and share in Achievements'
          : 'View your achievements',
      asset: semanticAssetForNativeAchievement(recent.first),
      onTap: () => Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => const PlayGamesView())),
    );
  }
}

class _AttackResults extends StatelessWidget {
  const _AttackResults({required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final results = TimeAttackResults(model.attack!);
    final p = BoardPalette.palettes[model.theme]!;
    final recent = model.recentAchievements;
    final average = results.average;
    final fastest = results.fastest;
    return AtmosphericBackdrop(
      scenic: true,
      child: SafeArea(
        child: ResultsScaffold(
          title: results.headline,
          compactResults: true,
          subtitle: '${results.minutes}-minute challenge',
          hero: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                attackArtwork(results.minutes),
                width: 84,
                height: 84,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: GameTokens.spaceXs),
              Semantics(
                label: 'Score ${results.score}',
                excludeSemantics: true,
                child: Text(
                  '${results.score}',
                  style: GameText.numeric(
                    GameText.display(p).copyWith(
                      fontSize: 52,
                      height: 1,
                      color: results.newBest ? p.route : p.ink,
                    ),
                  ),
                ),
              ),
              Text('points', style: GameText.caption(p)),
            ],
          ),
          summary: GameCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                for (final (index, (art, label, value)) in [
                  (PathGlyph.solved, 'Puzzles solved', '${results.solved}'),
                  if (results.coins > 0)
                    (PathGlyph.coin, 'Coins earned', '+${results.coins}'),
                  if (average != null)
                    (PathGlyph.average, 'Average puzzle', formatTime(average)),
                  if (fastest != null)
                    (PathGlyph.fastest, 'Fastest puzzle', formatTime(fastest)),
                  if (results.previousBest > 0)
                    (
                      PathGlyph.medal,
                      'Previous best',
                      '${results.previousBest}',
                    ),
                ].indexed) ...[
                  if (index > 0) Divider(height: 1, color: p.cardEdge),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: MergeSemantics(
                      child: Row(
                        children: [
                          PathIcon(art, size: 32, color: p.ink),
                          const SizedBox(width: 12),
                          Expanded(child: Text(label, style: GameText.body(p))),
                          const SizedBox(width: 8),
                          Text(
                            value,
                            style: GameText.numeric(GameText.heading(p)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          rewards: recent.isEmpty ? null : _NewAchievements(model: model),
          navigation: ResultNavigation(
            primary: GameButton(
              label: 'Play again',
              icon: PathGlyph.replay,
              onPressed: model.openAttack,
            ),
            secondary: [
              GameButton(
                label: 'Share score',
                icon: PathGlyph.share,
                compact: true,
                variant: GameButtonVariant.tertiary,
                onPressed: () => const ShareDestinationService().open(
                  ShareResult.attack(
                    score: results.score,
                    puzzles: results.solved,
                    newBest: results.newBest,
                  ),
                  ShareDestination.android,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
