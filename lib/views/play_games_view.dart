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
import '../ui/game_ui.dart';

class PlayGamesView extends StatefulWidget {
  const PlayGamesView({super.key});
  @override
  State<PlayGamesView> createState() => _PlayGamesViewState();
}

class _PlayGamesViewState extends State<PlayGamesView> {
  bool _busy = false;
  String _message = '';

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    var message = '';
    try {
      message = await action();
    } catch (_) {
      message = 'Google Play is unavailable right now.';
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
      ? 'You switched Play Games accounts. Switch back to sync this save’s progress.'
      : 'Showing your progress and unlocks Google Play has confirmed.';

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
              !model.nativeAchievementRewardClaimed(item),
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
    return Scaffold(
      appBar: AppBar(title: const Text('Achievements')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (sync.enabled) ...[
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () async => switch (await sync.openNative()) {
                          NativeAchievementScreen.opened => '',
                          NativeAchievementScreen.signInUnavailable => 'Play Games sign-in is unavailable. You can keep earning achievements here.',
                          NativeAchievementScreen.unavailable =>
                            'Google Play’s achievement screen could not open.',
                        },
                      ),
                child: const Text('Open Google Play Achievements'),
              ),
              if (sync.configuredCount > 0)
                OutlinedButton(
                  onPressed:
                      _busy || sync.status == AchievementSyncStatus.syncing
                      ? null
                      : () => _run(() async {
                          await sync.refresh();
                          return '';
                        }),
                  child: const Text('Sync Progress'),
                ),
              for (final board in PlayGames.boards.entries)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          if (!await PlayGames.isSignedIn() &&
                              !await PlayGames.signIn()) {
                            return 'Sign in to Play Games to view this leaderboard.';
                          }
                          return await PlayGames.openLeaderboard(board.value)
                              ? ''
                              : 'Leaderboard unavailable.';
                        }),
                  child: Text(board.key),
                ),
            ],
            if (_message.isNotEmpty)
              Semantics(liveRegion: true, child: Text(_message)),
            Text(
              sync.configuredCount == 0 || !sync.enabled
                  ? 'Google Play synchronization is unavailable in this build. You can still earn achievements locally.'
                  : switch (sync.status) {
                      AchievementSyncStatus.syncing =>
                        'Checking Google Play progress…',
                      AchievementSyncStatus.confirmed => _accountMessage(sync),
                      _ => 'Google Play is unavailable. Local progress is saved for syncing.',
                    },
            ),
            const SizedBox(height: 12),
            for (final section in [
              ('Ready to claim', ready),
              ('In progress', inProgress),
              ('Completed', completed),
            ])
              if (section.$2.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
                  child: Text(
                    section.$1,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                for (final item in section.$2)
                  _AchievementCard(item: item, model: model, sync: sync),
              ],
          ],
        ),
      ),
    );
  }
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({
    required this.item,
    required this.model,
    required this.sync,
  });

  final NativeAchievement item;
  final AppModel model;
  final AchievementSync sync;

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
    final status = claimed
        ? 'Claimed'
        : local
        ? 'Ready to claim'
        : confirmed
        ? 'Unlocked on Google Play'
        : '$progress / ${item.target}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GameCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: TextStyle(
                          color: palette.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.description,
                        style: TextStyle(color: palette.mutedInk, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                if (earned)
                  PopupMenuButton<String>(
                    tooltip: 'Achievement options',
                    onSelected: (_) => const ShareDestinationService().open(
                      ShareResult.achievement(item.name, item.description),
                      ShareDestination.android,
                    ),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'share',
                        child: Text('Share achievement'),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (!earned) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress / item.target,
                  minHeight: 5,
                  backgroundColor: palette.quiet,
                  color: palette.route,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    status,
                    style: TextStyle(
                      color: local && !claimed
                          ? palette.route
                          : palette.mutedInk,
                      fontWeight: local && !claimed
                          ? FontWeight.w700
                          : FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
                if (local && !claimed)
                  FilledButton(
                    onPressed: model.storageError
                        ? null
                        : () => model.claimNativeAchievementReward(item),
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.route,
                      foregroundColor: palette.onRoute,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text('Claim $reward coins'),
                  )
                else if (!claimed)
                  Text(
                    '$reward coins',
                    style: TextStyle(
                      color: palette.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
