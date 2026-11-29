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
import 'store_view.dart';

class PlayGamesView extends StatefulWidget {
  const PlayGamesView({super.key});
  @override
  State<PlayGamesView> createState() => _PlayGamesViewState();
}

enum _Filter {
  all('All'),
  ready('Ready to claim'),
  inProgress('In progress'),
  earned('Earned');

  const _Filter(this.label);
  final String label;
}

enum _State { ready, inProgress, earned }

class _Entry {
  const _Entry(this.item, this.state, this.progress);
  final NativeAchievement item;
  final _State state;

  /// 0 to target, the higher of local and Google Play confirmed progress.
  final int progress;
  double get fraction => item.target == 0 ? 0 : progress / item.target;
}

class _PlayGamesViewState extends State<PlayGamesView> {
  bool _busy = false;
  bool _claiming = false;
  String _message = '';
  _Filter _filter = _Filter.all;
  AchievementGroup? _group;

  /// Achievements claimed in this visit. They keep their place and show the
  /// success state until the filter changes, so a claim never makes a card
  /// jump or vanish under the player's finger.
  final _recentlyClaimed = <String>{};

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

  List<_Entry> _entries(AppModel model, AchievementSync sync) {
    final counters = model.achievementCounters;
    final entries = <_Entry>[];
    for (final item in nativeAchievements) {
      final local = item.earned(counters);
      final confirmed = sync.confirmed(item);
      if (item.hidden && !local && !confirmed) continue;
      final claimed = model.nativeAchievementRewardClaimed(item);
      final progress = max(
        item.progress(counters),
        sync.confirmedSteps(item),
      ).clamp(0, item.target);
      final state = local && (!claimed || _recentlyClaimed.contains(item.id))
          ? _State.ready
          : local || confirmed
          ? _State.earned
          : _State.inProgress;
      entries.add(_Entry(item, state, progress));
    }
    // Claimable first, then nearest completion, then unlocked ones. The sort is
    // stable on catalogue order for equal progress.
    final order = {for (final (i, e) in entries.indexed) e.item.id: i};
    entries.sort((a, b) {
      final rank = a.state.index.compareTo(b.state.index);
      if (rank != 0) return rank;
      if (a.state == _State.inProgress) {
        final byFraction = b.fraction.compareTo(a.fraction);
        if (byFraction != 0) return byFraction;
      }
      return order[a.item.id]!.compareTo(order[b.item.id]!);
    });
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final sync = context.watch<AchievementSync>();
    final palette = BoardPalette.palettes[model.theme]!;
    final all = _entries(model, sync);
    final earnedCount = all.where((e) => e.state != _State.inProgress).length;
    final readyCount = all.where((e) => e.state == _State.ready).length;
    final groups = [
      for (final group in AchievementGroup.values)
        if (all.any((e) => achievementGroupFor(e.item.metric) == group)) group,
    ];
    final shown = all.where((e) {
      final inFilter = switch (_filter) {
        _Filter.all => true,
        _Filter.ready => e.state == _State.ready,
        _Filter.inProgress => e.state == _State.inProgress,
        _Filter.earned => e.state != _State.inProgress,
      };
      return inFilter &&
          (_group == null || achievementGroupFor(e.item.metric) == _group);
    }).toList();
    final syncProblem =
        sync.enabled &&
        sync.configuredCount > 0 &&
        sync.status == AchievementSyncStatus.unavailable;
    return Scaffold(
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: GameTokens.contentWidth,
              ),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: GamePageHeader(
                      title: 'Achievements',
                      leading: IconButton(
                        tooltip: 'Back',
                        icon: Icon(Icons.arrow_back_rounded, color: palette.ink),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                      trailing: CurrencyBalance(
                        amount: model.coinBalance,
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) =>
                                const StoreView(section: StoreSection.coins),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GameTokens.spaceSm,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Overview(
                            earned: earnedCount,
                            total: all.length,
                            ready: readyCount,
                          ),
                          const SizedBox(height: GameTokens.spaceXs),
                          GameSegmented<_Filter>(
                            selected: _filter,
                            onChanged: (value) => setState(() {
                              _filter = value;
                              _recentlyClaimed.clear();
                            }),
                            segments: [
                              for (final f in _Filter.values)
                                (value: f, label: f.label),
                            ],
                          ),
                          if (groups.length > 1) ...[
                            const SizedBox(height: GameTokens.spaceXs),
                            SizedBox(
                              height: 40,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: [
                                  for (final group in [null, ...groups])
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        right: GameTokens.gap,
                                      ),
                                      child: ChoiceChip(
                                        label: Text(group?.label ?? 'Any type'),
                                        selected: _group == group,
                                        onSelected: (_) => setState(() {
                                          _group = group;
                                          _recentlyClaimed.clear();
                                        }),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (syncProblem || _message.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: GameTokens.spaceXs,
                              ),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  _message.isNotEmpty
                                      ? _message
                                      : 'Google Play is unavailable. Local progress is saved for syncing.',
                                  style: GameText.caption(
                                    palette,
                                  ).copyWith(color: palette.ink),
                                ),
                              ),
                            ),
                          const SizedBox(height: GameTokens.spaceXs),
                        ],
                      ),
                    ),
                  ),
                  if (shown.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(GameTokens.spaceMd),
                        child: Text(
                          'Nothing here yet.',
                          textAlign: TextAlign.center,
                          style: GameText.caption(palette),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: GameTokens.spaceSm,
                      ),
                      sliver: SliverList.builder(
                        itemCount: shown.length,
                        itemBuilder: (context, index) {
                          final entry = shown[index];
                          return _AchievementCard(
                            key: ValueKey(entry.item.id),
                            entry: entry,
                            model: model,
                            celebrating: _recentlyClaimed.contains(
                              entry.item.id,
                            ),
                            claiming: _claiming,
                            onClaim: () => _claim(entry.item),
                          );
                        },
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.all(GameTokens.spaceMd),
                    sliver: SliverToBoxAdapter(
                      child: _SyncFooter(
                        sync: sync,
                        busy: _busy,
                        status: _message.isNotEmpty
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
                        run: _run,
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

  /// Ignores a second tap while a claim is in flight so one reward is never
  /// requested twice. The wallet ledger remains the source of truth. A failed
  /// claim rolls the card back to claimable.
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
        setState(() {
          _claiming = false;
          if (!success) _recentlyClaimed.remove(item.id);
        });
      }
    }
  }
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.earned,
    required this.total,
    required this.ready,
  });

  final int earned, total, ready;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GameCard(
      padding: const EdgeInsets.all(10),
      semanticLabel:
          '$earned of $total earned${ready > 0 ? ', $ready ready to claim' : ''}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SemanticAssetImage(
                SemanticAsset.achievementTrophy,
                size: 32,
                fallback: Icon(Icons.emoji_events_rounded),
              ),
              const SizedBox(width: GameTokens.spaceXs),
              Expanded(
                child: Text(
                  '$earned of $total earned',
                  style: GameText.numeric(GameText.heading(p)),
                ),
              ),
              if (ready > 0)
                Text(
                  ready == 1 ? '1 reward ready' : '$ready rewards ready',
                  style: GameText.numeric(
                    GameText.label(p).copyWith(color: p.route),
                  ),
                ),
            ],
          ),
          const SizedBox(height: GameTokens.spaceXs),
          GameBar(value: total == 0 ? 0 : earned / total, height: 6),
        ],
      ),
    );
  }
}

