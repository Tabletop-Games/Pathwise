import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/achievement_sync.dart';
import '../logic/play_games.dart';
import '../logic/social_sharing.dart';
import '../model/app_model.dart';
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

/// The one visible selector. [progress] holds what is still locked; [earned]
/// holds everything unlocked, with rewards waiting to be claimed listed first.
enum _Tab { progress, earned }

/// Length of every row, switcher and tint transition on this screen.
const _swap = Duration(milliseconds: 180);

enum _State { ready, inProgress, earned }

class _Entry {
  const _Entry(this.item, this.state, this.progress);
  final NativeAchievement item;
  final _State state;

  /// 0 to target, the higher of local and Google Play confirmed progress.
  final int progress;
  double get fraction => item.target == 0 ? 0 : progress / item.target;
}

/// A quiet heading between groups of rows in the list.
class _Section {
  const _Section(this.title);
  final String title;
}

class _PlayGamesViewState extends State<PlayGamesView> {
  bool _busy = false;
  bool _claiming = false;
  String _message = '';

  /// Chosen on first build: Earned when a reward is waiting, so pending
  /// rewards are the first thing the player sees.
  _Tab? _tab;
  AchievementGroup? _group;

  /// Achievements claimed in this visit. They keep their place and show the
  /// success state until the tab or category changes, so a claim never makes a
  /// row jump or vanish under the player's finger.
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
    // stable on catalogue order for equal progress, so the earned list keeps
    // catalogue order (no earned-at time is stored).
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

  /// List items for the selected tab. Section headings appear only when a
  /// reward is waiting, so everyone else sees a plain list.
  List<Object> _items(List<_Entry> visible, _Tab tab) {
    if (tab == _Tab.progress) {
      return [
        for (final e in visible)
          if (e.state == _State.inProgress) e,
      ];
    }
    final ready = [
      for (final e in visible)
        if (e.state == _State.ready) e,
    ];
    final claimed = [
      for (final e in visible)
        if (e.state == _State.earned) e,
    ];
    return [
      if (ready.isNotEmpty) ...[
        _Section('Ready to claim · ${ready.length}'),
        ...ready,
      ],
      if (claimed.isNotEmpty) ...[
        if (ready.isNotEmpty) const _Section('Claimed'),
        ...claimed,
      ],
    ];
  }

  void _select(_Tab tab) => setState(() {
    _tab = tab;
    _recentlyClaimed.clear();
  });

  void _setGroup(AchievementGroup? group) => setState(() {
    _group = group;
    _recentlyClaimed.clear();
  });

