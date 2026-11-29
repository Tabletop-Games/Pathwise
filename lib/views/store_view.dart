import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../logic/billing_service.dart';
import '../logic/social_sharing.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/user_preferences.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import 'components/economy_navigation.dart';
import 'components/puzzle_board.dart';
import 'components/tip_art.dart';
import 'share_view.dart';

enum StoreSection {
  themes,
  tips,
  coins,
  premium,
  upgrades,
  coinPacks,
  earnCoins,
}

/// Coin packs in display order. Art comes from `semanticAssetForCoinPack`.
const coinPackOrder = <String>[
  'pathwise_coins_500',
  'pathwise_coins_1250',
  'pathwise_coins_3000',
  'pathwise_coins_7500',
  'pathwise_coins_18000',
];

class StoreView extends StatefulWidget {
  const StoreView({super.key, this.section, this.coinShortfall = 0});
  final StoreSection? section;
  final int coinShortfall;
  @override
  State<StoreView> createState() => _StoreViewState();
}

class _StoreViewState extends State<StoreView> {
  late int _category;
  bool _busy = false;
  bool _watching = false;
  late final List<ScrollController> _tabScrolls = List.generate(
    4,
    (_) => ScrollController(),
  );

  @override
  void initState() {
    super.initState();
    _category = switch (widget.section) {
      StoreSection.themes => 0,
      StoreSection.tips => 1,
      StoreSection.coins ||
      StoreSection.coinPacks ||
      StoreSection.earnCoins => 2,
      StoreSection.upgrades || StoreSection.premium => 3,
      null => context.read<AppModel>().lastStoreCategory,
    };
    context.read<AppModel>().lastStoreCategory = _category;
  }

  @override
  void dispose() {
    for (final controller in _tabScrolls) {
      controller.dispose();
    }
    super.dispose();
  }

