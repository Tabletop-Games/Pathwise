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
import '../ui/path_icon.dart';
import 'components/economy_navigation.dart';
import 'game_navigation.dart';
import 'store_view.dart';

enum _ProgressionTab {
  research('Research'),
  boosts('Boosts');

  const _ProgressionTab(this.label);
  final String label;
}

/// The three research groupings, in display order.
enum _ResearchBranch {
  income('Coin earnings', [
    Research.magnet,
    Research.golden,
    Research.fortune,
    Research.mastery,
    Research.momentum,
    Research.specialist,
  ]),
  supplies('Supply crates', [
    Research.hunter,
    Research.collector,
    Research.scout,
  ]),
  efficiency('Boost upgrades', [
    Research.efficiency,
    Research.savings,
    Research.tuning,
    Research.procurement,
  ]);

  const _ResearchBranch(this.title, this.items);
  final String title;
  final List<Research> items;
}

/// Rank of the prerequisite that unlocks an advanced research item. This
/// mirrors `Progression.unlocked`.
const _unlockRank = 3;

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

/// A short benefit line for one research item. Each line describes what
/// `AppModel` and `Progression` actually apply.
String _researchBenefit(Research item) => switch (item) {
  Research.magnet => 'Bonus coins on first campaign clears',
  Research.golden => 'Bonus coins on hint-free first clears',
  Research.fortune => 'Bonus coins on first Daily clears',
  Research.mastery => 'Bonus coins on automatic achievements',
  Research.momentum => 'Bonus coins on every fifth first campaign clear',
  Research.specialist => 'Bonus coins on every seventh Daily streak day',
  Research.hunter => 'Supply crates arrive sooner',
  Research.collector => 'Supply crates stay on screen longer',
  Research.scout => 'Supply crates arrive even sooner',
  Research.efficiency => 'Boosts last longer',
  Research.savings => 'Boosts cost fewer coins',
  Research.tuning => 'Boosts last even longer',
  Research.procurement => 'Boosts cost even fewer coins',
};

/// The cumulative effect at a rank. Singular and plural are handled here.
/// The duration and discount items add their percentages to the same total,
/// so every one of them reads as a plain percentage.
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