class _SyncFooter extends StatelessWidget {
  const _SyncFooter({
    required this.sync,
    required this.busy,
    required this.status,
    required this.run,
  });

  final AchievementSync sync;
  final bool busy;
  final String status;
  final Future<void> Function(Future<String> Function()) run;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(status, textAlign: TextAlign.center, style: GameText.caption(p)),
        if (sync.enabled) ...[
          const SizedBox(height: GameTokens.spaceXs),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: GameTokens.gap,
            runSpacing: GameTokens.gap,
            children: [
              GameButton(
                variant: GameButtonVariant.secondary,
                compact: true,
                expand: false,
                label: 'Open Google Play Achievements',
                onPressed: busy
                    ? null
                    : () => run(
                        () async => switch (await sync.openNative()) {
                          NativeAchievementScreen.opened => '',
                          NativeAchievementScreen.signInUnavailable =>
                            'Play Games sign-in is unavailable. You can keep earning achievements here',
                          NativeAchievementScreen.unavailable =>
                            'Google Play’s achievement screen could not open',
                        },
                      ),
              ),
              if (sync.configuredCount > 0)
                GameButton(
                  variant: GameButtonVariant.secondary,
                  compact: true,
                  expand: false,
                  label: 'Sync Progress',
                  onPressed:
                      busy || sync.status == AchievementSyncStatus.syncing
                      ? null
                      : () => run(() async {
                          await sync.refresh();
                          return '';
                        }),
                ),
              for (final board in PlayGames.boards.entries)
                GameButton(
                  variant: GameButtonVariant.secondary,
                  compact: true,
                  expand: false,
                  label: board.key,
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          if (!await PlayGames.isSignedIn() &&
                              !await PlayGames.signIn()) {
                            return 'Sign in to Play Games to view this leaderboard.';
                          }
                          return await PlayGames.openLeaderboard(board.value)
                              ? ''
                              : 'Leaderboard unavailable.';
                        }),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({
    required this.entry,
    required this.model,
    required this.celebrating,
    required this.claiming,
    required this.onClaim,
    super.key,
  });

  final _Entry entry;
  final AppModel model;
  final bool celebrating;
  final bool claiming;
  final Future<void> Function() onClaim;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    final palette = context.palette;
    final reward = economy.nativeAchievementCoins(item);
    final ready = entry.state == _State.ready;
    final earned = entry.state != _State.inProgress;
    final claimed = model.nativeAchievementRewardClaimed(item);
    final art = Opacity(
      opacity: earned ? 1 : .6,
      child: SemanticAssetImage(
        semanticAssetForNativeAchievement(item),
        size: 40,
        fallback: Icon(Icons.emoji_events_rounded, color: palette.route),
      ),
    );
    final showClaim = ready && !(celebrating && claimed);
    final status = ready
        ? celebrating && claimed
              ? 'Reward claimed'
              : 'Ready to claim'
        : earned
        ? claimed
              ? 'Claimed'
              : 'Unlocked on Google Play'
        : '${entry.progress} of ${item.target}';
    return Padding(
      padding: const EdgeInsets.only(bottom: GameTokens.gap),
      child: GameCard(
        color: ready && !claimed
            ? Color.lerp(palette.card, palette.accent, palette.dark ? .14 : .16)
            : null,
        selected: ready && !claimed,
        semanticLabel:
            '${item.name}. ${item.description}. $status. $reward coins',
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                art,
                const SizedBox(width: GameTokens.spaceXs),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GameText.heading(palette),
                      ),
                      Text(
                        item.description,
                        maxLines: earned ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: GameText.caption(palette),
                      ),
                    ],
                  ),
                ),
                if (showClaim)
                  GameButton(
                    label: 'Claim',
                    compact: true,
                    expand: false,
                    variant: GameButtonVariant.purchase,
                    price: reward,
                    loading: claiming && celebrating,
                    onPressed: model.storageError || claiming
                        ? null
                        : () => unawaited(onClaim()),
                  )
                else if (earned) ...[
                  if (celebrating && claimed)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        'Claimed',
                        style: GameText.label(
                          palette,
                        ).copyWith(color: palette.route),
                      ),
                    )
                  else
                    const SemanticAssetImage(SemanticAsset.check, size: 24),
                  IconButton(
                    tooltip: 'Share achievement',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.share_outlined),
                    onPressed: () => const ShareDestinationService().open(
                      ShareResult.achievement(item.name, item.description),
                      ShareDestination.android,
                    ),
                  ),
                ],
              ],
            ),
            if (!earned) ...[
              const SizedBox(height: GameTokens.spaceXs),
              GameBar(value: entry.fraction, height: 6),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      status,
                      style: GameText.numeric(GameText.label(palette)),
                    ),
                  ),
                  Text(
                    '+$reward coins',
                    style: GameText.numeric(GameText.caption(palette)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