  void _selectCategory(int value) {
    context.read<AppModel>().lastStoreCategory = value;
    if (value == _category) {
      final controller = _tabScrolls[value];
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
    setState(() => _category = value);
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final billing = context.watch<BillingService>();
    final ads = context.watch<AdService>();
    final palette = BoardPalette.palettes[model.theme]!;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(palette),
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 56,
          titleSpacing: 0,
          title: const Text(
            'Store',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
          ),
          actions: [
            BalanceChip(
              coins: model.coinBalance,
              onTap: () => _selectCategory(2),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: AtmosphericBackdrop(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                      child: GameSegmented<int>(
                        selected: _category,
                        onChanged: _selectCategory,
                        segments: const [
                          (value: 0, label: 'Themes'),
                          (value: 1, label: 'Path tips'),
                          (value: 2, label: 'Coins'),
                          (value: 3, label: 'Premium'),
                        ],
                      ),
                    ),
                    Expanded(
                      child: IndexedStack(
                        index: _category,
                        children: [
                          _themesGrid(model),
                          _tipsGrid(model, palette),
                          _coinsTab(model, billing, ads, palette),
                          _upgradesTab(model, billing, palette),
                        ],
                      ),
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

  // ---- Themes ---------------------------------------------------------------

  /// Two columns on phones, three on wide screens. Cards stay a fixed height
  /// per width so the grid never reflows when ownership changes.
  int _columns(double width) => width >= 560 ? 3 : 2;

  double _cardExtent(BuildContext context, double width, int columns) {
    final cell = (width - 24 - (columns - 1) * 8) / columns;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return cell * .82 + 124 + ((scale - 1).clamp(0.0, 1.2) * 90);
  }

  Widget _themesGrid(AppModel model) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = _columns(constraints.maxWidth);
      final themes = List<PathwiseTheme>.of(PathwiseTheme.values)
        ..sort((a, b) {
          final byPrice = economy
              .themePrice(a)
              .compareTo(economy.themePrice(b));
          if (byPrice != 0) return byPrice;
          final aOwned = model.ownsTheme(a) ? 0 : 1;
          final bOwned = model.ownsTheme(b) ? 0 : 1;
          final byOwned = aOwned.compareTo(bOwned);
          if (byOwned != 0) return byOwned;
          return a.label.compareTo(b.label);
        });
      return GridView.builder(
        key: const PageStorageKey('store-themes'),
        controller: _tabScrolls[0],
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: themes.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          mainAxisExtent: _cardExtent(context, constraints.maxWidth, columns),
        ),
        itemBuilder: (context, index) {
          final theme = themes[index];
          final candidate = BoardPalette.palettes[theme]!;
          final owned = model.ownsTheme(theme);
          final equipped = model.theme == theme;
          return GameCard(
            key: ValueKey('theme-card-${theme.name}'),
            selected: equipped,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Preview ${theme.label}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _themePreview(model, theme),
                      child: _thumb(candidate, model.equippedTip),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  theme.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GameText.label(context.palette).copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                _cosmeticAction(
                  equipped: equipped,
                  owned: owned,
                  price: economy.themePrice(theme),
                  balance: model.coinBalance,
                  name: theme.label,
                  compact: _cellWidth(constraints.maxWidth, columns) < 190,
                  onApply: () => model.setTheme(theme),
                  onBuy: () => _buyTheme(model, theme),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  double _cellWidth(double width, int columns) =>
      (width - 24 - (columns - 1) * 8) / columns;

  /// Board-only thumbnail. It shows the candidate theme's real Level 1 board
  /// and no invented controls.
  Widget _thumb(BoardPalette candidate, PathTip tip) => DecoratedBox(
    decoration: BoxDecoration(
      color: candidate.canvas,
      borderRadius: BorderRadius.circular(GameTokens.smallRadius),
    ),
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: Center(
        child: LevelOneBoardPreview(palette: candidate, tip: tip),
      ),
    ),
  );

  /// One action per card. Locked items say "Buy & equip" with the price
  /// because buying equips immediately; narrow cards drop to "Buy" so the
  /// price always fits. Owned items say Apply, the active one says Equipped.
  Widget _cosmeticAction({
    required bool equipped,
    required bool owned,
    required int price,
    required int balance,
    required String name,
    required VoidCallback onApply,
    required VoidCallback? onBuy,
    bool compact = false,
  }) {
    if (equipped) {
      return GameButton(
        label: 'Equipped',
        icon: Icons.check_rounded,
        variant: GameButtonVariant.secondary,
        onPressed: null,
        semanticLabel: '$name equipped',
      );
    }
    if (owned) {
      return GameButton(
        label: 'Apply',
        variant: GameButtonVariant.secondary,
        onPressed: _busy ? null : onApply,
        semanticLabel: 'Apply $name',
      );
    }
    return GameButton(
      label: compact ? 'Buy' : 'Buy & equip',
      variant: GameButtonVariant.purchase,
      price: price,
      affordable: balance >= price,
      onPressed: _busy ? null : onBuy,
      semanticLabel: 'Buy and equip $name for $price coins',
    );
  }

  // ---- Path tips ------------------------------------------------------------

  Widget _tipsGrid(AppModel model, BoardPalette palette) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = _columns(constraints.maxWidth);
      return GridView.builder(
        key: const PageStorageKey('store-tips'),
        controller: _tabScrolls[1],
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: PathTip.values.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          mainAxisExtent:
              _cardExtent(context, constraints.maxWidth, columns) + 14,
        ),
        itemBuilder: (context, index) {
          final tip = PathTip.values[index];
          final equipped = model.equippedTip == tip;
          return GameCard(
            key: ValueKey('tip-card-${tip.name}'),
            selected: equipped,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Preview ${tip.label}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _tipPreview(model, tip),
                      child: _tipBox(tip, palette),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tip.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GameText.label(palette).copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  economy.tipRarity(tip),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GameText.caption(palette),
                ),
                const SizedBox(height: 6),
                _cosmeticAction(
                  equipped: equipped,
                  owned: model.ownsTip(tip),
                  price: tip.price,
                  balance: model.coinBalance,
                  name: tip.label,
                  compact: _cellWidth(constraints.maxWidth, columns) < 190,
                  onApply: () => _equipTip(model, tip),
                  onBuy: () => _buyTip(model, tip),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  /// Square artwork well shared by every tip so all 19 read at one size.
  Widget _tipBox(PathTip tip, BoardPalette palette, {double? size}) {
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: palette.quiet,
        borderRadius: BorderRadius.circular(GameTokens.smallRadius),
        border: Border.all(color: palette.cardEdge),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Center(child: TipArtwork(tip: tip, palette: palette)),
      ),
    );
    if (size != null) return SizedBox.square(dimension: size, child: box);
    return Center(child: AspectRatio(aspectRatio: 1, child: box));
  }

  // ---- Coins ----------------------------------------------------------------

  Widget _coinsTab(
    AppModel model,
    BillingService billing,
    AdService ads,
    BoardPalette palette,
  ) {
    final recommended = recommendedCoinPack(widget.coinShortfall);
    return ListView(
      key: const PageStorageKey('store-coins'),
      controller: _tabScrolls[2],
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        if (widget.coinShortfall > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _ShortfallBanner(shortfall: widget.coinShortfall),
          ),
        _freeCoinsCard(model, ads, palette),
        const SizedBox(height: 14),
        const _SectionLabel('Coin packs'),
        const SizedBox(height: 8),
        _BillingStatus(billing: billing),
        _packGrid(model, billing, recommended),
        _BillingStatus(billing: billing, messageOnly: true),
      ],
    );
  }

  Widget _freeCoinsCard(AppModel model, AdService ads, BoardPalette palette) {
    final canEarn = model.canEarnAdBonus;
    final milestone = economy.coinAdMilestone;
    final perDay = economy.rewardedAdsPerDay;
    final watched = model.adsToday;
    final bonus = model.nextCoinVideoEarnsMilestone;
    final reward =
        economy.rewardedAdCoins + (bonus ? economy.coinAdMilestoneBonus : 0);
    final claimed = model.coinMilestoneClaimed;
    final highContrast = _isSignalPalette(palette);
    final allClaimed = watched >= perDay;
    // The reason a video cannot start, in the order a player can act on it.
    final String? reason;
    if (!ads.enabled) {
      reason = 'Reward videos are unavailable on this build.';
    } else if (model.storageError) {
      reason = 'Rewards are paused because saving is unavailable.';
    } else if (allClaimed) {
      reason = 'All $perDay rewards are claimed. New rewards arrive tomorrow.';
    } else if (!canEarn) {
      reason = 'Rewards are unavailable right now. Try again later.';
    } else if (!ads.videoReady && !_watching) {
      reason = 'The video loads when you tap Load video.';
    } else {
      reason = null;
    }
    final Widget button;
    if (!ads.enabled || !canEarn) {
      button = GameButton(
        label: allClaimed ? 'Back tomorrow' : 'Unavailable',
        variant: GameButtonVariant.secondary,
        onPressed: null,
      );
    } else if (ads.videoReady) {
      button = GameButton(
        label: 'Watch video',
        variant: GameButtonVariant.rewarded,
        loading: _watching,
        onPressed: _watching ? null : () => _watchCoinVideo(model, ads),
        semanticLabel: 'Watch a video for $reward coins',
      );
    } else {
      button = GameButton(
        label: 'Load video',
        variant: GameButtonVariant.secondary,
        loading: _watching,
        onPressed: _watching ? null : () => _prepareVideo(ads),
      );
    }
    return _accentHighlightCard(
      palette: palette,
      highlight: true,
      child: GameCard(
        key: const ValueKey('free-coins'),
        padding: const EdgeInsets.all(16),
        color: highContrast
            ? palette.cardTop
            : Color.lerp(
                palette.card,
                palette.accent,
                palette.dark ? .12 : .16,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionLabel('Free coins'),
            const SizedBox(height: 12),
            Row(
              children: [
                SemanticAssetImage(
                  bonus
                      ? SemanticAsset.coinPackSilver
                      : SemanticAsset.coinPackBronze,
                  size: 72,
                  fallback: const CoinMark(size: 48),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RewardAmount(reward, size: 38),
                      const SizedBox(height: 4),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          '$watched of $perDay rewards claimed today',
                          style: GameText.numeric(
                            TextStyle(
                              color: palette.ink,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                      if (bonus) ...[
                        const SizedBox(height: 4),
                        Semantics(
                          label:
                              '${economy.rewardedAdCoins} reward plus ${economy.coinAdMilestoneBonus} bonus',
                          excludeSemantics: true,
                          child: Row(
                            children: [
                              const SemanticAssetImage(
                                SemanticAsset.mysteryDiscovery,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '${economy.rewardedAdCoins} + ${economy.coinAdMilestoneBonus} bonus',
                                  style: TextStyle(
                                    color: palette.mutedInk,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: ProgressPips(
                done: claimed ? milestone : watched.clamp(0, milestone - 1),
                total: milestone,
                finalReward: !claimed,
                semanticLabel: claimed
                    ? 'Bonus claimed'
                    : '$watched of $milestone videos for a ${economy.coinAdMilestoneBonus} coin bonus',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              claimed
                  ? 'Today\u2019s ${economy.coinAdMilestoneBonus} coin bonus is claimed.'
                  : 'The $milestone${_ordinalSuffix(milestone)} video today adds a ${economy.coinAdMilestoneBonus} coin bonus.',
              style: TextStyle(color: palette.mutedInk, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            button,
            if (reason != null) ...[
              const SizedBox(height: 8),
              Text(
                reason,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.mutedInk, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _prepareVideo(AdService ads) async {
    setState(() => _watching = true);
    try {
      await ads.prepare(
        canPresent: () => mounted && ModalRoute.isCurrentOf(context) == true,
      );
    } finally {
      if (mounted) setState(() => _watching = false);
    }
  }

  Future<void> _watchCoinVideo(AppModel model, AdService ads) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _watching = true);
    try {
      await ads.watchVideo(
        (id) async {
          final milestone = model.nextCoinVideoEarnsMilestone;
          final saved = await model.grantAdBonus(id);
          if (saved && messenger.mounted) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  milestone
                      ? '+${economy.rewardedAdCoins + economy.coinAdMilestoneBonus}'
                      : '+${economy.rewardedAdCoins}',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
          return saved;
        },
        canPresent: () =>
            mounted &&
            ModalRoute.isCurrentOf(context) == true &&
            model.canEarnAdBonus,
      );
    } finally {
      if (mounted) setState(() => _watching = false);
    }
  }

  Widget _packGrid(
    AppModel model,
    BillingService billing,
    String? recommended,
  ) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: coinPackOrder.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        mainAxisExtent:
            184.0 +
            ((MediaQuery.textScalerOf(context).scale(1) - 1).clamp(0.0, 1.2) *
                100),
      ),
      itemBuilder: (context, index) {
        final id = coinPackOrder[index];
        final entry = storeProducts[id]!;
        final tier = entry.label.split(' · ').first;
        return _PackCard(
          key: ValueKey('pack-$id'),
          tier: tier,
          coins: entry.coins,
          asset: semanticAssetForCoinPack(id),
          artSize: 44.0 + index * 8,
          product: billing.products.where((p) => p.id == id).firstOrNull,
          highlight: id == recommended,
          enabled: billing.enabled && !billing.buying && !model.storageError,
          onBuy: (product) => billing.buy(product),
        );
      },
    );
  }

  // ---- Premium --------------------------------------------------------------

  Widget _upgradesTab(
    AppModel model,
    BillingService billing,
    BoardPalette palette,
  ) {
    ProductDetails? details(String id) =>
        billing.products.where((p) => p.id == id).firstOrNull;
    final buyable = billing.enabled && !billing.buying && !model.storageError;
    return ListView(
      key: const PageStorageKey('store-upgrades'),
      controller: _tabScrolls[3],
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        _UpgradeCard(
          key: const ValueKey('upgrade-premium'),
          asset: SemanticAsset.premium,
          fallbackIcon: Icons.workspace_premium_rounded,
          title: 'Premium',
          featured: true,
          owned: model.premium,
          ownedLabel: 'Owned',
          product: details(premiumProduct),
          enabled: buyable,
          benefits: [
            'Every current and future theme',
            'No banner or exit ads',
            '${_formatCoins(economy.premiumBonus)} bonus coins, once',
            'Optional reward videos stay available',
          ],
          onBuy: billing.buy,
        ),
        const SizedBox(height: 10),
        _UpgradeCard(
          key: const ValueKey('upgrade-themes'),
          asset: SemanticAsset.themesForever,
          fallbackIcon: Icons.palette_outlined,
          title: 'Themes Forever',
          owned: model.hasThemePass,
          ownedLabel: model.premium ? 'In Premium' : 'Owned',
          product: details(themePassProduct),
          enabled: buyable,
          benefits: const [
            'Every current and future theme',
            'Path tips are not included',
          ],
          onBuy: billing.buy,
        ),
        const SizedBox(height: 10),
        _UpgradeCard(
          key: const ValueKey('upgrade-ads'),
          asset: SemanticAsset.removeAds,
          fallbackIcon: Icons.block_rounded,
          title: 'Remove Ads',
          owned: model.adFree,
          ownedLabel: model.premium ? 'In Premium' : 'Owned',
          product: details(removeAdsProduct),
          enabled: buyable,
          benefits: const [
            'No banner or exit ads',
            'Optional reward videos stay available',
          ],
          onBuy: billing.buy,
        ),
        const SizedBox(height: 14),
        _BillingStatus(billing: billing),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (billing.enabled) ...[
              GameButton(
                label: 'Restore purchases',
                variant: GameButtonVariant.tertiary,
                expand: false,
                onPressed: billing.buying ? null : billing.restore,
              ),
              GameButton(
                label: 'Refresh prices',
                variant: GameButtonVariant.tertiary,
                expand: false,
                onPressed: billing.buying ? null : billing.refreshCatalog,
              ),
            ],
            GameButton(
              label: 'Details',
              variant: GameButtonVariant.tertiary,
              expand: false,
              onPressed: _showTerms,
            ),
          ],
        ),
        _BillingStatus(billing: billing, messageOnly: true),
      ],
    );
  }

  /// Purchase terms stay one tap away. They are not repeated on every card.
  Future<void> _showTerms() => showGameDialog<void>(
    context,
    builder: (dialog) => GameDialog(
      title: 'Upgrade details',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in [
            'One-time purchases, not subscriptions.',
            'Remove Ads removes automatic ads and banners. Optional rewarded videos remain available.',
            'Themes Forever unlocks every current and future theme. It does not include tips.',
            'Premium includes Themes Forever and Remove Ads, plus a one-time ${economy.premiumBonus} coin bonus.',
            'Use Restore purchases to recover permanent upgrades on a new device.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                line,
                style: TextStyle(color: dialog.palette.ink, fontSize: 14),
              ),
            ),
        ],
      ),
      actions: [
        GameButton(
          label: 'Close',
          expand: false,
          onPressed: () => Navigator.pop(dialog),
        ),
      ],
    ),
  );

  // ---- Previews and purchases ----------------------------------------------

  Future<void> _themePreview(AppModel model, PathwiseTheme theme) async {
    final candidate = BoardPalette.palettes[theme]!;
    final owned = model.ownsTheme(theme);
    final price = economy.themePrice(theme);
    await showDialog<void>(
      context: context,
      builder: (dialog) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayFor(candidate),
        child: Theme(
          data: candidate.theme,
          child: Builder(
            builder: (ctx) => GameDialog(
              title: theme.label,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: candidate.canvas,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: LevelOneBoardPreview(
                        palette: candidate,
                        tip: model.equippedTip,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    model.theme == theme
                        ? 'Equipped now.'
                        : owned
                        ? 'You own this theme.'
                        : 'Costs $price coins. Buying equips it right away.',
                    textAlign: TextAlign.center,
                    style: GameText.body(ctx.palette),
                  ),
                  if (model.earnedTheme(theme) &&
                      economy.themePrice(theme) >= 4500)
                    ShareResultButton(
                      result: ShareResult.cosmetic(theme.label),
                      label: 'Share Theme Discovery',
                    ),
                ],
              ),
              actions: [
                GameButton(
                  label: 'Close',
                  variant: GameButtonVariant.tertiary,
                  expand: false,
                  onPressed: () => Navigator.pop(dialog),
                ),
                if (model.theme != theme)
                  if (owned)
                    GameButton(
                      label: 'Apply',
                      expand: false,
                      onPressed: () {
                        model.setTheme(theme);
                        Navigator.pop(dialog);
                      },
                    )
                  else
                    GameButton(
                      label: 'Buy & equip',
                      variant: GameButtonVariant.purchase,
                      price: price,
                      affordable: model.coinBalance >= price,
                      expand: false,
                      semanticLabel: 'Buy and equip ${theme.label} for $price coins',
                      onPressed: () {
                        Navigator.pop(dialog);
                        _buyTheme(model, theme);
                      },
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _tipPreview(AppModel model, PathTip tip) async {
    final palette = BoardPalette.palettes[model.theme]!;
    final owned = model.ownsTip(tip);
    await showDialog<void>(
      context: context,
      builder: (dialog) => GameDialog(
        title: tip.label,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _tipBox(tip, palette, size: 72),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        economy.tipRarity(tip),
                        style: GameText.heading(palette),
                      ),
                      Text(
                        model.equippedTip == tip
                            ? 'Equipped now.'
                            : owned
                            ? 'You own this tip.'
                            : 'Costs ${tip.price} coins. Buying equips it right away.',
                        style: GameText.body(palette),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 250,
              child: LevelOneBoardPreview(tip: tip, palette: palette),
            ),
          ],
        ),
        actions: [
          GameButton(
            label: 'Close',
            variant: GameButtonVariant.tertiary,
            expand: false,
            onPressed: () => Navigator.pop(dialog),
          ),
          if (model.equippedTip != tip)
            if (owned)
              GameButton(
                label: 'Apply',
                expand: false,
                onPressed: () {
                  Navigator.pop(dialog);
                  _equipTip(model, tip);
                },
              )
            else
              GameButton(
                label: 'Buy & equip',
                variant: GameButtonVariant.purchase,
                price: tip.price,
                affordable: model.coinBalance >= tip.price,
                expand: false,
                semanticLabel: 'Buy and equip ${tip.label} for ${tip.price} coins',
                onPressed: () {
                  Navigator.pop(dialog);
                  _buyTip(model, tip);
                },
              ),
        ],
      ),
    );
  }

  Future<bool> _confirmUnlock({
    required String name,
    required int price,
    required Widget art,
  }) async {
    final confirm = await showGameDialog<bool>(
      context,
      builder: (dialog) => GameDialog(
        art: art,
        title: name,
        actions: [
          GameButton(
            label: 'Not now',
            variant: GameButtonVariant.tertiary,
            expand: false,
            onPressed: () => Navigator.pop(dialog, false),
          ),
          GameButton(
            label: 'Buy & equip',
            variant: GameButtonVariant.purchase,
            price: price,
            expand: false,
            semanticLabel: 'Buy and equip $name for $price coins',
            onPressed: () => Navigator.pop(dialog, true),
          ),
        ],
      ),
    );
    return confirm == true && mounted;
  }

  Future<void> _buyTheme(AppModel model, PathwiseTheme theme) async {
    if (_busy) return;
    final price = economy.themePrice(theme);
    if (model.coinBalance < price) {
      await showInsufficientCoins(
        context,
        itemName: theme.label,
        requiredCoins: price,
        currentBalance: model.coinBalance,
      );
      return;
    }
    final candidate = BoardPalette.palettes[theme]!;
    final yes = await _confirmUnlock(
      name: theme.label,
      price: price,
      art: SizedBox(width: 96, child: _thumb(candidate, model.equippedTip)),
    );
    if (!yes) return;
    setState(() => _busy = true);
    final purchased = await model.unlockTheme(theme);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!purchased) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn’t save this purchase. Try again.'),
        ),
      );
    }
  }

  Future<void> _buyTip(AppModel model, PathTip tip) async {
    if (_busy) return;
    if (model.coinBalance < tip.price) {
      await showInsufficientCoins(
        context,
        itemName: tip.label,
        requiredCoins: tip.price,
        currentBalance: model.coinBalance,
      );
      return;
    }
    final palette = BoardPalette.palettes[model.theme]!;
    final yes = await _confirmUnlock(
      name: tip.label,
      price: tip.price,
      art: SizedBox(
        width: 96,
        child: TipArtwork(tip: tip, palette: palette),
      ),
    );
    if (!yes) return;
    setState(() => _busy = true);
    final result = await model.buyTip(tip);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn’t save this purchase. Try again.'),
        ),
      );
    }
  }

  Future<void> _equipTip(AppModel model, PathTip tip) async {
    setState(() => _busy = true);
    final result = await model.equipTip(tip);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t apply this tip. Try again.')),
      );
    }
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: TextStyle(
        color: context.palette.mutedInk,
        fontWeight: FontWeight.w800,
        fontSize: 13,
        letterSpacing: .4,
      ),
    ),
  );
}

/// The one place that explains why Google Play prices are missing, shared by
/// the Coins and Premium tabs. Prices are only ever the localized text Google
/// Play returns.
class _BillingStatus extends StatelessWidget {
  const _BillingStatus({
    required this.billing,
    this.messageOnly = false,
  });
  final BillingService billing;
  final bool messageOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final message = billing.message;
    if (messageOnly) {
      if (message == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: p.mutedInk, fontSize: 13),
          ),
        ),
      );
    }
    final String? text;
    var refresh = false;
    if (!billing.enabled) {
      text = 'Purchases are unavailable on this build.';
    } else if (billing.products.isEmpty) {
      text = 'Prices are loading.';
      refresh = true;
    } else {
      text = null;
    }
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: p.mutedInk, fontSize: 14),
          ),
          if (refresh)
            GameButton(
              label: 'Refresh',
              variant: GameButtonVariant.tertiary,
              expand: false,
              onPressed: billing.buying ? null : billing.refreshCatalog,
            ),
        ],
      ),
    );
  }
}