  Future<void> _chooseGroup(
    List<AchievementGroup> groups,
    Map<AchievementGroup, int> counts,
    int total,
  ) async {
    final choice = await showGameSheet<({AchievementGroup? group})>(
      context,
      builder: (context) => _CategorySheet(
        selected: _group,
        groups: groups,
        counts: counts,
        total: total,
      ),
    );
    if (choice == null || !mounted) return;
    _setGroup(choice.group);
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final sync = context.watch<AchievementSync>();
    final palette = context.palette;
    final all = _entries(model, sync);
    final earnedCount = all.where((e) => e.state != _State.inProgress).length;
    final rewardsReady = all
        .where(
          (e) =>
              e.state == _State.ready &&
              !model.nativeAchievementRewardClaimed(e.item),
        )
        .length;
    final counts = <AchievementGroup, int>{};
    for (final e in all) {
      counts.update(
        achievementGroupFor(e.item.metric),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    final groups = [
      for (final candidate in AchievementGroup.values)
        if (counts.containsKey(candidate)) candidate,
    ];
    final active = _group;
    final visible = active == null
        ? all
        : all
              .where((e) => achievementGroupFor(e.item.metric) == active)
              .toList();
    final progressCount = visible
        .where((e) => e.state == _State.inProgress)
        .length;
    final earnedListCount = visible.length - progressCount;
    final tab = _tab ??= rewardsReady > 0 ? _Tab.earned : _Tab.progress;
    final items = _items(visible, tab);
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
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: palette.ink,
                        ),
                        onPressed: () => Navigator.maybePop(context),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (groups.length > 1)
                            IconButton(
                              tooltip: 'Filter achievements',
                              icon: Icon(
                                active == null
                                    ? Icons.filter_list_rounded
                                    : Icons.filter_alt_rounded,
                                color: active == null
                                    ? palette.ink
                                    : palette.route,
                              ),
                              onPressed: () => unawaited(
                                _chooseGroup(groups, counts, all.length),
                              ),
                            ),
                          BalanceChip(
                            coins: model.coinBalance,
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => const StoreView(
                                  section: StoreSection.coins,
                                ),
                              ),
                            ),
                          ),
                        ],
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
                            rewardsReady: rewardsReady,
                          ),
                          const SizedBox(height: GameTokens.spaceXs),
                          GameSegmented<_Tab>(
                            selected: tab,
                            onChanged: _select,
                            segments: [
                              (
                                value: _Tab.progress,
                                label: 'In progress ($progressCount)',
                              ),
                              (
                                value: _Tab.earned,
                                label: 'Earned ($earnedListCount)',
                              ),
                            ],
                          ),
                          if (active != null)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _ActiveFilterChip(
                                label: active.label,
                                onClear: () => _setGroup(null),
                              ),
                            ),
                          if (syncProblem && _message.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: GameTokens.spaceXs,
                              ),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  'Google Play isn’t reachable. Progress is saved here.',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GameText.caption(palette),
                                ),
                              ),
                            ),
                          const SizedBox(height: GameTokens.spaceXs),
                        ],
                      ),
                    ),
                  ),
                  if (items.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(GameTokens.spaceMd),
                        child: Text(
                          tab == _Tab.progress
                              ? 'Everything here is earned.'
                              : 'Nothing earned yet.',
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
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          if (item is _Section) {
                            return _SectionHeader(item.title);
                          }
                          final entry = item as _Entry;
                          return _AchievementRow(
                            key: ValueKey(entry.item.id),
                            entry: entry,
                            claimed: model.nativeAchievementRewardClaimed(
                              entry.item,
                            ),
                            celebrating: _recentlyClaimed.contains(
                              entry.item.id,
                            ),
                            claiming: _claiming,
                            canClaim: !model.storageError,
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
                                _ => 'Google Play is unavailable. Local progress is saved for syncing.',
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
  /// claim rolls the row back to claimable.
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

/// One slim open row: count, thin progress bar and, only while rewards wait,
/// a small reward-coloured line. No card, so nothing nests inside a card.
class _Overview extends StatelessWidget {
  const _Overview({
    required this.earned,
    required this.total,
    required this.rewardsReady,
  });

  final int earned, total, rewardsReady;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rewards = rewardsReady == 1
        ? '1 reward ready'
        : '$rewardsReady rewards ready';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$earned of $total earned${rewardsReady > 0 ? ', $rewards' : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: GameTokens.space2xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: GameTokens.spaceSm,
              runSpacing: GameTokens.space2xs,
              children: [
                Text(
                  '$earned of $total earned',
                  style: GameText.numeric(GameText.heading(p)),
                ),
                if (rewardsReady > 0)
                  Text(
                    rewards,
                    style: GameText.numeric(
                      GameText.label(p).copyWith(color: p.route),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            GameBar(value: total == 0 ? 0 : earned / total, height: 4),
          ],
        ),
      ),
    );
  }
}

/// The dismissible chip that shows the active category under the overview.
class _ActiveFilterChip extends StatelessWidget {
  const _ActiveFilterChip({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: 'Clear $label filter',
      excludeSemantics: true,
      onTap: onClear,
      child: InkWell(
        onTap: onClear,
        borderRadius: BorderRadius.circular(GameTokens.pillRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: GameTokens.minTouch),
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(
                horizontal: GameTokens.spaceSm,
              ),
              decoration: BoxDecoration(
                color: p.route.withValues(alpha: p.dark ? .18 : .12),
                borderRadius: BorderRadius.circular(GameTokens.pillRadius),
                border: Border.all(color: p.route.withValues(alpha: .45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: GameText.label(p)),
                  const SizedBox(width: 6),
                  Icon(Icons.close_rounded, size: 16, color: p.ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet listing "All" and the groups that exist, with counts.
class _CategorySheet extends StatelessWidget {
  const _CategorySheet({
    required this.selected,
    required this.groups,
    required this.counts,
    required this.total,
  });

  final AchievementGroup? selected;
  final List<AchievementGroup> groups;
  final Map<AchievementGroup, int> counts;
  final int total;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    void pick(AchievementGroup? group) =>
        Navigator.pop<({AchievementGroup? group})>(context, (group: group));
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          GameTokens.margin,
          GameTokens.spaceSm,
          GameTokens.margin,
          GameTokens.spaceMd,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: GameTokens.spaceXs),
            child: Semantics(
              header: true,
              child: Text('Filter achievements', style: GameText.title(p)),
            ),
          ),
          _CategoryRow(
            label: 'All',
            count: total,
            selected: selected == null,
            onTap: () => pick(null),
          ),
          for (final group in groups)
            _CategoryRow(
              label: group.label,
              count: counts[group] ?? 0,
              selected: selected == group,
              onTap: () => pick(group),
            ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GameTokens.smallRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: GameTokens.minTouch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: GameTokens.spaceXs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: selected
                        ? GameText.heading(p).copyWith(color: p.route)
                        : GameText.heading(p),
                  ),
                ),
                Text('$count', style: GameText.numeric(GameText.caption(p))),
                SizedBox(
                  width: 28,
                  child: selected
                      ? Icon(Icons.check_rounded, size: 20, color: p.route)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GameTokens.spaceXs,
        GameTokens.spaceSm,
        GameTokens.spaceXs,
        GameTokens.space2xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: GameText.label(p).copyWith(color: p.mutedInk),
        ),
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
                          NativeAchievementScreen.signInUnavailable => 'Play Games sign-in is unavailable. You can keep earning achievements here',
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
                  label: 'Sync progress',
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

enum _Trailing { none, claim, share }

/// A flat achievement row: art, name and one to two lines of description, and
/// one trailing control that depends on the state. A hairline separates rows;
/// a claimable row also gets a low-alpha accent tint.
class _AchievementRow extends StatelessWidget {
  const _AchievementRow({
    required this.entry,
    required this.claimed,
    required this.celebrating,
    required this.claiming,
    required this.canClaim,
    required this.onClaim,
    super.key,
  });

  final _Entry entry;
  final bool claimed;
  final bool celebrating;
  final bool claiming;
  final bool canClaim;
  final Future<void> Function() onClaim;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    final p = context.palette;
    final reward = economy.nativeAchievementCoins(item);
    final ready = entry.state == _State.ready;
    final earned = entry.state != _State.inProgress;
    final claimable = ready && !claimed;
    final justClaimed = ready && claimed;
    final asset = semanticAssetForNativeAchievement(item);
    final mastery = switch (asset) {
      SemanticAsset.achievementCampaignMastery ||
      SemanticAsset.achievementStarTier2 ||
      SemanticAsset.achievementStarTier3 ||
      SemanticAsset.achievementDailyDevotion ||
      SemanticAsset.achievementDailyLegacy ||
      SemanticAsset.achievementTimeAttackTier2 ||
      SemanticAsset.achievementTimeAttackTier3 => true,
      _ => false,
    };
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _swap;
    final status = claimable
        ? 'Ready to claim'
        : justClaimed
        ? 'Reward claimed'
        : earned
        ? claimed
              ? 'Earned, reward claimed'
              : 'Earned'
        : '${entry.progress} of ${item.target}';
    final kind = claimable
        ? _Trailing.claim
        : claimed
        ? _Trailing.share
        : _Trailing.none;
    final trailing = switch (kind) {
      _Trailing.claim => GameButton(
        label: 'Claim',
        compact: true,
        expand: false,
        variant: GameButtonVariant.purchase,
        price: reward,
        loading: claiming && celebrating,
        onPressed: !canClaim || claiming ? null : () => unawaited(onClaim()),
      ),
      _Trailing.share => IconButton(
        tooltip: 'Share achievement',
        icon: Icon(Icons.share_outlined, color: p.mutedInk, size: 20),
        onPressed: () => const ShareDestinationService().open(
          ShareResult.achievement(item.name, item.description),
          ShareDestination.android,
        ),
      ),
      _Trailing.none => const SizedBox.shrink(),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: duration,
          padding: const EdgeInsets.symmetric(
            horizontal: GameTokens.spaceXs,
            vertical: GameTokens.space2xs,
          ),
          decoration: BoxDecoration(
            color: p.accent.withValues(
              alpha: claimable ? (p.dark ? .12 : .18) : 0,
            ),
            borderRadius: BorderRadius.circular(GameTokens.smallRadius),
          ),
          child: AnimatedSize(
            duration: duration,
            alignment: Alignment.topCenter,
            child: Row(
              children: [
                Opacity(
                  opacity: earned ? 1 : .6,
                  child: SemanticAssetImage(
                    asset,
                    size: 44,
                    fallback: Icon(
                      mastery
                          ? switch (item.metric) {
                              AchievementMetric.solves =>
                                Icons.landscape_rounded,
                              AchievementMetric.daily =>
                                asset == SemanticAsset.achievementDailyLegacy
                                    ? Icons.workspace_premium_rounded
                                    : Icons.calendar_month_rounded,
                              AchievementMetric.attackScore =>
                                Icons.speed_rounded,
                              _ =>
                                asset == SemanticAsset.achievementStarTier3
                                    ? Icons.auto_awesome_rounded
                                    : Icons.stars_rounded,
                            }
                          : switch (item.metric) {
                              AchievementMetric.solves =>
                                Icons.explore_outlined,
                              AchievementMetric.threeStar => Icons.star_rounded,
                              AchievementMetric.hintFree =>
                                Icons.lightbulb_outline,
                              AchievementMetric.precision =>
                                Icons.gps_fixed_rounded,
                              AchievementMetric.daily =>
                                Icons.event_available_rounded,
                              AchievementMetric.attackFinished ||
                              AchievementMetric.attackScore =>
                                Icons.timer_outlined,
                              AchievementMetric.research =>
                                Icons.science_outlined,
                              AchievementMetric.themes =>
                                Icons.palette_outlined,
                              AchievementMetric.tips => Icons.route_outlined,
                              AchievementMetric.crates =>
                                Icons.inventory_2_outlined,
                            },
                      size: 28,
                      color: p.route,
                    ),
                  ),
                ),
                const SizedBox(width: GameTokens.spaceSm),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: GameTokens.space2xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          container: true,
                          excludeSemantics: true,
                          label:
                              '${item.name}. ${item.description}. $status'
                              '${claimed ? '' : '. $reward coins'}',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GameText.heading(p),
                              ),
                              Text(
                                item.description,
                                maxLines: claimable ? 3 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: GameText.caption(p),
                              ),
                              if (!earned) ...[
                                const SizedBox(height: 6),
                                GameBar(value: entry.fraction, height: 6),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        status,
                                        style: GameText.numeric(
                                          GameText.label(p),
                                        ),
                                      ),
                                    ),
                                    const CoinMark(size: 14),
                                    const SizedBox(width: 4),
                                    Text(
                                      '$reward',
                                      style: GameText.numeric(
                                        GameText.caption(p),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (justClaimed)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                'Reward claimed',
                                style: GameText.label(p)
                                    .copyWith(color: p.route),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: GameTokens.spaceXs),
                AnimatedSwitcher(
                  duration: duration,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.centerRight,
                    children: [...previous, if (current != null) current],
                  ),
                  child: KeyedSubtree(key: ValueKey(kind), child: trailing),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: GameTokens.spaceXs),
          child: SizedBox(height: 1, child: ColoredBox(color: p.cardEdge)),
        ),
      ],
    );
  }
}
