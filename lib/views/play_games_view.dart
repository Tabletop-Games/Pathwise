import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/achievement_sync.dart';
import '../logic/play_games.dart';
import '../logic/social_sharing.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/native_achievements.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';

class PlayGamesView extends StatefulWidget {
  const PlayGamesView({super.key});
  @override
  State<PlayGamesView> createState() => _PlayGamesViewState();
}

class _PlayGamesViewState extends State<PlayGamesView> {
  bool _busy = false;
  bool _claiming = false;
  String _message = '';
  final _recentlyClaimed = <String>{};
  final _claimTimers = <Timer>[];

  @override
  void dispose() {
    for (final timer in _claimTimers) {
      timer.cancel();
    }
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    var message = '';
    try {
      message = await action();
    } catch (_) {
      message = 'Google Play is unavailable right now';
    } finally {
      if (mounted) {
        setState(() {
          _message = message;
          _busy = false;
        });
      }
    }
  }

  String _accountMessage(AchievementSync sync) => sync.accountMismatch
      ? 'You switched Play Games accounts. Switch back to sync this save’s progress'
      : 'Showing your progress and unlocks Google Play has confirmed';

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final sync = context.watch<AchievementSync>();
    final counters = model.achievementCounters;
    final visible = nativeAchievements
        .where(
          (item) =>
              !item.hidden || item.earned(counters) || sync.confirmed(item),
        )
        .toList();
    final ready = visible
        .where(
          (item) =>
              item.earned(counters) &&
              (!model.nativeAchievementRewardClaimed(item) ||
                  _recentlyClaimed.contains(item.id)),
        )
        .toList();
    final inProgress =
        visible
            .where((item) => !item.earned(counters) && !sync.confirmed(item))
            .toList()
          ..sort((a, b) {
            final aProgress = max(
              a.progress(counters),
              sync.confirmedSteps(a),
            ).clamp(0, a.target);
            final bProgress = max(
              b.progress(counters),
              sync.confirmedSteps(b),
            ).clamp(0, b.target);
            final comparison = (bProgress * a.target).compareTo(
              aProgress * b.target,
            );
            if (comparison != 0) return comparison;
            return nativeAchievements
                .indexOf(a)
                .compareTo(nativeAchievements.indexOf(b));
          });
    final completed = visible
        .where(
          (item) =>
              !ready.contains(item) &&
              (item.earned(counters) || sync.confirmed(item)),
        )
        .toList();
    final palette = BoardPalette.palettes[model.theme]!;
    final earnedCount = ready.length + completed.length;
    final total = visible.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Achievements')),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: GameTokens.contentWidth),
              child: ListView(
                padding: const EdgeInsets.all(GameTokens.spaceMd),
                children: [
                  GameCard(
                    padding: const EdgeInsets.all(GameTokens.spaceMd),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const SemanticAssetImage(
                              SemanticAsset.achievementTrophy,
                              size: 48,
                              fallback: Icon(Icons.emoji_events_rounded),
                            ),
                            const SizedBox(width: GameTokens.spaceSm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$earnedCount of $total earned',
                                    style: GameText.numeric(
                                      GameText.title(palette),
                                    ),
                                  ),
                                  Text(
                                    ready.isEmpty
                                        ? 'Nothing to claim right now'
                                        : '${ready.length} ready to claim',
                                    style: GameText.body(palette),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: GameTokens.spaceSm),
                        GameProgressBar(
                          value: total == 0 ? 0 : earnedCount / total,
                          height: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: GameTokens.spaceSm),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _message.isNotEmpty
                          ? _message
                          : sync.configuredCount == 0 || !sync.enabled
                          ? 'Saved on this device · Play Games unavailable'
                          : switch (sync.status) {
                              AchievementSyncStatus.syncing =>
                                'Checking Google Play progress…',
                              AchievementSyncStatus.confirmed =>
                                _accountMessage(sync),
                              _ =>
                                'Google Play is unavailable. Local progress is saved for syncing.',
                            },
                      style: GameText.caption(palette),
                    ),
                  ),
                  for (final section in [
                    ('Ready to claim', ready),
                    ('In progress', inProgress),
                    ('Completed', completed),
                  ])
                    if (section.$2.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          0,
                          GameTokens.spaceMd,
                          0,
                          GameTokens.spaceXs,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            '${section.$1} (${section.$2.length})',
                            style: GameText.heading(palette),
                          ),
                        ),
                      ),
                      for (final item in section.$2)
                        _AchievementCard(
                          key: ValueKey(item.id),
                          item: item,
                          model: model,
                          sync: sync,
                          celebrating: _recentlyClaimed.contains(item.id),
                          claiming: _claiming,
                          onClaim: () => _claim(item),
                        ),
                    ],
                  if (sync.enabled) ...[
                    const SizedBox(height: GameTokens.spaceLg),
                    Semantics(
                      header: true,
                      child: Text(
                        'Google Play Games',
                        style: GameText.heading(palette),
                      ),
                    ),
                    const SizedBox(height: GameTokens.spaceXs),
                    GameButton(
                      variant: GameButtonVariant.secondary,
                      label: 'Open Google Play Achievements',
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () async => switch (await sync.openNative()) {
                                NativeAchievementScreen.opened => '',
                                NativeAchievementScreen.signInUnavailable =>
                                  'Play Games sign-in is unavailable. You can keep earning achievements here',
                                NativeAchievementScreen.unavailable =>
                                  'Google Play’s achievement screen could not open',
                              },
                            ),
                    ),
                    if (sync.configuredCount > 0) ...[
                      const SizedBox(height: GameTokens.spaceXs),
                      GameButton(
                        variant: GameButtonVariant.secondary,
                        label: 'Sync Progress',
                        onPressed:
                            _busy ||
                                sync.status == AchievementSyncStatus.syncing
                            ? null
                            : () => _run(() async {
                                await sync.refresh();
                                return '';
                              }),
                      ),
                    ],
                    for (final board in PlayGames.boards.entries) ...[
                      const SizedBox(height: GameTokens.spaceXs),
                      GameButton(
                        variant: GameButtonVariant.secondary,
                        label: board.key,
                        onPressed: _busy
                            ? null
                            : () => _run(() async {
                                if (!await PlayGames.isSignedIn() &&
                                    !await PlayGames.signIn()) {
                                  return 'Sign in to Play Games to view this leaderboard.';
                                }
                                return await PlayGames.openLeaderboard(
                                      board.value,
                                    )
                                    ? ''
                                    : 'Leaderboard unavailable.';
                              }),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Ignores a second tap while a claim is in flight so one reward is never
  /// requested twice. The wallet ledger remains the source of truth.
  Future<void> _claim(NativeAchievement item) async {
    if (_claiming) return;
    final model = context.read<AppModel>();
    setState(() {
      _claiming = true;
      _recentlyClaimed.add(item.id);
    });
    var success = false;
    try {
      success = await model.claimNativeAchievementReward(item);
    } finally {
      if (mounted) {
        setState(() => _claiming = false);
      }
    }
    if (!mounted) return;
    if (success && !MediaQuery.disableAnimationsOf(context)) {
      _claimTimers.add(
        Timer(const Duration(milliseconds: 900), () {
          if (mounted) setState(() => _recentlyClaimed.remove(item.id));
        }),
      );
    } else {
      setState(() => _recentlyClaimed.remove(item.id));
    }
  }
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({
    required this.item,
    required this.model,
    required this.sync,
    required this.celebrating,
    required this.claiming,
    required this.onClaim,
    super.key,
  });

  final NativeAchievement item;
  final AppModel model;
  final AchievementSync sync;
  final bool celebrating;
  final bool claiming;
  final Future<void> Function() onClaim;

  Widget _icon(BoardPalette palette) => item.metric == AchievementMetric.tips
      ? const SemanticAssetImage.path(
          'assets/art/tips/rabbit.webp',
          size: 44,
          fallback: Icon(Icons.emoji_events_rounded),
        )
      : SemanticAssetImage(
          semanticAssetForAchievementMetric(item.metric),
          size: 44,
          fallback: Icon(Icons.emoji_events_rounded, color: palette.route),
        );

  @override
  Widget build(BuildContext context) {
    final counters = model.achievementCounters;
    final local = item.earned(counters);
    final confirmed = sync.confirmed(item);
    final earned = local || confirmed;
    final claimed = model.nativeAchievementRewardClaimed(item);
    final palette = BoardPalette.palettes[model.theme]!;
    final progress = max(
      item.progress(counters),
      sync.confirmedSteps(item),
    ).clamp(0, item.target);
    final reward = economy.nativeAchievementCoins(item);
    final claimable = local && !claimed;
    final status = claimed
        ? (celebrating ? 'Reward claimed' : 'Claimed')
        : local
        ? 'Ready to claim'
        : confirmed
        ? 'Unlocked on Google Play'
        : '$progress of ${item.target}';
    return Padding(
      padding: const EdgeInsets.only(bottom: GameTokens.spaceXs),
      child: GameCard(
        selected: claimable,
        semanticLabel:
            '${item.name}. ${item.description}. $status. $reward coins',
        padding: const EdgeInsets.all(GameTokens.spaceSm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Opacity(opacity: earned ? 1 : .6, child: _icon(palette)),
                const SizedBox(width: GameTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name, style: GameText.heading(palette)),
                      const SizedBox(height: 2),
                      Text(item.description, style: GameText.body(palette)),
                    ],
                  ),
                ),
                if (claimed)
                  IconButton(
                    tooltip: 'Share achievement',
                    icon: const Icon(Icons.share_outlined),
                    onPressed: () => const ShareDestinationService().open(
                      ShareResult.achievement(item.name, item.description),
                      ShareDestination.android,
                    ),
                  ),
              ],
            ),
            if (!earned) ...[
              const SizedBox(height: GameTokens.spaceXs),
              GameProgressBar(
                value: progress / item.target,
                valueLabel: status,
                height: 6,
              ),
            ] else if (!claimable) ...[
              const SizedBox(height: GameTokens.spaceXs),
              Row(
                children: [
                  const SemanticAssetImage(SemanticAsset.check, size: 20),
                  const SizedBox(width: GameTokens.spaceXs),
                  Expanded(
                    child: Text(
                      status,
                      style: GameText.label(
                        palette,
                      ).copyWith(color: palette.route),
                    ),
                  ),
                  if (!claimed) Text('$reward coins'),
                ],
              ),
            ],
            if (claimable) ...[
              const SizedBox(height: GameTokens.spaceXs),
              GameButton(
                label: 'Claim $reward coins',
                loading: claiming && celebrating,
                onPressed: model.storageError || claiming
                    ? null
                    : () => unawaited(onClaim()),
              ),
            ],
            if (!earned)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Reward: $reward coins',
                  style: GameText.caption(palette),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
