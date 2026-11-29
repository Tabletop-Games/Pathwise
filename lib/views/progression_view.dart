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
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import 'components/economy_navigation.dart';
import 'store_view.dart';

enum _ProgressionTab {
  research('Research'),
  boosts('Boosts');

  const _ProgressionTab(this.label);
  final String label;
}

enum _BoostPage { inventory, shop }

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

/// A short benefit line for one research item.
String _researchBenefit(Research item) => switch (item) {
  Research.magnet => 'Bonus coins on first campaign clears',
  Research.golden => 'Bonus coins on hint-free first clears',
  Research.fortune => 'Bonus coins on first Daily clears',
  Research.mastery => 'Bonus coins on milestone rewards',
  Research.momentum => 'Bonus coins on every fifth first clear',
  Research.specialist => 'Bonus coins on every 7-day streak',
  Research.hunter => 'Supply crates arrive sooner',
  Research.collector => 'Supply crates stay on screen longer',
  Research.scout => 'Supply crates arrive even sooner',
  Research.efficiency => 'Boosts last longer',
  Research.savings => 'Boosts cost fewer coins',
  Research.tuning => 'Boosts last even longer',
  Research.procurement => 'Boosts cost even fewer coins',
};

/// The cumulative effect at a rank. Singular and plural are handled here.
String _formatEffect(Research item, int value) => switch (item) {
  Research.magnet ||
  Research.golden ||
  Research.fortune ||
  Research.mastery ||
  Research.momentum ||
  Research.specialist => '+$value ${value == 1 ? 'coin' : 'coins'}',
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
  var _boostPage = _BoostPage.inventory;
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
          padding: const EdgeInsets.only(bottom: 8),
          child: _researchHeader(model, palette),
        ),
        for (final branch in _ResearchBranch.values) ...[
          _researchSectionHeader(branch.title, branch.summary, palette),
          for (final item in branch.items) _research(model, item),
          const SizedBox(height: 4),
        ],
      ],
    );
  }

  Widget _researchSectionHeader(
    String title,
    String summary,
    BoardPalette palette,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: GameText.heading(palette)),
        ),
        Text(summary, style: GameText.caption(palette)),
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
      final ownedCount = owned.fold<int>(
        0,
        (sum, boost) => sum + (progress.inventory[boost.name] ?? 0),
      );
      final adsEnabled = context.watch<AdService>().enabled;

      return ListView(
        key: const PageStorageKey('boosts-list'),
        controller: _boostsScroll,
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
        children: [
          if (currentActive.isNotEmpty)
            _activeBoostStrip(model, palette, currentActive, currentNow),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GameSegmented<_BoostPage>(
              selected: _boostPage,
              onChanged: (page) => setState(() => _boostPage = page),
              segments: [
                (
                  value: _BoostPage.inventory,
                  label: 'Inventory ($ownedCount)',
                ),
                (value: _BoostPage.shop, label: 'Boost Shop'),
              ],
            ),
          ),
          if (_boostPage == _BoostPage.inventory) ...[
            if (owned.isEmpty)
              GameStatePanel.empty(
                title: 'Your inventory is empty',
                message:
                    'Collect boosts and activate them when you’re ready to play.',
                asset: SemanticAsset.boostsNavigation,
                actionLabel: 'Browse boosts',
                onAction: () => setState(() => _boostPage = _BoostPage.shop),
              ),
            for (final boost in owned)
              _inventoryCard(model, boost, palette, currentNow),
          ] else
            for (final boost in Boost.values)
              _shopCard(
                model,
                boost,
                palette,
                adsEnabled: adsEnabled,
                now: currentNow,
              ),
        ],
      );
    }

    if (active.isEmpty) return buildList(context);
    return _ActiveBoostTicker(builder: buildList);
  }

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
      padding: const EdgeInsets.all(10),
      semanticLabel:
          'Research Lab. $earnedRanks of $totalRanks ranks purchased. Permanent upgrades',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SemanticAssetImage(
                SemanticAsset.achievementResearch,
                size: 36,
                fallback: GameArt(ArtKind.research, size: 36),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Research Lab', style: GameText.heading(palette)),
                    Text(
                      'Permanent upgrades',
                      style: GameText.caption(palette),
                    ),
                  ],
                ),
              ),
              Text(
                '$earnedRanks / $totalRanks',
                style: GameText.numeric(GameText.label(palette)),
              ),
              if (masteredItem != null)
                IconButton(
                  icon: Icon(Icons.share_outlined, color: palette.mutedInk),
                  tooltip: 'Share ${masteredItem.title} milestone',
                  onPressed: () => const ShareDestinationService().open(
                    ShareResult.research(
                      masteredItem!.title,
                      masteredItem.limit,
                    ),
                    ShareDestination.android,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          GameBar(
            value: totalRanks == 0 ? 0 : earnedRanks / totalRanks,
            height: 6,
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
    final Widget? action = mastered
        ? null
        : !unlocked
        ? null
        : GameButton(
            label: 'Upgrade',
            compact: true,
            expand: false,
            variant: GameButtonVariant.purchase,
            price: price,
            affordable: shortfall <= 0,
            semanticLabel: shortfall > 0
                ? 'Upgrade ${item.title} to rank ${rank + 1} for $price coins. $shortfall more coins needed'
                : 'Upgrade ${item.title} to rank ${rank + 1} for $price coins',
            onPressed: model.storageError
                ? null
                : () => _buyResearch(model, item, price),
          );
    final effect = rank == 0 ? null : _formatEffect(item, item.effectAt(rank));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GameCard(
        key: ValueKey('research-${item.name}'),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _researchArtworkBadge(item, palette),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GameText.heading(
                          palette,
                        ).copyWith(color: unlocked ? palette.ink : palette.mutedInk),
                      ),
                      Text(
                        _researchBenefit(item),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GameText.caption(palette),
                      ),
                    ],
                  ),
                ),
                if (action != null) ...[const SizedBox(width: 8), action],
              ],
            ),
            if (!unlocked && prerequisite != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    GameArt(ArtKind.lock, size: 14),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'Requires ${prerequisite.title} · Rank 3',
                        style: GameText.caption(palette),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Semantics(
                    label: mastered
                        ? 'Max rank, $rank of ${item.limit}'
                        : 'Rank $rank of ${item.limit}',
                    excludeSemantics: true,
                    child: Text(
                      mastered ? 'Max rank' : 'Rank $rank/${item.limit}',
                      style: GameText.numeric(GameText.caption(palette)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SegmentIndicator(
                      filled: rank,
                      total: item.limit,
                      semanticLabel: 'Rank $rank of ${item.limit}',
                    ),
                  ),
                  if (effect != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      effect,
                      style: GameText.numeric(
                        GameText.label(palette).copyWith(
                          color: mastered ? palette.route : palette.ink,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Effective values: duration includes the research bonus.
  String _boostDuration(Progression progress, Boost boost) =>
      _compactDuration(progress.boostDurationMs(boost));

  /// Notes under a shop card about price reductions or an ended boost.
  String? _boostShopNote(AppModel model, Boost boost, {required int now}) {
    final progress = model.progression;
    final notes = <String>[];
    final price = progress.discount(boost.price);
    if (price < boost.price) {
      notes.add('Price ${boost.price} reduced to $price by research.');
    }
    final bonus = progress.durationBonus;
    if (bonus > 0) notes.add('Duration +$bonus% from research.');
    if ((progress.active[boost.name] ?? 0) > 0 &&
        progress.remaining(boost, now) == 0) {
      notes.add('Your last ${boost.title} has ended.');
    }
    return notes.isEmpty ? null : notes.join(' ');
  }

  Widget _boostMultiplier(Boost boost, BoardPalette palette) => Text(
    '${boost.multiplier}×',
    style: GameText.numeric(
      GameText.display(palette).copyWith(
        fontSize: 28,
        color: boost.multiplier >= 3 ? palette.accent : palette.ink,
      ),
    ),
  );

  Widget _inventoryCard(
    AppModel model,
    Boost boost,
    BoardPalette palette,
    int now,
  ) {
    final progress = model.progression;
    final quantity = progress.inventory[boost.name] ?? 0;
    final canActivate = progress.canActivate(boost, now);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GameCard(
        key: ValueKey('boost-inventory-${boost.name}'),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _boostArtworkBadge(boost, palette, size: 48),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(boost.title, style: GameText.heading(palette)),
                      Text(
                        '${boost.multiplier}× coins · ${_boostDuration(progress, boost)}',
                        style: GameText.numeric(GameText.caption(palette)),
                      ),
                      Text(
                        '×$quantity',
                        semanticsLabel: '$quantity owned',
                        style: GameText.numeric(GameText.label(palette)),
                      ),
                    ],
                  ),
                ),
                GameButton(
                  label: 'Activate',
                  compact: true,
                  expand: false,
                  semanticLabel: 'Activate ${boost.title}',
                  onPressed: !model.storageError && canActivate
                      ? () => model.activateBoost(boost)
                      : null,
                ),
              ],
            ),
            if (!canActivate)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Another boost is running. Only one can be active at a time.',
                  style: GameText.caption(palette),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _shopCard(
    AppModel model,
    Boost boost,
    BoardPalette palette, {
    required bool adsEnabled,
    required int now,
  }) {
    final progress = model.progression;
    final price = progress.discount(boost.price);
    final hasVideo =
        boost == Boost.doubleTen || boost == Boost.tripleFifteen;
    final surge = boost == Boost.tripleFifteen;
    final note = _boostShopNote(model, boost, now: now);
    final videoNote = hasVideo ? _boostVideoNote(model, boost, adsEnabled) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GameCard(
        key: ValueKey('boost-shop-${boost.name}'),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _boostArtworkBadge(boost, palette, size: 52),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(boost.title, style: GameText.heading(palette)),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          _boostMultiplier(boost, palette),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'coins · ${_boostDuration(progress, boost)}',
                              style: GameText.numeric(GameText.caption(palette)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _boostPurchaseAction(model, boost, price),
                    if (adsEnabled && hasVideo)
                      _boostVideoAction(model, boost),
                  ],
                ),
              ],
            ),
            if (surge && adsEnabled && !model.storageError) ...[
              const SizedBox(height: 8),
              _powerSurgeUnlock(model, palette),
            ],
            if (videoNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(videoNote, style: GameText.caption(palette)),
              ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(note, style: GameText.caption(palette)),
              ),
          ],
        ),
      ),
    );
  }

  /// The Power Surge video prerequisite: the day's coin videos. It reads
  /// `0/4` and is drawn as four steps. A paid purchase never depends on it.
  Widget _powerSurgeUnlock(AppModel model, BoardPalette palette) {
    final needed = economy.coinAdMilestone;
    final done = model.adsToday.clamp(0, needed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Free boost unlock',
                style: GameText.label(palette),
              ),
            ),
            Text(
              '$done/$needed',
              style: GameText.numeric(GameText.label(palette)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SegmentIndicator(
          filled: done,
          total: needed,
          semanticLabel: 'Free boost unlock, $done of $needed coin videos',
        ),
      ],
    );
  }

  /// Distinguishes the four video states for a boost: videos paused, ads
  /// unavailable, prerequisite not met, daily limit reached. Null when ready.
  String? _boostVideoNote(AppModel model, Boost boost, bool adsEnabled) {
    if (model.storageError) {
      return 'Videos are paused because saving is unavailable.';
    }
    if (!adsEnabled) return 'Videos are unavailable on this build.';
    if (boost == Boost.tripleFifteen) {
      if (model.boostAdsToday(boost) > 0) {
        return 'Daily video limit reached. Back tomorrow.';
      }
      if (model.adsToday < economy.coinAdMilestone) {
        return 'Watch ${economy.coinAdMilestone} coin videos today to unlock a free Power Surge.';
      }
    }
    return null;
  }

  Widget _boostPurchaseAction(AppModel model, Boost boost, int price) {
    return GameButton(
      label: 'Buy',
      compact: true,
      expand: false,
      variant: GameButtonVariant.purchase,
      price: price,
      affordable: model.coinBalance >= price,
      semanticLabel: 'Buy ${boost.title} for $price coins',
      onPressed: model.storageError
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
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: GameButton(
        label: used ? 'Daily limit' : 'Watch ad',
        compact: true,
        expand: false,
        variant: GameButtonVariant.rewarded,
        semanticLabel: used
            ? 'Daily video limit reached for ${boost.title}'
            : milestoneLocked
            ? 'Watch ${economy.coinAdMilestone} coin videos today to unlock a video for ${boost.title}'
            : 'Watch a video for one ${boost.title}',
        onPressed: model.canEarnBoostAd(boost)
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
      ),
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
