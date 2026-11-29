import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../logic/social_sharing.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/economy_activity.dart';
import '../model/progression.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_ui.dart';
import 'components/economy_navigation.dart';
import 'store_view.dart';

enum _ProgressionTab {
  research('Research'),
  boosts('Boosts');

  const _ProgressionTab(this.label);
  final String label;
}

enum _ResearchBranch {
  income(
    'Coins',
    'Bonus coins on first clears, Dailies, milestones and streaks.',
    'assets/art/resources/coin_stack_2.webp',
    ArtKind.coinStack2,
    [
      Research.magnet,
      Research.golden,
      Research.fortune,
      Research.mastery,
      Research.momentum,
      Research.specialist,
    ],
  ),
  supplies(
    'Crates',
    'Falling supply crates come sooner and stay on screen longer.',
    'assets/art/resources/crate.webp',
    ArtKind.crate,
    [Research.hunter, Research.collector, Research.scout],
  ),
  efficiency(
    'Efficiency',
    'Boosts last longer and cost fewer coins.',
    'assets/art/ui/boost.webp',
    ArtKind.bolt,
    [
      Research.efficiency,
      Research.savings,
      Research.tuning,
      Research.procurement,
    ],
  );

  const _ResearchBranch(
    this.title,
    this.summary,
    this.assetPath,
    this.fallbackArt,
    this.items,
  );
  final String title;
  final String summary;
  final String assetPath;
  final ArtKind fallbackArt;
  final List<Research> items;
}

String _compactDuration(int ms) {
  final totalSeconds = (ms / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return minutes > 0 ? '${hours}h ${minutes}m' : '${hours}h';
  }
  if (minutes > 0) {
    return seconds > 0 ? '${minutes}m ${seconds}s' : '${minutes}m';
  }
  return '${seconds}s';
}

/// What one research item does, matching how the model applies it.
String _researchDescription(Research item) => switch (item) {
  Research.magnet => 'Adds coins to every first campaign clear.',
  Research.golden =>
    'Adds coins to a first clear, campaign or Daily, finished without hints.',
  Research.fortune => 'Adds coins to every first Daily Challenge clear.',
  Research.mastery => 'Adds coins to every Pathwise milestone reward.',
  Research.momentum => 'Adds coins to every fifth first campaign clear.',
  Research.specialist =>
    'Adds coins when your Daily streak reaches a multiple of 7 days.',
  Research.hunter => 'Shortens the wait between falling supply crates.',
  Research.collector => 'Keeps a falling supply crate on screen longer.',
  Research.scout =>
    'Shortens the wait between falling supply crates, on top of Treasure Hunter.',
  Research.efficiency => 'Makes every boost last longer.',
  Research.savings => 'Lowers the coin price of boosts.',
  Research.tuning =>
    'Makes every boost last longer, on top of Boost Efficiency.',
  Research.procurement =>
    'Lowers the coin price of boosts, on top of Smart Savings.',
};

String _formatEffect(Research item, int value) => switch (item) {
  Research.magnet ||
  Research.golden ||
  Research.fortune ||
  Research.mastery ||
  Research.momentum ||
  Research.specialist => '+$value coins',
  Research.hunter || Research.scout => '-${value}s crate wait',
  Research.collector => '+${value}s crate time',
  Research.efficiency || Research.tuning => '+$value% boost time',
  Research.savings || Research.procurement => '-$value% boost price',
};

/// Vector stand-in for research art that is still a placeholder.
IconData _researchIcon(Research item) => switch (item) {
  Research.momentum => Icons.trending_up_rounded,
  _ => Icons.science_outlined,
};

class ProgressionView extends StatefulWidget {
  const ProgressionView({this.boosts = false, super.key});
  final bool boosts;

  @override
  State<ProgressionView> createState() => _ProgressionViewState();
}

