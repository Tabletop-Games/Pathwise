import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/play_games.dart';
import '../model/app_model.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import 'game_navigation.dart';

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
    Widget board(
      String name,
      String icon,
      int score,
      String detail, {
      bool automatic = false,
    }) {
      final id = PlayGames.enabled ? PlayGames.boards[name] : null;
      final available = id != null && id.isNotEmpty;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: GameCard(
          onTap: available && !busy ? () => _play(id) : null,
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Image.asset(
                    icon,
                    width: 62,
                    height: 62,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: GameText.heading(p)),
                        const SizedBox(height: 4),
                        Text(
                          detail,
                          style: score > 0
                              ? GameText.numeric(GameText.label(p))
                              : GameText.body(p),
                        ),
                      ],
                    ),
                  ),
                  if (available)
                    PathIcon(
                      PathGlyph.chevron,
                      color: p.route,
                      semanticLabel: 'View rankings',
                    ),
                ],
              ),
              if (!automatic && available && score > 0)
                GameButton(
                  label: 'Submit score',
                  semanticLabel: 'Submit score for $name',
                  compact: true,
                  expand: false,
                  variant: GameButtonVariant.secondary,
                  onPressed: busy ? null : () => _play(id, score: score),
                ),
            ],
          ),
        ),
      );
    }

    final time = model.rankedDailyTime;
    return Scaffold(
      bottomNavigationBar: const GameNavigation(tab: GameTab.progress),
      body: AtmosphericBackdrop(
        scenic: true,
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
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                      children: [
                        board(
                          PlayGames.daily,
                          'assets/art/ui/rank_daily.webp',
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
                                attackArtwork(minutes),
                                best,
                                best == 0
                                    ? 'Finish an unassisted run to qualify.'
                                    : 'Personal best · $best points',
                                automatic: true,
                              );
                            },
                          ),
                        board(
                          PlayGames.coins,
                          'assets/art/ui/rank_coins.webp',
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
