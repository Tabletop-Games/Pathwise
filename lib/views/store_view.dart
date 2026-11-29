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
import '../model/entitlements.dart';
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

  // ---- Themes and path tips -------------------------------------------------

  /// A scrolling grid of [CosmeticGridCard]s. Columns follow the width and the
  /// text scale and the row height follows the text scale, so nothing clips.
  Widget _cosmeticGrid({
    required Key storageKey,
    required ScrollController controller,
    required int count,
    required Widget Function(int index) itemBuilder,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = cosmeticColumns(context, constraints.maxWidth);
      final cell = (constraints.maxWidth - 24 - (columns - 1) * 8) / columns;
      return GridView.builder(
        key: storageKey,
        controller: controller,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        itemCount: count,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          mainAxisExtent: cosmeticExtent(context, cell),
        ),
        itemBuilder: (context, index) => itemBuilder(index),
      );
    },
  );

  Widget _themesGrid(AppModel model) {
    final themes = List<PathwiseTheme>.of(PathwiseTheme.values)
      ..sort((a, b) {
        final byPrice = economy.themePrice(a).compareTo(economy.themePrice(b));
        if (byPrice != 0) return byPrice;
        final aOwned = model.ownsTheme(a) ? 0 : 1;
        final bOwned = model.ownsTheme(b) ? 0 : 1;
        final byOwned = aOwned.compareTo(bOwned);
        if (byOwned != 0) return byOwned;
        return a.label.compareTo(b.label);
      });
    return _cosmeticGrid(
      storageKey: const PageStorageKey('store-themes'),
      controller: _tabScrolls[0],
      count: themes.length,
      itemBuilder: (index) {
        final theme = themes[index];
        final owned = model.ownsTheme(theme);
        final price = economy.themePrice(theme);
        return CosmeticGridCard(
          key: ValueKey('theme-card-${theme.name}'),
          name: theme.label,
          preview: _thumb(BoardPalette.palettes[theme]!, model.equippedTip),
          status: model.theme == theme
              ? CosmeticStatus.equipped
              : owned
              ? CosmeticStatus.owned
              : CosmeticStatus.locked,
          price: price,
          affordable: model.coinBalance >= price,
          onPreview: () => _themePreview(model, theme),
          onAction: _busy
              ? null
              : owned
              ? () => model.setTheme(theme)
              : () => _buyTheme(model, theme),
        );
      },
    );
  }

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

  Widget _tipsGrid(AppModel model, BoardPalette palette) => _cosmeticGrid(
    storageKey: const PageStorageKey('store-tips'),
    controller: _tabScrolls[1],
    count: PathTip.values.length,
    itemBuilder: (index) {
      final tip = PathTip.values[index];
      final owned = model.ownsTip(tip);
      return CosmeticGridCard(
        key: ValueKey('tip-card-${tip.name}'),
        name: tip.label,
        preview: _tipBox(tip, palette),
        status: model.equippedTip == tip
            ? CosmeticStatus.equipped
            : owned
            ? CosmeticStatus.owned
            : CosmeticStatus.locked,
        price: tip.price,
        affordable: model.coinBalance >= tip.price,
        onPreview: () => _tipPreview(model, tip),
        onAction: _busy
            ? null
            : owned
            ? () => _equipTip(model, tip)
            : () => _buyTip(model, tip),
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
        compact: true,
        expand: false,
        variant: GameButtonVariant.secondary,
        onPressed: null,
      );
    } else if (ads.videoReady) {
      button = GameButton(
        label: 'Watch ad',
        compact: true,
        expand: false,
        variant: GameButtonVariant.rewarded,
        loading: _watching,
        onPressed: _watching ? null : () => _watchCoinVideo(model, ads),
        semanticLabel: 'Watch a video for $reward coins',
      );
    } else {
      button = GameButton(
        label: 'Load video',
        compact: true,
        expand: false,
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
        padding: const EdgeInsets.all(12),
        color: highContrast
            ? palette.cardTop
            : Color.lerp(
                palette.card,
                palette.accent,
                palette.dark ? .12 : .16,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SemanticAssetImage(
                  SemanticAsset.coin,
                  size: 40,
                  fallback: CoinMark(size: 36),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Free coins',
                          style: GameText.caption(palette),
                        ),
                      ),
                      Text(
                        '+${economy.rewardedAdCoins} coins',
                        style: GameText.numeric(GameText.title(palette)),
                      ),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          '$watched of $perDay claimed today',
                          style: GameText.numeric(GameText.caption(palette)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                button,
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    claimed
                        ? '${_ordinalWord(milestone)} video bonus · claimed'
                        : '${_ordinalWord(milestone)} video bonus · +${economy.coinAdMilestoneBonus} coins',
                    style: GameText.numeric(GameText.label(palette)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SegmentIndicator(
              filled: claimed ? milestone : watched.clamp(0, milestone),
              total: milestone,
              semanticLabel: claimed
                  ? 'Bonus claimed'
                  : '$watched of $milestone videos for a ${economy.coinAdMilestoneBonus} coin bonus',
            ),
            if (reason != null) ...[
              const SizedBox(height: 8),
              Text(reason, style: GameText.caption(palette)),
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

  /// Every coin pack in two columns. An odd final pack spans the full width.
  Widget _packGrid(
    AppModel model,
    BillingService billing,
    String? recommended,
  ) {
    Widget card(int index, {bool wide = false}) {
      final id = coinPackOrder[index];
      final entry = storeProducts[id]!;
      return _PackCard(
        key: ValueKey('pack-$id'),
        tier: entry.label.split(' · ').first,
        coins: entry.coins,
        asset: semanticAssetForCoinPack(id),
        wide: wide,
        product: billing.products.where((p) => p.id == id).firstOrNull,
        highlight: id == recommended,
        enabled: billing.enabled && !billing.buying && !model.storageError,
        onBuy: (product) => billing.buy(product),
      );
    }

    final count = coinPackOrder.length;
    return Column(
      children: [
        for (var i = 0; i < count; i += 2) ...[
          if (i > 0) const SizedBox(height: 8),
          if (i + 1 < count)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: card(i)),
                  const SizedBox(width: 8),
                  Expanded(child: card(i + 1)),
                ],
              ),
            )
          else
            card(i, wide: true),
        ],
      ],
    );
  }

  // ---- Premium --------------------------------------------------------------

  Widget _upgradesTab(
    AppModel model,
    BillingService billing,
    BoardPalette palette,
  ) {
    final owned = model.ownedProducts;
    final buyable = billing.enabled && !billing.buying && !model.storageError;
    Widget product({
      required String id,
      required SemanticAsset asset,
      required IconData icon,
      required String title,
      required String description,
      bool featured = false,
      String? extra,
    }) => _ProductCard(
      key: ValueKey('upgrade-$id'),
      asset: asset,
      fallbackIcon: icon,
      title: title,
      description: description,
      extra: extra,
      featured: featured,
      status: productStatus(
        id,
        owned,
        bonusUnclaimed: id == premiumProduct && model.premiumBonusUnclaimed,
      ),
      note: id == premiumProduct && model.premiumBonusUnclaimed
          ? premiumOverlapNote(owned)
          : overlapNote(id, owned),
      pending: billing.isPending(id),
      details: billing.products.where((p) => p.id == id).firstOrNull,
      enabled: buyable,
      onBuy: billing.buy,
    );
    return ListView(
      key: const PageStorageKey('store-upgrades'),
      controller: _tabScrolls[3],
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        product(
          id: completePremiumProduct,
          asset: SemanticAsset.completePremium,
          icon: Icons.workspace_premium_rounded,
          title: 'Complete Premium',
          description: 'All cosmetics and no banner or exit ads.',
          featured: true,
        ),
        const _SectionLabel('Individual upgrades'),
        const SizedBox(height: 6),
        product(
          id: removeAdsProduct,
          asset: SemanticAsset.removeAds,
          icon: Icons.block_rounded,
          title: 'Remove Ads',
          description:
              'No banner or exit ads. Optional reward videos remain available.',
        ),
        const SizedBox(height: 8),
        product(
          id: themePassProduct,
          asset: SemanticAsset.themesForever,
          icon: Icons.palette_outlined,
          title: 'Themes Forever',
          description: 'Unlock every current and future theme.',
        ),
        const SizedBox(height: 8),
        product(
          id: pathTipsProduct,
          asset: SemanticAsset.pathTipsForever,
          icon: Icons.route_outlined,
          title: 'Path Tips Forever',
          description: 'Unlock every current and future path tip.',
        ),
        const SizedBox(height: 12),
        const _SectionLabel('Bundles'),
        const SizedBox(height: 6),
        product(
          id: cosmeticsProduct,
          asset: SemanticAsset.completeCosmetics,
          icon: Icons.auto_awesome_outlined,
          title: 'Complete Cosmetics',
          description: 'All current and future themes and path tips.',
        ),
        const SizedBox(height: 8),
        product(
          id: premiumProduct,
          asset: SemanticAsset.premium,
          icon: Icons.workspace_premium_outlined,
          title: 'Premium',
          description: 'Every current and future theme and no banner or exit ads.',
          extra:
              '${_formatCoins(economy.premiumBonus)} bonus coins, once. Path tips are not included.',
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
            'Remove Ads removes banner and exit ads. Optional rewarded videos remain available.',
            'Themes Forever unlocks every current and future theme. Path Tips Forever unlocks every current and future path tip.',
            'Complete Cosmetics includes both. Complete Premium adds Remove Ads and has no coin bonus.',
            'Premium includes Themes Forever and Remove Ads, plus a one-time ${economy.premiumBonus} coin bonus that is never granted again on restore.',
            'Things you bought with coins stay yours. Use Restore purchases to recover permanent upgrades on a new device.',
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
                      label: 'Equip',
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
                label: 'Equip',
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

String _ordinalWord(int n) => switch (n) {
  1 => 'First',
  2 => 'Second',
  3 => 'Third',
  4 => 'Fourth',
  5 => 'Fifth',
  6 => 'Sixth',
  _ => '${n}th',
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
    required this.product,
    required this.enabled,
    required this.onBuy,
    this.wide = false,
    this.highlight = false,
    super.key,
  });

  final String tier;
  final int coins;
  final SemanticAsset asset;
  final ProductDetails? product;
  final bool highlight, enabled, wide;
  final void Function(ProductDetails) onBuy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final details = product;
    final art = SemanticAssetImage(
      asset,
      size: 44,
      fallback: const CoinMark(size: 32),
    );
    final title = Text(
      highlight ? '$tier \u00b7 Best fit' : tier,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GameText.caption(p),
    );
    final amount = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CoinMark(size: 16),
        const SizedBox(width: 5),
        Text(
          _formatCoins(coins),
          style: GameText.numeric(GameText.title(p)),
        ),
      ],
    );
    // A pack without a Google Play price shows no button. The one shared
    // message above the packs explains why.
    final Widget? button = details == null
        ? null
        : GameButton(
            label: details.price,
            compact: true,
            expand: !wide,
            variant: enabled
                ? GameButtonVariant.primary
                : GameButtonVariant.secondary,
            onPressed: enabled ? () => onBuy(details) : null,
            semanticLabel: 'Buy $coins coins for ${details.price}',
          );
    return GameCard(
      padding: const EdgeInsets.all(10),
      selected: highlight,
      semanticLabel: details == null ? '$tier, $coins coins' : null,
      child: wide
          ? Row(
              children: [
                art,
                const SizedBox(width: GameTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [title, amount],
                  ),
                ),
                if (button != null) button,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: art),
                const SizedBox(height: 4),
                Center(child: title),
                Center(child: amount),
                if (button != null) ...[const SizedBox(height: 8), button],
              ],
            ),
    );
  }
}