class _ShortfallBanner extends StatelessWidget {
  const _ShortfallBanner({required this.shortfall});
  final int shortfall;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: 'You need $shortfall more coins',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: p.quiet,
          borderRadius: BorderRadius.circular(GameTokens.cardRadius),
          border: Border.all(color: p.cardEdge),
        ),
        child: Row(
          children: [
            const CoinMark(size: 22),
            const SizedBox(width: 8),
            Text(
              '$shortfall short',
              style: TextStyle(
                color: p.ink,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _isSignalPalette(BoardPalette p) =>
    p == BoardPalette.palettes[PathwiseTheme.signal];

String _ordinalSuffix(int n) => switch (n % 100) {
  11 || 12 || 13 => 'th',
  _ => switch (n % 10) {
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  },
};

Widget _accentHighlightCard({
  required BoardPalette palette,
  required bool highlight,
  required Widget child,
}) {
  if (!highlight || !_isSignalPalette(palette)) return child;
  return DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(GameTokens.cardRadius),
      border: Border.all(color: palette.accent, width: 2),
    ),
    child: child,
  );
}

String _formatCoins(int amount) {
  final digits = amount.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.tier,
    required this.coins,
    required this.asset,
    required this.artSize,
    required this.product,
    required this.enabled,
    required this.onBuy,
    this.highlight = false,
    super.key,
  });

  final String tier;
  final int coins;
  final SemanticAsset asset;
  final double artSize;
  final ProductDetails? product;
  final bool highlight, enabled;
  final void Function(ProductDetails) onBuy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final details = product;
    return GameCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      selected: highlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SemanticAssetImage(
                  asset,
                  size: artSize,
                  fallback: CoinMark(size: artSize * .7),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            highlight ? '$tier \u00b7 Best fit' : tier,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GameText.caption(p),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CoinMark(size: 18),
              const SizedBox(width: 5),
              Text(
                _formatCoins(coins),
                style: GameText.numeric(
                  TextStyle(
                    color: p.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (details == null)
            const GameButton(
              label: 'Price unavailable',
              variant: GameButtonVariant.secondary,
              onPressed: null,
            )
          else
            GameButton(
              label: details.price,
              variant: enabled
                  ? GameButtonVariant.primary
                  : GameButtonVariant.secondary,
              onPressed: enabled ? () => onBuy(details) : null,
              semanticLabel: 'Buy $coins coins for ${details.price}',
            ),
        ],
      ),
    );
  }
}