class _ProgressionViewState extends State<ProgressionView> {
  late _ProgressionTab _tab;
  var _recordedResearchActivity = false;
  final _researchScroll = ScrollController();
  final _boostsScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _tab = widget.boosts ? _ProgressionTab.boosts : _ProgressionTab.research;
    if (_tab == _ProgressionTab.research) {
      _scheduleResearchActivity();
    }
  }

  @override
  void dispose() {
    _researchScroll.dispose();
    _boostsScroll.dispose();
    super.dispose();
  }

  void _scheduleResearchActivity() {
    if (_recordedResearchActivity) return;
    _recordedResearchActivity = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final model = context.read<AppModel>();
      final open = Research.values.where(
        (item) =>
            model.progression.unlocked(item) &&
            model.progression.rank(item) < item.limit,
      );
      final affordable = open
          .where(
            (item) =>
                item.price(model.progression.rank(item)) <= model.coinBalance,
          )
          .length;
      model.recordActivity(EconomyEvent.researchAffordable, affordable);
      model.recordActivity(
        EconomyEvent.researchUnavailable,
        open.length - affordable,
      );
    });
  }

  void _selectTab(_ProgressionTab tab) {
    if (_tab == tab) {
      final controller = tab == _ProgressionTab.research
          ? _researchScroll
          : _boostsScroll;
      if (!controller.hasClients || controller.offset <= 0) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        controller.jumpTo(0);
      } else {
        controller.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    setState(() => _tab = tab);
    if (tab == _ProgressionTab.research) {
      _scheduleResearchActivity();
    }
  }

  String _duration(int milliseconds) {
    final seconds = (milliseconds + 999) ~/ 1000;
    return seconds % 60 == 0
        ? '${seconds ~/ 60} min'
        : '${seconds ~/ 60}m ${seconds % 60}s';
  }

  void _feedback(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = BoardPalette.palettes[model.theme]!;
    final progression = model.progression;
    final now = model.progressionTime;
    final active = Boost.values
        .where((boost) => progression.remaining(boost, now) > 0)
        .toList();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(palette),
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 56,
          titleSpacing: 0,
          title: const Text(
            'Upgrades',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
          ),
          actions: [
            BalanceChip(
              coins: model.coinBalance,
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const StoreView(section: StoreSection.coins),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: AtmosphericBackdrop(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      child: GameSegmented<_ProgressionTab>(
                        selected: _tab,
                        onChanged: _selectTab,
                        segments: [
                          for (final tab in _ProgressionTab.values)
                            (value: tab, label: tab.label),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _tab == _ProgressionTab.boosts
                          ? _boostsBody(model, palette, active, now)
                          : _researchBody(model, palette),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _researchBody(AppModel model, BoardPalette palette) {
    return ListView(
      key: const PageStorageKey('research-all'),
      controller: _researchScroll,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _researchHeader(model, palette),
        ),
        for (final branch in _ResearchBranch.values) ...[
          _researchSectionHeader(branch.title, branch.summary, palette),
          for (final item in branch.items) _research(model, item),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _researchSectionHeader(
    String title,
    String summary,
    BoardPalette palette,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: palette.ink,
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              letterSpacing: 0.7,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          summary,
          style: TextStyle(color: palette.mutedInk, fontSize: 12.5),
        ),
        const SizedBox(height: 6),
        Container(height: 1, color: palette.cardEdge),
      ],
    ),
  );

  Widget _boostsBody(
    AppModel model,
    BoardPalette palette,
    List<Boost> active,
    int now,
  ) {
    Widget buildList(BuildContext context) {
      final progress = model.progression;
      final currentNow = model.progressionTime;
      final currentActive = [
        for (final boost in Boost.values)
          if (progress.remaining(boost, currentNow) > 0) boost,
      ];
      final owned = Boost.values
          .where((boost) => (progress.inventory[boost.name] ?? 0) > 0)
          .toList();
      final adsEnabled = context.watch<AdService>().enabled;

      return ListView(
        key: const PageStorageKey('boosts-list'),
        controller: _boostsScroll,
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
        children: [
          if (currentActive.isNotEmpty)
            _activeBoostStrip(model, palette, currentActive, currentNow),
          _boostSectionHeader('Your inventory', palette),
          if (owned.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No boosts in your inventory',
                    style: TextStyle(
                      color: palette.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Buy one below. Each boost multiplies the coins from puzzle clears while it runs.',
                    style: TextStyle(color: palette.mutedInk, fontSize: 12.5),
                  ),
                ],
              ),
            ),
          for (final boost in owned)
            _boostRow(
              key: ValueKey('boost-inventory-${boost.name}'),
              boost: boost,
              palette: palette,
              details: _boostDetails(progress, boost),
              quantity: progress.inventory[boost.name],
              note: progress.canActivate(boost, currentNow)
                  ? null
                  : 'Another boost is running. Only one can be active at a time.',
              actions: [
                ActionPill(
                  label: 'Activate',
                  semanticLabel: 'Activate ${boost.title}',
                  tone: ActionTone.primary,
                  onTap:
                      !model.storageError &&
                          progress.canActivate(boost, currentNow)
                      ? () => model.activateBoost(boost)
                      : null,
                ),
              ],
            ),
          const SizedBox(height: 10),
          _boostSectionHeader('Boost Shop', palette),
          for (final boost in Boost.values)
            _boostRow(
              key: ValueKey('boost-shop-${boost.name}'),
              boost: boost,
              palette: palette,
              details: _boostDetails(progress, boost),
              note: _boostShopNote(
                model,
                boost,
                adsEnabled: adsEnabled,
                now: currentNow,
              ),
              actions: [
                if (adsEnabled &&
                    (boost == Boost.doubleTen || boost == Boost.tripleFifteen))
                  _boostVideoAction(model, boost),
                _boostPurchaseAction(model, boost),
              ],
            ),
        ],
      );
    }

    if (active.isEmpty) return buildList(context);
    return _ActiveBoostTicker(builder: buildList);
  }

  Widget _boostSectionHeader(String title, BoardPalette palette) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          color: palette.ink,
          fontWeight: FontWeight.w800,
          fontSize: 17,
        ),
      ),
    ),
  );

  Widget _activeBoostStrip(
    AppModel model,
    BoardPalette palette,
    List<Boost> active,
    int now,
  ) {
    final progress = model.progression;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GameCard(
        selected: true,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GameArt(ArtKind.bolt, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Active boosts',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.route,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
            for (final boost in active) ...[
              const SizedBox(height: 8),
              Builder(
                builder: (context) {
                  final remaining = progress.remaining(boost, now);
                  final totalDuration = progress.boostDurationMs(boost);
                  return Row(
                    children: [
                      _boostArtworkBadge(boost, palette, size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 2,
                              children: [
                                Text(
                                  '${boost.multiplier}× ${boost.title}',
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  '${_duration(remaining)} left',
                                  style: TextStyle(
                                    color: palette.route,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            GameBar(
                              value: (remaining / totalDuration).clamp(0.0, 1.0),
                              height: 5,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _researchHeader(AppModel model, BoardPalette palette) {
    final progress = model.progression;
    var earnedRanks = 0;
    var totalRanks = 0;
    Research? masteredItem;
    for (final item in Research.values) {
      final r = progress.rank(item);
      earnedRanks += r;
      totalRanks += item.limit;
      if (r == item.limit) {
        masteredItem = item;
      }
    }
    return GameCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.quiet,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.cardEdge),
            ),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: SizedBox.square(
                dimension: 42,
                child: SemanticAssetImage(
                  SemanticAsset.achievementResearch,
                  size: 42,
                  fallback: GameArt(ArtKind.research, size: 42),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Research lab',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    InfoChip(
                      icon: GameArt(ArtKind.trophy, size: 14),
                      label: '$earnedRanks of $totalRanks ranks',
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Permanent upgrades. Each rank is bought once with coins and never expires.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.mutedInk, fontSize: 12),
                ),
              ],
            ),
          ),
          if (masteredItem != null)
            IconButton(
              icon: Icon(Icons.share_outlined, color: palette.mutedInk),
              tooltip: 'Share ${masteredItem.title} milestone',
              onPressed: () => const ShareDestinationService().open(
                ShareResult.research(masteredItem!.title, masteredItem.limit),
                ShareDestination.android,
              ),
            ),
        ],
      ),
    );
  }

  Widget _researchArtworkBadge(Research item, BoardPalette palette) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: palette.quiet,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: palette.cardEdge),
        ),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox.square(
            dimension: 38,
            child: SemanticAssetImage(
              semanticAssetForResearch(item),
              size: 38,
              fallback: Icon(
                _researchIcon(item),
                size: 30,
                color: palette.mutedInk,
              ),
            ),
          ),
        ),
      );

  Widget _boostArtworkBadge(
    Boost boost,
    BoardPalette palette, {
    double size = 56,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: boost.multiplier >= 3
          ? Color.lerp(palette.quiet, palette.accent, .16)
          : palette.quiet,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: boost.multiplier >= 3
            ? palette.accent.withValues(alpha: .5)
            : palette.cardEdge,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: SizedBox.square(
        dimension: size - 12,
        child: SemanticAssetImage(
          semanticAssetForBoost(boost),
          size: size - 12,
          fallback: Icon(
            Icons.bolt_rounded,
            size: size - 16,
            color: palette.accent,
          ),
        ),
      ),
    ),
  );

  /// Research purchases are synchronous. This holds the buttons until the
  /// rebuilt prices are on screen so a fast double tap cannot buy two ranks
  /// from one stale card.
  var _researchLocked = false;

  void _buyResearch(AppModel model, Research item, int price) {
    if (_researchLocked) return;
    final rank = model.progression.rank(item);
    if (model.coinBalance < price) {
      showInsufficientCoins(
        context,
        itemName: item.title,
        requiredCoins: price,
        currentBalance: model.coinBalance,
      );
      return;
    }
    _researchLocked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _researchLocked = false);
    if (model.research(item)) {
      _feedback('${item.title} reached rank ${rank + 1}');
    }
  }

  Widget _research(AppModel model, Research item) {
    final progress = model.progression;
    final rank = progress.rank(item);
    final mastered = rank == item.limit;
    final unlocked = progress.unlocked(item);
    final price = mastered ? 0 : item.price(rank);
    final shortfall = price - model.coinBalance;
    final palette = BoardPalette.palettes[model.theme]!;
    final prerequisite = item.prerequisite;
    final Widget action;
    if (mastered) {
      action = const ActionPill(label: 'Max rank', tone: ActionTone.selected);
    } else if (!unlocked) {
      action = Semantics(
        label: 'Locked. Reach rank 3 in ${prerequisite!.title} to unlock',
        excludeSemantics: true,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: palette.quiet,
            borderRadius: BorderRadius.circular(GameTokens.pillRadius),
            border: Border.all(color: palette.cardEdge),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GameArt(ArtKind.lock, size: 15),
              const SizedBox(width: 5),
              Text(
                'Locked',
                style: TextStyle(
                  color: palette.mutedInk,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      action = PricePill(
        price: price,
        affordable: shortfall <= 0,
        semanticLabel: 'Upgrade ${item.title} to rank ${rank + 1} for $price coins',
        onTap: model.storageError ? null : () => _buyResearch(model, item, price),
      );
    }
    final current = rank == 0
        ? 'Not researched yet'
        : _formatEffect(item, item.effectAt(rank));
    final next = mastered ? null : _formatEffect(item, item.effectAt(rank + 1));
    final rankLabel = mastered ? 'Max rank' : 'Rank $rank / ${item.limit}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GameCard(
        key: ValueKey('research-${item.name}'),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _researchArtworkBadge(item, palette),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: unlocked ? palette.ink : palette.mutedInk,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _researchDescription(item),
                        style: TextStyle(color: palette.mutedInk, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                action,
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 2,
              children: [
                Text(
                  'Now: $current',
                  style: TextStyle(
                    color: unlocked ? palette.ink : palette.mutedInk,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
                if (next != null)
                  Text(
                    'Next: $next',
                    style: TextStyle(
                      color: unlocked ? palette.route : palette.mutedInk,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
              ],
            ),
            if (!unlocked && prerequisite != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  GameArt(ArtKind.lock, size: 13),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Reach rank 3 in ${prerequisite.title} to unlock. '
                      'It is rank ${progress.rank(prerequisite)} of ${prerequisite.limit} now.',
                      style: TextStyle(
                        color: palette.mutedInk,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: GameBar(value: rank / item.limit, height: 7)),
                const SizedBox(width: 8),
                Semantics(
                  label: mastered
                      ? 'Max rank, $rank of ${item.limit}'
                      : 'Rank $rank of ${item.limit}',
                  excludeSemantics: true,
                  child: Text(
                    rankLabel,
                    style: GameText.numeric(
                      TextStyle(
                        color: palette.mutedInk,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Effective values: duration includes the research bonus.
  String _boostDetails(Progression progress, Boost boost) {
    final duration = _compactDuration(progress.boostDurationMs(boost));
    final bonus = progress.durationBonus;
    final base = '${boost.multiplier}× coins for $duration';
    return bonus > 0 ? '$base (+$bonus% from research)' : base;
  }

  /// One line under a shop row: why a video or purchase may be unavailable,
  /// the discounted price, or that the last boost ran out.
  String? _boostShopNote(
    AppModel model,
    Boost boost, {
    required bool adsEnabled,
    required int now,
  }) {
    final progress = model.progression;
    final notes = <String>[];
    final price = progress.discount(boost.price);
    if (price < boost.price) {
      notes.add('Price ${boost.price} reduced to $price by research.');
    }
    if ((progress.active[boost.name] ?? 0) > 0 &&
        progress.remaining(boost, now) == 0) {
      notes.add('Your last ${boost.title} has ended.');
    }
    final hasVideo = boost == Boost.doubleTen || boost == Boost.tripleFifteen;
    if (hasVideo) {
      if (model.storageError) {
        notes.add('Videos are paused because saving is unavailable.');
      } else if (!adsEnabled) {
        notes.add('Videos are unavailable on this build.');
      } else if (boost == Boost.tripleFifteen &&
          model.boostAdsToday(boost) > 0) {
        notes.add('Daily video limit reached. Back tomorrow.');
      } else if (boost == Boost.tripleFifteen &&
          model.adsToday < economy.coinAdMilestone) {
        notes.add(
          'Watch ${economy.coinAdMilestone} coin videos today to unlock a video here (${model.adsToday} of ${economy.coinAdMilestone}).',
        );
      }
    }
    return notes.isEmpty ? null : notes.join(' ');
  }

  Widget _boostRow({
    required Key key,
    required Boost boost,
    required BoardPalette palette,
    required String details,
    required List<Widget> actions,
    int? quantity,
    String? note,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GameCard(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth < (actions.length == 2 ? 300 : 245) ||
                  MediaQuery.textScalerOf(context).scale(14) > 18;
              final description = Row(
                children: [
                  _boostArtworkBadge(boost, palette, size: 42),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          boost.title,
                          style: TextStyle(
                            color: palette.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          details,
                          style: TextStyle(
                            color: palette.mutedInk,
                            fontSize: 12.5,
                          ),
                        ),
                        if (quantity != null)
                          Text(
                            '$quantity owned',
                            style: TextStyle(
                              color: palette.ink,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
              final actionGroup = Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 4,
                children: actions,
              );
              if (stacked) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [description, actionGroup],
                );
              }
              return Row(
                children: [
                  Expanded(child: description),
                  const SizedBox(width: 8),
                  actionGroup,
                ],
              );
            },
          ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  note,
                  style: TextStyle(color: palette.mutedInk, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _boostPurchaseAction(AppModel model, Boost boost) {
    final price = model.progression.discount(boost.price);
    return PricePill(
      price: price,
      affordable: model.coinBalance >= price,
      semanticLabel: 'Buy ${boost.title} for $price coins',
      onTap: model.storageError
          ? null
          : () {
              if (model.coinBalance < price) {
                showInsufficientCoins(
                  context,
                  itemName: boost.title,
                  requiredCoins: price,
                  currentBalance: model.coinBalance,
                );
              } else {
                model.buyBoost(boost);
              }
            },
    );
  }

  Widget _boostVideoAction(AppModel model, Boost boost) {
    // Quick Charge videos are unlimited. Power Surge needs the day's coin
    // videos first and then allows one video a day.
    final used = boost == Boost.tripleFifteen && model.boostAdsToday(boost) > 0;
    final milestoneLocked =
        boost == Boost.tripleFifteen &&
        model.adsToday < economy.coinAdMilestone;
    return ActionPill(
      label: used
          ? 'Daily limit'
          : milestoneLocked
          ? 'Video locked'
          : 'Watch',
      icon: used
          ? Icons.schedule_rounded
          : milestoneLocked
          ? Icons.lock_outline_rounded
          : Icons.play_arrow_rounded,
      semanticLabel: used
          ? 'Daily video limit reached for ${boost.title}'
          : milestoneLocked
          ? 'Watch ${economy.coinAdMilestone} coin videos today to unlock a video for ${boost.title}'
          : 'Watch a video for one ${boost.title}',
      onTap: model.canEarnBoostAd(boost)
          ? () async {
              final ads = context.read<AdService>();
              bool current() =>
                  mounted && ModalRoute.isCurrentOf(context) == true;
              if (!ads.readyFor(RewardPlacement.boost)) {
                await ads.prepare(canPresent: current);
              }
              if (!current()) return;
              final shown = await ads.watchVideo(
                (event) => model.grantBoostAd(boost, event),
                placement: RewardPlacement.boost,
                canPresent: () => current() && model.canEarnBoostAd(boost),
              );
              if (!shown && current()) _feedback('Video unavailable');
            }
          : null,
    );
  }
}

class _ActiveBoostTicker extends StatefulWidget {
  const _ActiveBoostTicker({required this.builder});
  final WidgetBuilder builder;

  @override
  State<_ActiveBoostTicker> createState() => _ActiveBoostTickerState();
}

class _ActiveBoostTickerState extends State<_ActiveBoostTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
