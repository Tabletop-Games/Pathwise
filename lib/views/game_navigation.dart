import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/app_model.dart';
import '../model/native_achievements.dart';
import '../model/progression.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import 'campaign_journey_view.dart';
import 'fortune_view.dart';
import 'play_games_view.dart';
import 'progression_view.dart';
import 'store_view.dart';

enum GameTab { home, journey, store, progress }

class GameNavigation extends StatelessWidget {
  const GameNavigation({super.key, this.tab, this.onHome, this.onJourney});
  final GameTab? tab;
  final VoidCallback? onHome, onJourney;
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final navigator = Navigator.of(context);
    void switchTo(Widget page) {
      navigator.pushAndRemoveUntil<void>(
        MaterialPageRoute(builder: (_) => page),
        (r) => r.isFirst,
      );
    }

    void journey() {
      if (onJourney != null) {
        onJourney!();
        return;
      }
      if (tab == GameTab.journey) return;
      CampaignJourneyView.prepare(context);
      switchTo(const CampaignJourneyView());
    }

    return Material(
      color: palette.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              for (final (label, icon, action)
                  in <(String, IconData, VoidCallback)>[
                    (
                      'Home',
                      Icons.home_rounded,
                      onHome ?? () => navigator.popUntil((r) => r.isFirst),
                    ),
                    ('Journey', Icons.map_outlined, journey),
                    (
                      'Store',
                      Icons.storefront_rounded,
                      () {
                        if (tab != GameTab.store) switchTo(const StoreView());
                      },
                    ),
                    (
                      'Progress',
                      Icons.emoji_events_outlined,
                      () {
                        if (context
                                .findAncestorWidgetOfExactType<ProgressHub>() ==
                            null)
                          switchTo(const ProgressHub());
                      },
                    ),
                  ])
                Expanded(
                  child: Semantics(
                    key: ValueKey('nav-$label'),
                    selected: label.toLowerCase() == tab?.name,
                    button: true,
                    child: InkWell(
                      key: tab == GameTab.home && label == 'Store'
                          ? const ValueKey('store-card')
                          : null,
                      borderRadius: BorderRadius.circular(24),
                      splashFactory: NoSplash.splashFactory,
                      highlightColor: palette.route.withValues(alpha: .09),
                      onTap: action,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: label.toLowerCase() == tab?.name
                                    ? palette.route
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Icon(
                                icon,
                                size: 23,
                                color: label.toLowerCase() == tab?.name
                                    ? palette.onRoute
                                    : palette.mutedInk,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              label,
                              semanticsLabel:
                                  label == 'Journey' &&
                                      onJourney != null &&
                                      tab == null
                                  ? 'Return to Journey'
                                  : label == 'Home' && tab == null
                                  ? 'Return Home'
                                  : null,
                              textAlign: TextAlign.center,
                              style: GameText.caption(palette).copyWith(
                                color: label.toLowerCase() == tab?.name
                                    ? palette.route
                                    : palette.mutedInk,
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
        ),
      ),
    );
  }
}

class ProgressHub extends StatelessWidget {
  const ProgressHub({super.key});
  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final model = context.watch<AppModel>();
    final achievementCounters = model.achievementCounters;
    final availableAchievements = nativeAchievements
        .where(
          (item) =>
              item.earned(achievementCounters) &&
              !model.nativeAchievementRewardClaimed(item),
        )
        .length;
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

    return Scaffold(
      bottomNavigationBar: const GameNavigation(tab: GameTab.progress),
      body: AtmosphericBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 530),
              child: Column(
                children: [
                  const GamePageHeader(title: 'Progress'),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                      children: [
                        for (final (name, detail, art, target)
                            in <(String, String, SemanticAsset, Widget)>[
                              (
                                'Achievements',
                                availableAchievements > 0
                                    ? '$availableAchievements ready to claim'
                                    : 'View your collection',
                                SemanticAsset.achievementTrophy,
                                const PlayGamesView(),
                              ),
                              (
                                'Research',
                                '$researched upgrades unlocked',
                                SemanticAsset.achievementResearch,
                                const ProgressionView(),
                              ),
                              (
                                'Boosts',
                                '$active active · $owned available',
                                SemanticAsset.boostsNavigation,
                                const ProgressionView(boosts: true),
                              ),
                              (
                                'Fortune Wheel',
                                model.fortuneWait == 0 && !model.storageError
                                    ? 'Free spin'
                                    : model.fortuneWait > 0
                                    ? fortuneCountdown(model.fortuneWait)
                                    : 'Free spin paused',
                                SemanticAsset.fortuneWheel,
                                const FortuneView(),
                              ),
                            ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: GameCard(
                              onTap: () => Navigator.of(context).push<void>(
                                MaterialPageRoute(builder: (_) => target),
                              ),
                              child: Row(
                                children: [
                                  SemanticAssetImage(art, size: 52),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          style: GameText.heading(palette),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          detail,
                                          style: GameText.body(palette),
                                        ),
                                      ],
                                    ),
                                  ),
                                  PathIcon(
                                    PathGlyph.chevron,
                                    color: palette.mutedInk,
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
            ),
          ),
        ),
      ),
    );
  }
}
