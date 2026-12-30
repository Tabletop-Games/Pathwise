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
    void select(GameTab target) {
      if (ModalRoute.isCurrentOf(context) == false) return;
      final navigator = Navigator.of(context);
      if (target == GameTab.home) {
        if (onHome != null) {
          onHome!();
        } else {
          navigator.popUntil((r) => r.isFirst);
        }
        return;
      }
      if (target == GameTab.journey && onJourney != null) {
        onJourney!();
        return;
      }
      if (target == tab) {
        final atRoot = switch (target) {
          GameTab.store =>
            context.findAncestorWidgetOfExactType<StoreView>() != null,
          GameTab.progress =>
            context.findAncestorWidgetOfExactType<ProgressHub>() != null,
          _ => true,
        };
        if (atRoot) return;
      }
      if (target == GameTab.journey) CampaignJourneyView.prepare(context);
      final from = tab ?? GameTab.home;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250);
      navigator.pushAndRemoveUntil<void>(
        PageRouteBuilder<void>(
          transitionDuration: duration,
          reverseTransitionDuration: duration,
          pageBuilder: (_, _, _) => switch (target) {
            GameTab.home => throw StateError('Home is the root route'),
            GameTab.journey => const CampaignJourneyView(),
            GameTab.store => const StoreView(),
            GameTab.progress => const ProgressHub(),
          },
          transitionsBuilder: (context, animation, _, child) {
            // Back always reveals Home, even after a right-to-left tab change.
            final returning = animation.status == AnimationStatus.reverse;
            final source = returning ? GameTab.home : from;
            final sign = target.index < source.index ? -1.0 : 1.0;
            // Reverse the easing as well as the direction on return.
            final t = returning
                ? 1 - Curves.easeOutCubic.transform(1 - animation.value)
                : Curves.easeOutCubic.transform(animation.value);
            return Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: (t * 1.6).clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(
                      32 *
                          (1 - t) *
                          sign *
                          (Directionality.of(context) == TextDirection.rtl
                              ? -1
                              : 1),
                      0,
                    ),
                    child: RepaintBoundary(child: child),
                  ),
                ),
                // Keep the bar stationary across the two moving Scaffolds.
                if (animation.isAnimating)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AbsorbPointer(
                      child: ExcludeSemantics(
                        child: _TabBar(
                          position:
                              source.index + (target.index - source.index) * t,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        (r) => r.isFirst,
      );
    }

    return _TabBar(
      position: tab?.index.toDouble(),
      onSelect: select,
      returnToJourney: onJourney != null && tab == null,
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.position,
    this.onSelect,
    this.returnToJourney = false,
  });
  final double? position;
  final ValueChanged<GameTab>? onSelect;
  final bool returnToJourney;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Material(
      color: p.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Stack(
            children: [
              if (position != null)
                Positioned(
                  top: 4,
                  left: 0,
                  right: 0,
                  child: FractionallySizedBox(
                    widthFactor: 1 / GameTab.values.length,
                    alignment: AlignmentDirectional(
                      2 * position! / (GameTab.values.length - 1) - 1,
                      0,
                    ),
                    child: Center(
                      child: Container(
                        width: 51,
                        height: 31,
                        decoration: BoxDecoration(
                          color: p.route,
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  ),
                ),
              Row(
                children: [
                  for (final item in GameTab.values)
                    Expanded(child: _destination(context, item)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _destination(BuildContext context, GameTab item) {
    final p = context.palette;
    final active = position?.round();
    final (label, icon) = switch (item) {
      GameTab.home => ('Home', Icons.home_rounded),
      GameTab.journey => ('Journey', Icons.map_outlined),
      GameTab.store => ('Store', Icons.storefront_rounded),
      GameTab.progress => ('Progress', Icons.emoji_events_outlined),
    };
    final selected = active == item.index;
    final overPill =
        position != null &&
        (position! - item.index).abs() *
                MediaQuery.sizeOf(context).width /
                GameTab.values.length <
            25;
    return Semantics(
      key: onSelect == null ? null : ValueKey('nav-$label'),
      selected: selected,
      button: true,
      child: InkWell(
        key: onSelect != null && active == 0 && item == GameTab.store
            ? const ValueKey('store-card')
            : null,
        borderRadius: BorderRadius.circular(24),
        splashFactory: NoSplash.splashFactory,
        highlightColor: p.route.withValues(alpha: .09),
        onTap: onSelect == null ? null : () => onSelect!(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 31,
                child: Center(
                  child: Icon(
                    icon,
                    size: 23,
                    color: overPill ? p.onRoute : p.mutedInk,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                textAlign: TextAlign.center,
                semanticsLabel: item == GameTab.journey && returnToJourney
                    ? 'Return to Journey'
                    : item == GameTab.home && position == null
                    ? 'Return Home'
                    : null,
                style: GameText.caption(p)
                    .copyWith(color: selected ? p.route : p.mutedInk),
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
                  const GamePageHeader(title: 'Progress', showBack: false),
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
