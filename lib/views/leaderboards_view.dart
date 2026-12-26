import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/play_games.dart';
import '../model/app_model.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';

class LeaderboardsView extends StatefulWidget {
  const LeaderboardsView({super.key});

  @override
  State<LeaderboardsView> createState() => _LeaderboardsViewState();
}

class _LeaderboardsViewState extends State<LeaderboardsView> {
  bool busy = false;

  Future<void> _play(String id, {int? score}) async {
    if (busy) return;
    setState(() => busy = true);
    final signedIn = await PlayGames.isSignedIn() || await PlayGames.signIn();
    if (!mounted) return;
    final message = !signedIn
        ? 'Sign in to Play Games to continue.'
        : score == null
        ? await PlayGames.openLeaderboard(id)
              ? ''
              : 'Leaderboard unavailable.'
        : await PlayGames.submitScore(id, score)
        ? 'Score submitted.'
        : 'Could not submit score. Try again later.';
    if (!mounted) return;
    setState(() => busy = false);
    if (message.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final p = context.palette;
    Widget board(String name, String icon, int score, String detail) {
      final id = PlayGames.enabled ? PlayGames.boards[name] : null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Image.asset(
              'assets/art/ui/rank_$icon.webp',
              width: 64,
              height: 64,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: GameText.heading(p)),
                  Text(detail, style: GameText.body(p)),
                  if (id != null && id.isNotEmpty)
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: busy ? null : () => _play(id),
                          child: const Text('Rankings'),
                        ),
                        if (score > 0)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _play(id, score: score),
                            child: const Text('Submit score'),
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

    final time = model.rankedDailyTime;
    return Scaffold(
      body: AtmosphericBackdrop(
        plain: true,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: GameTokens.contentWidth,
              ),
              child: Column(
                children: [
                  const GamePageHeader(title: 'Leaderboards'),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      children: [
                        board(
                          PlayGames.daily,
                          'daily',
                          time,
                          time == 0
                              ? 'Finish today’s challenge without hints or Clear.'
                              : 'Today · ${(time / 1000).toStringAsFixed(3)} s',
                        ),
                        for (final minutes in const [1, 3, 5])
                          Builder(
                            builder: (_) {
                              final best = model.attackHistory
                                  .where(
                                    (run) =>
                                        run.minutes == minutes && run.canRank,
                                  )
                                  .fold<int>(
                                    0,
                                    (best, run) => max(best, run.score),
                                  );
                              return board(
                                PlayGames.attackName(minutes),
                                'attack$minutes',
                                best,
                                best == 0
                                    ? 'Finish an unassisted run to qualify.'
                                    : 'Personal best · $best points',
                              );
                            },
                          ),
                        board(
                          PlayGames.coins,
                          'coins',
                          model.coinsEarned,
                          '${model.coinsEarned} coins earned',
                        ),
                      ],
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