/// True when text is scaled enough that side-by-side layouts no longer fit.
bool _largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(14) / 14 > 1.2;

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
            model.researchClearsLeft(item) == 0 &&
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
    if (seconds < 60) return '${seconds}s';
    return seconds % 60 == 0
        ? '${seconds ~/ 60} min'
        : '${seconds ~/ 60}m ${seconds % 60}s';
  }

  void _feedback(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openCoinStore() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const StoreView(section: StoreSection.coins),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final palette = context.palette;
    final progression = model.progression;
    final now = model.progressionTime;
    final active = Boost.values
        .where((boost) => progression.remaining(boost, now) > 0)
        .toList();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(palette),
      child: Scaffold(
        bottomNavigationBar: const GameNavigation(tab: GameTab.progress),
        body: AtmosphericBackdrop(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: GameTokens.contentWidth,
                ),
                child: Column(
                  children: [
                    GamePageHeader(
                      title: 'Upgrades',
                      trailing: BalanceChip(
                        coins: model.coinBalance,
                        onTap: _openCoinStore,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        GameTokens.spaceSm,
                        GameTokens.space2xs,
                        GameTokens.spaceSm,
                        GameTokens.spaceXs + 10,
                      ),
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
                          ? _boostsBody(model, active)
                          : _researchBody(model),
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

  // -------------------------------------------------------------------------
  // Research
  // -------------------------------------------------------------------------

  Widget _researchBody(AppModel model) {
    return ListView(
      key: const PageStorageKey('research-all'),
      controller: _researchScroll,
      padding: const EdgeInsets.fromLTRB(
        GameTokens.spaceSm,
        0,
        GameTokens.spaceSm,
        GameTokens.spaceLg,
      ),
      children: [
        _researchHeader(model),
        for (final branch in _ResearchBranch.values) ...[
          _SectionHeader(branch.title),
          _RowGroup(
            children: [for (final item in branch.items) _research(model, item)],
          ),
        ],
      ],
    );
  }

  /// A compact progress marker for the permanent research trail.
  Widget _researchHeader(AppModel model) {
    final p = context.palette;
    final progress = model.progression;
    var earnedRanks = 0;
    var totalRanks = 0;
    var extraRanks = 0;
    Research? masteredItem;
    for (final item in Research.values) {
      final rank = progress.rank(item);
      final core = rank.clamp(0, item.coreLimit);
      earnedRanks += core;
      totalRanks += item.coreLimit;
      extraRanks += rank - core;
      if (rank == item.limit) masteredItem = item;
    }
    final mastery = earnedRanks == totalRanks;
    if (mastery) {
      earnedRanks = extraRanks;
      totalRanks = Research.values.fold(
        0,
        (sum, r) => sum + r.limit - r.coreLimit,
      );
    }
    final shareItem = masteredItem;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GameTokens.space2xs,
        vertical: GameTokens.spaceXs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              label:
                  '$earnedRanks of $totalRanks ${mastery ? "mastery" : "core"} research ranks completed',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mastery ? 'Mastery ranks' : 'Core research',
                              style: GameText.heading(p),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '$earnedRanks / $totalRanks',
                        style: GameText.numeric(GameText.label(p)),
                      ),
                    ],
                  ),
                  const SizedBox(height: GameTokens.spaceXs),
                  GameBar(
                    value: totalRanks == 0 ? 0 : earnedRanks / totalRanks,
                    height: 4,
                  ),
                ],
              ),
            ),
          ),
          if (shareItem != null)
            IconButton(
              icon: PathIcon(PathGlyph.share, color: p.mutedInk),
              tooltip: 'Share ${shareItem.title} milestone',
              onPressed: () => const ShareDestinationService().open(
                ShareResult.research(shareItem.title, shareItem.limit),
                ShareDestination.android,
              ),
            ),
        ],
      ),
    );
  }

  /// Keeps a second tap from buying a rank while the first is saving.
  var _researchLocked = false;

  Future<void> _buyResearch(AppModel model, Research item, int price) async {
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
    try {
      final bought = await model.research(item);
      if (mounted && bought) {
        _feedback(
          rank >= item.coreLimit
              ? '${item.title} reached mastery ${rank + 1 - item.coreLimit}'
              : '${item.title} reached rank ${rank + 1}',
        );
      }
    } finally {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _researchLocked = false,
      );
    }
  }

  Widget _research(AppModel model, Research item) {
    final p = context.palette;
    final progress = model.progression;
    final rank = progress.rank(item);
    final mastered = rank >= item.limit;
    final left = mastered ? 0 : model.researchClearsLeft(item);
    final unlocked = progress.unlocked(item) && left == 0;
    final prerequisite = item.prerequisite;
    final price = mastered ? 0 : item.price(rank);
    final Widget? trailing = mastered
        ? const _StatusBadge('Max rank')
        : unlocked
        ? GameButton(
            label: '',
            compact: true,
            expand: false,
            variant: GameButtonVariant.purchase,
            price: price,
            affordable: model.coinBalance >= price,
            semanticLabel: 'Upgrade ${item.title}, $price coins',
            onPressed: model.storageError
                ? null
                : () => _buyResearch(model, item, price),
          )
        : null;
    final titleStyle = GameText.heading(p)
        .copyWith(color: unlocked ? p.ink : p.mutedInk);
    final art = SizedBox.square(
      dimension: 44,
      child: SemanticAssetImage(semanticAssetForResearch(item), size: 44),
    );
    final largeText = _largeText(context);
    return Padding(
      key: ValueKey('research-${item.name}'),
      padding: const EdgeInsets.symmetric(
        horizontal: GameTokens.spaceSm,
        vertical: GameTokens.spaceXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (largeText) ...[
            Row(
              children: [
                unlocked ? art : Opacity(opacity: .55, child: art),
                const SizedBox(width: GameTokens.spaceSm),
                Expanded(child: _researchCopy(item, titleStyle, p)),
              ],
            ),
            if (trailing != null) ...[
              const SizedBox(height: GameTokens.spaceXs),
              Align(alignment: Alignment.centerLeft, child: trailing),
            ],
          ] else
            Row(
              children: [
                unlocked ? art : Opacity(opacity: .55, child: art),
                const SizedBox(width: GameTokens.spaceSm),
                Expanded(child: _researchCopy(item, titleStyle, p)),
                if (trailing != null) ...[
                  const SizedBox(width: GameTokens.spaceXs),
                  trailing,
                ],
              ],
            ),
          const SizedBox(height: GameTokens.space2xs),
          if (!unlocked && prerequisite != null)
            _lockedLine(progress, prerequisite),
          if (left > 0)
            Text(
              item == Research.fortune
                  ? 'Next rank in $left more Daily ${left == 1 ? "clear" : "clears"}'
                  : 'Next rank at level ${item.requiredClears(rank) + 1}',
              style: GameText.caption(p),
            ),
          _rankLine(item, rank),
        ],
      ),
    );
  }

  Widget _researchCopy(Research item, TextStyle titleStyle, BoardPalette p) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
          Text(
            _researchBenefit(item),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GameText.caption(p),
          ),
        ],
      );

  /// "Requires Boost Efficiency · Rank 3" with the real progress towards it.
  Widget _lockedLine(Progression progress, Research prerequisite) {
    final p = context.palette;
    final have = progress.rank(prerequisite).clamp(0, _unlockRank);
    return Semantics(
      label:
          'Locked. Requires ${prerequisite.title}, rank $_unlockRank. '
          'Currently rank $have',
      excludeSemantics: true,
      child: Row(
        children: [
          PathIcon(PathGlyph.lock, size: 14, color: p.mutedInk),
          const SizedBox(width: GameTokens.space2xs),
          Expanded(
            child: Text(
              'Requires ${prerequisite.title} · Rank $_unlockRank',
              style: GameText.caption(p),
            ),
          ),
          Text(
            '$have/$_unlockRank',
            style: GameText.numeric(GameText.caption(p)),
          ),
        ],
      ),
    );
  }

  /// Shows current and next cumulative benefits from the Research model.
  Widget _rankLine(Research item, int rank) {
    final p = context.palette;
    final mastered = rank >= item.limit;
    final current = _formatEffect(item, item.effectAt(rank));
    final next = mastered ? null : _formatEffect(item, item.effectAt(rank + 1));
    final extra = rank >= item.coreLimit && item.limit > item.coreLimit;
    final progress = extra ? rank - item.coreLimit : rank;
    final setProgress = mastered
        ? Research.masterySet
        : progress % Research.masterySet;
    final goal = extra ? item.limit - item.coreLimit : item.coreLimit;
    final rankText = Text(
      extra ? 'Mastery $progress' : 'Rank $progress / $goal',
      style: GameText.numeric(GameText.caption(p)),
    );
    final bar = SegmentIndicator(
      filled: extra ? setProgress : progress,
      total: extra ? Research.masterySet : goal,
      semanticLabel: 'Rank $rank of ${item.limit}',
    );
    final note = extra && !mastered
        ? setProgress == Research.masterySet - 1
              ? 'Double increase on the next rank'
              : 'Double increase at mastery ${progress - setProgress + Research.masterySet}'
        : '';
    return Semantics(
      container: true,
      label:
          '${extra ? "Mastery" : "Rank"} $progress of $goal. Current: $current. $note'
          '${next == null ? ' Maximum rank.' : ' Next: $next.'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              rankText,
              const SizedBox(width: GameTokens.spaceSm),
              Expanded(child: bar),
            ],
          ),
          if (note.isNotEmpty) Text(note, style: GameText.caption(p)),
          const SizedBox(height: GameTokens.space2xs),
          Wrap(
            spacing: GameTokens.spaceSm,
            runSpacing: GameTokens.space2xs,
            children: [
              Text(current, style: GameText.numeric(GameText.caption(p))),
              if (next != null)
                Text(
                  '→ $next',
                  style: GameText.numeric(
                    GameText.caption(p).copyWith(color: p.route),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Boosts
  // -------------------------------------------------------------------------

  Widget _boostsBody(AppModel model, List<Boost> active) {
    Widget buildList(BuildContext context) {
      final progress = model.progression;
      final currentNow = model.progressionTime;
      final currentActive = [
        for (final boost in Boost.values)
          if (progress.remaining(boost, currentNow) > 0) boost,
      ];
      final adsEnabled = context.watch<AdService>().enabled;

      return ListView(
        key: const PageStorageKey('boosts-list'),
        controller: _boostsScroll,
        padding: const EdgeInsets.fromLTRB(
          GameTokens.spaceSm,
          GameTokens.space2xs,
          GameTokens.spaceSm,
          GameTokens.spaceLg,
        ),
        children: [
          for (final boost in currentActive)
            _activeBoostCard(model, boost, currentNow),
          const _SectionHeader('Boost inventory'),
          if (currentActive.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: GameTokens.spaceXs),
              child: Text(
                'Wait for the active boost to end before starting another',
                style: GameText.caption(context.palette),
              ),
            ),
          _RowGroup(
            children: [
              for (final boost in Boost.values)
                _boostManagementRow(
                  model,
                  boost,
                  currentNow,
                  adsEnabled: adsEnabled,
                ),
            ],
          ),
        ],
      );
    }

    // The ticker rebuilds once a second so the countdown follows the model's
    // own clock; it is only mounted while a boost is running.
    if (active.isEmpty) return buildList(context);
    return _ActiveBoostTicker(builder: buildList);
  }

  /// Effective duration: it includes the research bonus.
  String _boostDuration(Progression progress, Boost boost) =>
      _compactDuration(progress.boostDurationMs(boost));

  Widget _boostArtworkBadge(Boost boost, {required double size}) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: boost.multiplier >= 3
            ? Color.lerp(p.quiet, p.accent, .16)
            : p.quiet,
        borderRadius: BorderRadius.circular(GameTokens.smallRadius),
        border: Border.all(
          color: boost.multiplier >= 3
              ? p.accent.withValues(alpha: .5)
              : p.cardEdge,
        ),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SemanticAssetImage(
            semanticAssetForBoost(boost),
            size: size - 12,
          ),
        ),
      ),
    );
  }

  Widget _boostMultiplier(Boost boost, {double size = 28}) {
    final p = context.palette;
    final style = GameText.display(
      p,
    ).copyWith(fontSize: size, color: boost.multiplier >= 3 ? p.route : p.ink);
    return Text('${boost.multiplier}×', style: GameText.numeric(style));
  }

  /// The running boost: art, name, the large multiplier, the time left read
  /// from the model's own clock, a countdown bar and an Active status.
  Widget _activeBoostCard(AppModel model, Boost boost, int now) {
    final p = context.palette;
    final progress = model.progression;
    final remaining = progress.remaining(boost, now);
    final total = progress.boostDurationMs(boost);
    final timeStyle = GameText.label(p).copyWith(color: p.route);
    return Padding(
      padding: const EdgeInsets.only(bottom: GameTokens.spaceSm),
      child: GameCard(
        key: ValueKey('boost-active-${boost.name}'),
        selected: true,
        padding: const EdgeInsets.all(GameTokens.spaceSm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _boostArtworkBadge(boost, size: 56),
                const SizedBox(width: GameTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              boost.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GameText.heading(p),
                            ),
                          ),
                          const SizedBox(width: GameTokens.spaceXs),
                          const _StatusBadge('Active', filled: true),
                        ],
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          _boostMultiplier(boost, size: 34),
                          const SizedBox(width: GameTokens.spaceXs),
                          Flexible(
                            child: Text(
                              '${_duration(remaining)} left',
                              style: GameText.numeric(timeStyle),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: GameTokens.spaceSm),
            GameBar(
              value: total <= 0 ? 0 : (remaining / total).clamp(0.0, 1.0),
              height: 6,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: ValueKey('boost-cancel-${boost.name}'),
                tooltip: 'Stop ${boost.title}',
                visualDensity: VisualDensity.compact,
                icon: PathIcon(PathGlyph.close, color: p.mutedInk),
                onPressed: () => _confirmStopBoost(model, boost),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmStopBoost(AppModel model, Boost boost) async {
    final confirmed = await showStandardDialog(
      context,
      title: 'Stop ${boost.title}?',
      body:
          'Your active ${boost.multiplier}× boost will end immediately. Any remaining time will be lost.',
      confirmLabel: 'Stop boost',
      cancelLabel: 'Keep boost',
    );
    if (confirmed && mounted) await model.stopBoost(boost);
  }

  /// One management listing per boost type, with inventory and shop actions
  /// kept together even when the type is already owned or active.
  Widget _boostManagementRow(
    AppModel model,
    Boost boost,
    int now, {
    required bool adsEnabled,
  }) {
    final p = context.palette;
    final progress = model.progression;
    final quantity = progress.inventory[boost.name] ?? 0;
    final canActivate = progress.canActivate(boost, now);
    final active = progress.remaining(boost, now) > 0;
    final duration = _boostDuration(progress, boost);
    final price = progress.discount(boost.price);
    final hasVideo = boost == Boost.doubleTen || boost == Boost.tripleFifteen;
    final videoNote = hasVideo
        ? _boostVideoNote(model, boost, adsEnabled)
        : null;
    return Padding(
      key: ValueKey('boost-management-${boost.name}'),
      padding: const EdgeInsets.all(GameTokens.spaceSm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _boostArtworkBadge(boost, size: 60),
              const SizedBox(width: GameTokens.spaceSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(boost.title, style: GameText.heading(p)),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: GameTokens.space2xs),
                      child: Wrap(
                        spacing: GameTokens.spaceMd,
                        runSpacing: GameTokens.space2xs,
                        children: [
                          _BoostStat(
                            label: 'Multiplier',
                            value: '${boost.multiplier}×',
                            prominent: true,
                          ),
                          _BoostStat(label: 'Duration', value: duration),
                          _BoostStat(label: 'In reserve', value: '$quantity'),
                        ],
                      ),
                    ),
                    if (boost == Boost.tripleFifteen && adsEnabled)
                      Padding(
                        padding: const EdgeInsets.only(top: GameTokens.spaceXs),
                        child: _powerSurgeUnlock(model),
                      ),
                    if (videoNote != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: GameTokens.space2xs,
                        ),
                        child: Text(videoNote, style: GameText.caption(p)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: GameTokens.spaceSm),
          Wrap(
            spacing: GameTokens.spaceXs,
            runSpacing: GameTokens.spaceXs,
            children: [
              if (quantity > 0 && !active)
                GameButton(
                  label: 'Activate',
                  compact: true,
                  expand: false,
                  variant: GameButtonVariant.primary,
                  semanticLabel: canActivate
                      ? 'Activate ${boost.title}'
                      : 'Activate ${boost.title}. Another boost is active',
                  onPressed: !model.storageError && canActivate
                      ? () => _activateBoost(model, boost)
                      : null,
                ),
              _boostPurchaseAction(model, boost, price),
              if (adsEnabled && hasVideo) _boostVideoAction(model, boost),
            ],
          ),
        ],
      ),
    );
  }

  /// The Power Surge video prerequisite: the day's coin videos. It reads
  /// `0/4` and is drawn as four steps. A paid purchase never depends on it.
  Widget _powerSurgeUnlock(AppModel model) {
    final p = context.palette;
    final needed = economy.coinAdMilestone;
    final done = model.adsToday.clamp(0, needed);
    return Semantics(
      label: 'Power Surge video: $done of $needed coin videos today',
      child: Text(
        'Free video · $done/$needed coin videos',
        style: GameText.numeric(GameText.caption(p)),
      ),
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
    }
    return null;
  }

  /// Keeps a second tap from buying the boost while the first is saving.
  var _boostBuyLocked = false;

  Future<void> _activateBoost(AppModel model, Boost boost) async {
    if (!await model.activateBoost(boost) || !mounted) return;
    // The active card is inserted above the inventory. Bring it into view so
    // the player sees the activation and countdown immediately.
    if (_boostsScroll.hasClients) {
      _boostsScroll.jumpTo(0);
    }
  }

  Future<void> _buyBoost(AppModel model, Boost boost, int price) async {
    if (_boostBuyLocked) return;
    if (model.coinBalance < price) {
      showInsufficientCoins(
        context,
        itemName: boost.title,
        requiredCoins: price,
        currentBalance: model.coinBalance,
      );
      return;
    }
    _boostBuyLocked = true;
    try {
      await model.buyBoost(boost);
    } finally {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _boostBuyLocked = false,
      );
    }
  }

  Widget _boostPurchaseAction(AppModel model, Boost boost, int price) {
    final p = context.palette;
    final affordable = model.coinBalance >= price;
    final enabled = !model.storageError;
    final ink = enabled && affordable ? p.ink : p.mutedInk;
    return Semantics(
      key: ValueKey('boost-buy-${boost.name}'),
      button: true,
      enabled: enabled,
      label: 'Buy ${boost.title} for $price coins',
      excludeSemantics: true,
      onTap: enabled ? () => _buyBoost(model, boost, price) : null,
      child: Material(
        color: p.quiet,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GameTokens.pillRadius),
          side: BorderSide(color: p.cardEdge),
        ),
        child: InkWell(
          onTap: enabled ? () => _buyBoost(model, boost, price) : null,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GameTokens.minTouch),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GameTokens.spaceSm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Buy',
                    style: GameText.label(p)
                        .copyWith(color: ink, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(width: GameTokens.spaceXs),
                  Opacity(
                    opacity: affordable ? 1 : .55,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CoinMark(size: 16),
                        const SizedBox(width: GameTokens.space2xs),
                        Text(
                          '$price',
                          style: GameText.numeric(
                            GameText.label(
                              p,
                            ).copyWith(color: ink, fontWeight: FontWeight.w800),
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

  Widget _boostVideoAction(AppModel model, Boost boost) {
    // Quick Charge videos are unlimited. Power Surge needs the day's coin
    // videos first and then allows one video a day.
    final used = boost == Boost.tripleFifteen && model.boostAdsToday(boost) > 0;
    final milestoneLocked =
        boost == Boost.tripleFifteen &&
        model.adsToday < economy.coinAdMilestone;
    return GameButton(
      label: used ? 'Daily limit' : 'Watch ad',
      compact: true,
      expand: false,
      variant: GameButtonVariant.tertiary,
      icon: used ? null : PathGlyph.play,
      semanticLabel: used
          ? 'Daily video limit reached for ${boost.title}'
          : milestoneLocked
          ? 'Watch ${economy.coinAdMilestone} coin videos today to unlock a '
                'video for ${boost.title}'
          : 'Watch a video for one ${boost.title}',
      onPressed: model.canEarnBoostAd(boost)
          ? () async {
              final ads = context.read<AdService>();
              bool current() =>
                  mounted && ModalRoute.isCurrentOf(context) == true;
              if (!ads.readyFor(RewardPlacement.boost)) {
                await ads.prepareRewardVideo(
                  RewardPlacement.boost,
                  canPresent: current,
                );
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

/// A sentence-case section title.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GameTokens.space2xs,
        GameTokens.spaceSm,
        GameTokens.space2xs,
        GameTokens.spaceXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: GameText.heading(p)),
          ),
        ],
      ),
    );
  }
}

/// Rows on one flat surface, separated by hairlines.
class _RowGroup extends StatelessWidget {
  const _RowGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GameTokens.cardRadius),
        side: BorderSide(color: p.cardEdge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: p.cardEdge),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// A small pill in the route colour: filled for a live state ("Active"),
/// outlined for a settled one ("Max rank").
class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.label, {this.filled = false});

  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = GameText.caption(p).copyWith(
      color: filled ? p.onRoute : p.route,
      fontWeight: FontWeight.w800,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? p.route : null,
        borderRadius: BorderRadius.circular(GameTokens.pillRadius),
        border: Border.all(color: p.route),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GameTokens.spaceSm,
          vertical: GameTokens.space2xs,
        ),
        child: Text(label, maxLines: 1, style: style),
      ),
    );
  }
}

class _BoostStat extends StatelessWidget {
  const _BoostStat({
    required this.label,
    required this.value,
    this.prominent = false,
  });

  final String label;
  final String value;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GameText.caption(p)),
        Text(
          value,
          style: GameText.numeric(
            (prominent ? GameText.heading(p) : GameText.label(p)).copyWith(
              color: prominent ? p.route : p.ink,
            ),
          ),
        ),
      ],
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