class _UpgradeCard extends StatelessWidget {
  const _UpgradeCard({
    required this.asset,
    required this.fallbackIcon,
    required this.title,
    required this.owned,
    required this.ownedLabel,
    required this.product,
    required this.enabled,
    required this.benefits,
    required this.onBuy,
    this.featured = false,
    super.key,
  });

  final SemanticAsset asset;
  final IconData fallbackIcon;
  final String title, ownedLabel;
  final bool owned, enabled, featured;
  final ProductDetails? product;
  final List<String> benefits;
  final void Function(ProductDetails) onBuy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final details = product;
    final highContrast = _isSignalPalette(p);
    final Widget button;
    if (owned) {
      button = GameButton(
        label: ownedLabel,
        icon: Icons.check_rounded,
        variant: GameButtonVariant.secondary,
        onPressed: null,
        semanticLabel: '$title, $ownedLabel',
      );
    } else if (details == null) {
      button = const GameButton(
        label: 'Price unavailable',
        variant: GameButtonVariant.secondary,
        onPressed: null,
      );
    } else {
      button = GameButton(
        label: details.price,
        variant: enabled
            ? GameButtonVariant.primary
            : GameButtonVariant.secondary,
        onPressed: enabled ? () => onBuy(details) : null,
        semanticLabel: 'Buy $title for ${details.price}',
      );
    }
    return _accentHighlightCard(
      palette: p,
      highlight: featured,
      child: GameCard(
        padding: const EdgeInsets.all(14),
        selected: featured && !highContrast,
        color: featured
            ? (highContrast
                  ? p.cardTop
                  : Color.lerp(p.card, p.accent, p.dark ? .12 : .16))
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.quiet,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: SemanticAssetImage(
                      asset,
                      size: featured ? 56 : 48,
                      fallback: Icon(
                        fallbackIcon,
                        size: featured ? 40 : 34,
                        color: p.route,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: TextStyle(
                        color: p.ink,
                        fontWeight: FontWeight.w800,
                        fontSize: featured ? 21 : 18,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final benefit in benefits)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: p.route),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(benefit, style: GameText.body(p)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            button,
          ],
        ),
      ),
    );
  }
}

String? recommendedCoinPack(int shortfall) {
  if (shortfall <= 0) return null;
  final packs =
      storeProducts.entries
          .where((entry) => entry.value.coins >= shortfall)
          .toList()
        ..sort((a, b) => a.value.coins.compareTo(b.value.coins));
  return packs.isEmpty ? null : packs.first.key;
}