/// One permanent product in the Premium tab: art, title, one concise line,
/// the overlap note when part of it is already owned, and either a price
/// button or its current status.
class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.asset,
    required this.fallbackIcon,
    required this.title,
    required this.description,
    required this.status,
    required this.details,
    required this.enabled,
    required this.pending,
    required this.onBuy,
    this.note,
    this.extra,
    this.featured = false,
    super.key,
  });

  final SemanticAsset asset;
  final IconData fallbackIcon;
  final String title, description;
  final String? note, extra;
  final ProductStatus status;
  final ProductDetails? details;
  final bool enabled, pending, featured;
  final void Function(ProductDetails) onBuy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final highContrast = _isSignalPalette(p);
    final product = details;
    final String? statusText = switch (status) {
      ProductStatus.owned => 'Owned',
      ProductStatus.included => 'Included with your purchase',
      ProductStatus.alreadyCovered => 'Already covered',
      ProductStatus.available =>
        pending
            ? 'Pending'
            : product == null
            ? 'Unavailable'
            : null,
    };
    final Widget? button = statusText == null
        ? GameButton(
            label: product!.price,
            compact: true,
            expand: false,
            variant: enabled
                ? GameButtonVariant.primary
                : GameButtonVariant.secondary,
            onPressed: enabled ? () => onBuy(product) : null,
            semanticLabel: 'Buy $title for ${product.price}',
          )
        : null;
    final settled = status != ProductStatus.available;
    return _accentHighlightCard(
      palette: p,
      highlight: featured,
      child: GameCard(
        padding: const EdgeInsets.all(12),
        selected: featured && !highContrast,
        color: featured
            ? (highContrast
                  ? p.cardTop
                  : Color.lerp(p.card, p.accent, p.dark ? .12 : .16))
            : null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.quiet,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: SemanticAssetImage(
                  asset,
                  size: featured ? 48 : 40,
                  fallback: Icon(
                    fallbackIcon,
                    size: featured ? 36 : 30,
                    color: p.route,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: featured
                          ? GameText.title(p)
                          : GameText.heading(p),
                    ),
                  ),
                  Text(description, style: GameText.caption(p)),
                  if (extra != null)
                    Text(extra!, style: GameText.caption(p)),
                  if (note != null)
                    Text(
                      note!,
                      style: GameText.caption(p).copyWith(color: p.ink),
                    ),
                  if (statusText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (settled) ...[
                            const SemanticAssetImage(
                              SemanticAsset.check,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              statusText,
                              style: GameText.label(p).copyWith(
                                color: settled ? p.route : p.mutedInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (button != null) ...[const SizedBox(width: 8), button],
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
