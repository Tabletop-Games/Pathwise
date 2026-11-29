import 'dart:async';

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
  bool _preparingVideo = false;
  bool _videoFailed = false;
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
        body: AtmosphericBackdrop(
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    GamePageHeader(
                      title: 'Store',
                      leading: Navigator.of(context).canPop()
                          ? IconButton(
                              tooltip: 'Back',
                              icon: Icon(
                                Icons.arrow_back_rounded,
                                color: palette.ink,
                              ),
                              onPressed: () => Navigator.maybePop(context),
                            )
                          : null,
                      trailing: CurrencyBalance(
                        amount: model.coinBalance,
                        onTap: () => _selectCategory(2),
                      ),
                    ),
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
                          _upgradesTab(model, billing),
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
        const SizedBox(height: GameTokens.spaceMd),
        const _SectionLabel('Coin packs'),
        const SizedBox(height: GameTokens.spaceXs),
        _BillingStatus(billing: billing),
        _packGrid(model, billing, recommended),
        _BillingStatus(billing: billing, messageOnly: true),
      ],
    );
  }

  /// Width of the Watch ad button when it sits beside the offer text.
  static const _watchButtonWidth = 156.0;

  Widget _freeCoinsCard(AppModel model, AdService ads, BoardPalette palette) {
    final milestone = economy.coinAdMilestone;
    final perDay = economy.rewardedAdsPerDay;
    final watched = model.adsToday;
    final claimed = model.coinMilestoneClaimed;
    final reward =
        economy.rewardedAdCoins +
        (model.nextCoinVideoEarnsMilestone ? economy.coinAdMilestoneBonus : 0);
    final allClaimed = watched >= perDay;
    final canEarn = model.canEarnAdBonus;
    final canWatch = ads.enabled && canEarn && model.onlineReady;
    final highContrast = _isSignalPalette(palette);
    // The reason a video cannot start, in the order a player can act on it.
    final String? note;
    if (!ads.enabled) {
      note = 'Reward videos aren’t available right now.';
    } else if (model.storageError) {
      note = 'Rewards are paused because saving isn’t available.';
    } else if (allClaimed) {
      note = 'You’ve claimed all $perDay today. Come back tomorrow.';
    } else if (!canEarn) {
      note = 'Rewards aren’t available right now. Try again later.';
    } else if (!model.onlineReady) {
      note = 'Connect to the internet to watch a video.';
    } else if (_videoFailed && !ads.videoReady) {
      note = 'No video available right now. Try again in a moment.';
    } else {
      note = null;
    }
    final GameButton button;
    if (!canWatch) {
      button = const GameButton(
        label: 'Watch ad',
        compact: true,
        variant: GameButtonVariant.secondary,
        onPressed: null,
      );
    } else {
      button = GameButton(
        label: _preparingVideo ? 'Preparing video…' : 'Watch ad',
        compact: true,
        variant: GameButtonVariant.rewarded,
        loading: _watching,
        onPressed: _watching ? null : () => _requestVideo(model, ads),
        semanticLabel: _preparingVideo
            ? 'Preparing video'
            : 'Watch a video for ${_coinsText(reward)}',
      );
    }
    final offer = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          label: 'Free coins, +${_coinsText(economy.rewardedAdCoins)}',
          excludeSemantics: true,
          child: Text(
            '+${_coinsText(economy.rewardedAdCoins)}',
            style: GameText.numeric(GameText.title(palette)),
          ),
        ),
        Text('Watch a short video', style: GameText.label(palette)),
        const SizedBox(height: 2),
        Semantics(
          liveRegion: true,
          child: Text(
            '$watched of $perDay claimed today',
            style: GameText.numeric(GameText.caption(palette)),
          ),
        ),
      ],
    );
    const art = SemanticAssetImage(
      SemanticAsset.coin,
      size: 48,
      fallback: CoinMark(size: 40),
    );
    return _accentHighlightCard(
      palette: palette,
      highlight: true,
      child: GameCard(
        key: const ValueKey('free-coins'),
        padding: const EdgeInsets.all(GameTokens.spaceSm),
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
            LayoutBuilder(
              builder: (context, constraints) {
                // One horizontal banner. It stacks the button below only when
                // the row cannot hold the offer and the button.
                final stacked =
                    constraints.maxWidth < 344 ||
                    MediaQuery.textScalerOf(context).scale(14) / 14 > 1.2;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        art,
                        const SizedBox(width: 10),
                        Expanded(child: offer),
                        if (!stacked) ...[
                          const SizedBox(width: GameTokens.spaceXs),
                          SizedBox(width: _watchButtonWidth, child: button),
                        ],
                      ],
                    ),
                    if (stacked) ...[
                      const SizedBox(height: GameTokens.space2xs),
                      button,
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: GameTokens.spaceXs),
            Text(
              claimed
                  ? '${_ordinalWord(milestone)} video bonus · claimed'
                  : '${_ordinalWord(milestone)} video bonus · +${_coinsText(economy.coinAdMilestoneBonus)}',
              style: GameText.numeric(GameText.caption(palette)),
            ),
            const SizedBox(height: 6),
            SegmentIndicator(
              filled: claimed ? milestone : watched.clamp(0, milestone),
              total: milestone,
              semanticLabel: claimed
                  ? 'Bonus claimed'
                  : '$watched of $milestone videos for a ${economy.coinAdMilestoneBonus}-coin bonus',
            ),
            if (note != null) ...[
              const SizedBox(height: GameTokens.spaceXs),
              Semantics(
                liveRegion: true,
                child: Text(note, style: GameText.caption(palette)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _canPresentVideo() => mounted && ModalRoute.isCurrentOf(context) == true;

  /// Waits until [ads] has a coin video ready, or gives up after a while.
  /// Loading itself is started by [AdService.prepare].
  Future<void> _awaitVideo(AdService ads) {
    if (ads.videoReady) return Future<void>.value();
    final ready = Completer<void>();
    void check() {
      if (ads.videoReady && !ready.isCompleted) ready.complete();
    }

    ads.addListener(check);
    return ready.future
        .timeout(const Duration(seconds: 10), onTimeout: () {})
        .whenComplete(() => ads.removeListener(check));
  }

  /// One tap on Watch ad: prepare the video when it is not ready, then show it.
  /// The reward guards are the ones the two-step flow always had. The reward is
  /// granted only from the earned callback and saved before it counts.
  Future<void> _requestVideo(AppModel model, AdService ads) async {
    if (_watching) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _watching = true;
      _preparingVideo = !ads.videoReady;
      _videoFailed = false;
    });
    try {
      if (!ads.videoReady) {
        await ads.prepare(canPresent: _canPresentVideo);
        await _awaitVideo(ads);
        if (!mounted) return;
        if (!ads.videoReady) {
          setState(() => _videoFailed = true);
          return;
        }
        if (!_canPresentVideo() || !model.canEarnAdBonus) return;
        setState(() => _preparingVideo = false);
      }
      final shown = await ads.watchVideo(
        (id) async {
          final milestone = model.nextCoinVideoEarnsMilestone;
          final saved = await model.grantAdBonus(id);
          if (saved && messenger.mounted) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  milestone
                      ? '+${_coinsText(economy.rewardedAdCoins + economy.coinAdMilestoneBonus)}'
                      : '+${_coinsText(economy.rewardedAdCoins)}',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
          return saved;
        },
        canPresent: () => _canPresentVideo() && model.canEarnAdBonus,
      );
      if (!shown && mounted) setState(() => _videoFailed = true);
    } finally {
      if (mounted) {
        setState(() {
          _watching = false;
          _preparingVideo = false;
        });
      }
    }
  }

  /// Every coin pack in two columns. An odd final pack spans the full width.
  Widget _packGrid(
    AppModel model,
    BillingService billing,
    String? recommended,
  ) {
    Widget tile(int index, {bool wide = false}) {
      final id = coinPackOrder[index];
      final entry = storeProducts[id]!;
      return _PackTile(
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
          if (i > 0) const SizedBox(height: GameTokens.spaceXs),
          if (i + 1 < count)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tile(i)),
                  const SizedBox(width: GameTokens.spaceXs),
                  Expanded(child: tile(i + 1)),
                ],
              ),
            )
          else
            tile(i, wide: true),
        ],
      ],
    );
  }

  // ---- Premium --------------------------------------------------------------

  Widget _upgradesTab(AppModel model, BillingService billing) {
    final owned = model.ownedProducts;
    final buyable = billing.enabled && !billing.buying && !model.storageError;
    // When Google Play gave no catalogue at all, one shared line explains it
    // and every price button is a disabled dash.
    final catalogUnavailable = !billing.enabled || billing.products.isEmpty;
    _Offer offer(String id) {
      final bonusPending = id == premiumProduct && model.premiumBonusUnclaimed;
      return _Offer(
        status: productStatus(id, owned, bonusUnclaimed: bonusPending),
        note: bonusPending ? premiumOverlapNote(owned) : overlapNote(id, owned),
        pending: billing.isPending(id),
        details: billing.products.where((p) => p.id == id).firstOrNull,
        enabled: buyable,
        catalogUnavailable: catalogUnavailable,
        onBuy: billing.buy,
      );
    }

    Widget group(String label, List<String> ids) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(label),
        const SizedBox(height: 6),
        GameCard(
          padding: const EdgeInsets.symmetric(horizontal: GameTokens.spaceSm),
          child: Column(
            children: [
              for (var i = 0; i < ids.length; i++) ...[
                if (i > 0) const _Hairline(),
                _ProductRow(
                  key: ValueKey('upgrade-${ids[i]}'),
                  info: _productInfos[ids[i]]!,
                  offer: offer(ids[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return ListView(
      key: const PageStorageKey('store-upgrades'),
      controller: _tabScrolls[3],
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        _BillingStatus(billing: billing),
        _PremiumHero(
          key: const ValueKey('upgrade-$completePremiumProduct'),
          info: _productInfos[completePremiumProduct]!,
          offer: offer(completePremiumProduct),
        ),
        const SizedBox(height: GameTokens.spaceMd),
        const _SectionLabel('What’s included'),
        const SizedBox(height: 6),
        const _IncludedMatrix(),
        const SizedBox(height: GameTokens.spaceMd),
        group('Bundles', const [premiumProduct, cosmeticsProduct]),
        const SizedBox(height: GameTokens.spaceMd),
        group('Single upgrades', const [
          removeAdsProduct,
          themePassProduct,
          pathTipsProduct,
        ]),
        const SizedBox(height: GameTokens.spaceSm),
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
              label: 'Purchase details',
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

  /// Purchase terms stay one tap away. They are not repeated on every row.
  Future<void> _showTerms() => showGameDialog<void>(
    context,
    builder: (dialog) => GameDialog(
      title: 'Purchase details',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in [
            'One-time purchases, not subscriptions.',
            'Remove Ads removes banner and exit ads. Optional reward videos remain available.',
            'Themes Forever unlocks every current and future theme. Path Tips Forever unlocks every current and future path tip.',
            'Complete Cosmetics includes both. Complete Premium adds Remove Ads and has no coin bonus.',
            'Premium includes Themes Forever and Remove Ads, plus a one-time ${_formatCoins(economy.premiumBonus)}-coin bonus that is never granted again on restore. It does not include path tips.',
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
                            ? 'You own this path tip.'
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
        const SnackBar(
          content: Text('Couldn’t equip this path tip. Try again.'),
        ),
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
      style: GameText.caption(
        context.palette,
      ).copyWith(fontWeight: FontWeight.w800, letterSpacing: .4),
    ),
  );
}

/// A one-pixel divider in the card edge colour.
class _Hairline extends StatelessWidget {
  const _Hairline();
  @override
  Widget build(BuildContext context) =>
      Container(height: 1, color: context.palette.cardEdge);
}

/// The one place that explains why Google Play prices are missing, shared by
/// the Coins and Premium tabs. Prices are only ever the localized text Google
/// Play returns.
class _BillingStatus extends StatelessWidget {
  const _BillingStatus({required this.billing, this.messageOnly = false});
  final BillingService billing;
  final bool messageOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final message = billing.message;
    if (messageOnly) {
      if (message == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: GameTokens.spaceXs),
        child: Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: GameText.caption(p),
          ),
        ),
      );
    }
    final String text;
    var retry = false;
    if (!billing.enabled) {
      text = 'Purchases aren’t available right now.';
    } else if (billing.products.isEmpty) {
      text = 'Prices haven’t loaded yet.';
      retry = true;
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: GameTokens.spaceXs),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline_rounded, size: 16, color: p.mutedInk),
                const SizedBox(width: 6),
                Flexible(child: Text(text, style: GameText.caption(p))),
              ],
            ),
          ),
          if (retry)
            GameButton(
              label: 'Try again',
              variant: GameButtonVariant.tertiary,
              expand: false,
              onPressed: billing.buying ? null : billing.refreshCatalog,
            ),
        ],
      ),
    );
  }
}

/// One compact line shown when a purchase was sent here because the player
/// needs more coins.
class _ShortfallBanner extends StatelessWidget {
  const _ShortfallBanner({required this.shortfall});
  final int shortfall;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: 'You need ${_coinsText(shortfall)} more',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: GameTokens.spaceSm,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: p.quiet,
          borderRadius: BorderRadius.circular(GameTokens.smallRadius),
          border: Border.all(color: p.cardEdge),
        ),
        child: Row(
          children: [
            const CoinMark(size: 18),
            const SizedBox(width: GameTokens.spaceXs),
            Expanded(
              child: Text(
                '${_coinsText(shortfall)} short',
                style: GameText.numeric(GameText.label(p)),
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

/// "1 coin", "2 coins", "1,000 coins".
String _coinsText(int amount) =>
    '${_formatCoins(amount)} ${amount == 1 ? 'coin' : 'coins'}';

/// One coin pack. The whole tile buys. The price strip is fused to the bottom
/// edge (the right edge when [wide]). A pack without a Google Play price shows
/// a muted strip with a lock glyph; the shared `_BillingStatus` explains why.
class _PackTile extends StatelessWidget {
  const _PackTile({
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
    final buyable = details != null && enabled;
    final art = SemanticAssetImage(
      asset,
      size: wide ? 48 : 56,
      fallback: CoinMark(size: wide ? 40 : 46),
    );
    final amount = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        _formatCoins(coins),
        style: GameText.numeric(GameText.title(p).copyWith(fontSize: 26)),
      ),
    );
    final unit = Text('coins', style: GameText.caption(p));
    final Widget priceLabel = details == null
        ? Semantics(
            label: 'Price unavailable',
            excludeSemantics: true,
            child: Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: p.mutedInk,
            ),
          )
        : Text(
            details.price,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GameText.numeric(
              TextStyle(
                color: buyable ? p.onRoute : p.mutedInk,
                fontWeight: FontWeight.w800,
                fontSize: 16,
                height: 1.1,
              ),
            ),
          );
    final strip = Container(
      constraints: const BoxConstraints(minHeight: 44),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(
        horizontal: GameTokens.spaceXs,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: buyable ? p.route : p.quiet,
        border: buyable
            ? null
            : Border(
                top: wide ? BorderSide.none : BorderSide(color: p.cardEdge),
                left: wide ? BorderSide(color: p.cardEdge) : BorderSide.none,
              ),
      ),
      child: priceLabel,
    );
    final Widget body;
    if (wide) {
      body = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.all(GameTokens.spaceSm),
                  child: Row(
                    children: [
                      art,
                      const SizedBox(width: GameTokens.spaceSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: amount,
                            ),
                            unit,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(width: 128, child: strip),
          ],
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  GameTokens.spaceXs,
                  GameTokens.spaceSm,
                  GameTokens.spaceXs,
                  GameTokens.spaceXs,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    art,
                    const SizedBox(height: 6),
                    amount,
                    unit,
                  ],
                ),
              ),
            ),
          ),
          strip,
        ],
      );
    }
    final tile = Material(
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GameTokens.cardRadius),
        side: BorderSide(
          color: highlight ? p.route : p.cardEdge,
          width: highlight ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: buyable
            ? () {
                playUiFeedback(context);
                onBuy(details!);
              }
            : null,
        child: body,
      ),
    );
    if (details == null) {
      return Semantics(
        container: true,
        label: '$tier, ${_coinsText(coins)}',
        child: tile,
      );
    }
    return Semantics(
      button: true,
      enabled: buyable,
      label:
          'Buy ${_coinsText(coins)} for ${details.price}'
          '${highlight ? ', best fit' : ''}',
      excludeSemantics: true,
      onTap: buyable ? () => onBuy(details) : null,
      child: tile,
    );
  }
}

// ---- Premium widgets -------------------------------------------------------

typedef _ProductInfo = ({
  String title,
  String description,
  SemanticAsset asset,
  IconData icon,
});

/// Names and one-line descriptions of the six permanent products. The matrix,
/// the hero and the list read from here so the wording exists once.
final _productInfos = <String, _ProductInfo>{
  completePremiumProduct: (
    title: 'Complete Premium',
    description: 'All cosmetics and no banner or exit ads.',
    asset: SemanticAsset.completePremium,
    icon: Icons.workspace_premium_rounded,
  ),
  premiumProduct: (
    title: 'Premium',
    description:
        'Every theme, no banner or exit ads, and ${_coinsText(economy.premiumBonus)} once.',
    asset: SemanticAsset.premium,
    icon: Icons.workspace_premium_outlined,
  ),
  cosmeticsProduct: (
    title: 'Complete Cosmetics',
    description: 'All current and future themes and path tips.',
    asset: SemanticAsset.completeCosmetics,
    icon: Icons.auto_awesome_outlined,
  ),
  removeAdsProduct: (
    title: 'Remove Ads',
    description:
        'No banner or exit ads. Optional reward videos remain available.',
    asset: SemanticAsset.removeAds,
    icon: Icons.block_rounded,
  ),
  themePassProduct: (
    title: 'Themes Forever',
    description: 'Every current and future theme.',
    asset: SemanticAsset.themesForever,
    icon: Icons.palette_outlined,
  ),
  pathTipsProduct: (
    title: 'Path Tips Forever',
    description: 'Every current and future path tip.',
    asset: SemanticAsset.pathTipsForever,
    icon: Icons.route_outlined,
  ),
};

/// What the player sees for one permanent product, resolved by the tab from
/// `AppModel`, `BillingService` and `lib/model/entitlements.dart`.
class _Offer {
  const _Offer({
    required this.status,
    required this.note,
    required this.pending,
    required this.details,
    required this.enabled,
    required this.catalogUnavailable,
    required this.onBuy,
  });

  final ProductStatus status;
  final String? note;
  final bool pending, enabled, catalogUnavailable;
  final ProductDetails? details;
  final void Function(ProductDetails) onBuy;
}

/// The purchase button, or the state that replaces it. A missing catalogue
/// shows a disabled dash; the shared status line says why.
class _PurchaseControl extends StatelessWidget {
  const _PurchaseControl({
    required this.title,
    required this.offer,
    this.prominent = false,
  });

  final String title;
  final _Offer offer;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final details = offer.details;
    final status = offer.status;
    final String? badge = switch (status) {
      ProductStatus.owned => 'Owned',
      ProductStatus.included => 'Included with your purchase',
      ProductStatus.alreadyCovered => 'Already covered',
      ProductStatus.available =>
        offer.pending
            ? 'Pending'
            : details == null && !offer.catalogUnavailable
            ? 'Unavailable'
            : null,
    };
    if (badge != null) {
      return _StateBadge(
        text: badge,
        settled: status != ProductStatus.available,
        wide: prominent,
      );
    }
    if (details == null) {
      return GameButton(
        label: '—',
        compact: !prominent,
        expand: prominent,
        variant: GameButtonVariant.secondary,
        onPressed: null,
        semanticLabel: '$title, price unavailable',
      );
    }
    return GameButton(
      label: details.price,
      compact: !prominent,
      expand: prominent,
      variant: offer.enabled
          ? GameButtonVariant.primary
          : GameButtonVariant.secondary,
      onPressed: offer.enabled ? () => offer.onBuy(details) : null,
      semanticLabel: 'Buy $title for ${details.price}',
    );
  }
}

/// Owned, Included, Already covered, Pending or Unavailable.
class _StateBadge extends StatelessWidget {
  const _StateBadge({
    required this.text,
    required this.settled,
    this.wide = false,
  });

  final String text;
  final bool settled, wide;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final badge = Container(
      constraints: BoxConstraints(
        minHeight: 32,
        maxWidth: wide ? double.infinity : 116,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: p.quiet,
        borderRadius: BorderRadius.circular(GameTokens.smallRadius),
        border: Border.all(color: settled ? p.route : p.cardEdge),
      ),
      child: Row(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (settled) ...[
            SemanticAssetImage(
              SemanticAsset.check,
              size: 16,
              fallback: Icon(Icons.check_rounded, size: 16, color: p.route),
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: GameText.caption(
                p,
              ).copyWith(color: settled ? p.route : p.mutedInk),
            ),
          ),
        ],
      ),
    );
    return Semantics(label: text, container: true, child: badge);
  }
}

/// Complete Premium, the permanent product that includes everything.
class _PremiumHero extends StatelessWidget {
  const _PremiumHero({required this.info, required this.offer, super.key});

  final _ProductInfo info;
  final _Offer offer;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final highContrast = _isSignalPalette(p);
    final note = offer.status == ProductStatus.available ? offer.note : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GameTokens.cardRadius),
        color: highContrast ? p.cardTop : null,
        gradient: highContrast
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(p.card, p.accent, p.dark ? .16 : .22)!,
                  Color.lerp(p.card, p.accent, p.dark ? .05 : .08)!,
                ],
              ),
        border: Border.all(
          color: highContrast
              ? p.accent
              : Color.lerp(p.cardEdge, p.accent, .6)!,
          width: highContrast ? 2 : 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GameTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.quiet,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.cardEdge),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(GameTokens.spaceXs),
                    child: SemanticAssetImage(
                      info.asset,
                      size: 64,
                      fallback: Icon(info.icon, size: 48, color: p.route),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(info.title, style: GameText.title(p)),
                      ),
                      const SizedBox(height: GameTokens.space2xs),
                      Text(info.description, style: GameText.body(p)),
                      if (note != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          note,
                          style: GameText.caption(p).copyWith(color: p.ink),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _PurchaseControl(title: info.title, offer: offer, prominent: true),
          ],
        ),
      ),
    );
  }
}

/// Which capabilities each permanent product grants, drawn from
/// `productCapabilities` so it can never disagree with the entitlements.
class _IncludedMatrix extends StatelessWidget {
  const _IncludedMatrix();

  static const _rows = [
    completePremiumProduct,
    premiumProduct,
    cosmeticsProduct,
    removeAdsProduct,
    themePassProduct,
    pathTipsProduct,
  ];
  static const _columns = [
    (
      capability: Capability.allThemes,
      label: 'Themes',
      icon: Icons.palette_outlined,
    ),
    (
      capability: Capability.allPathTips,
      label: 'Path tips',
      icon: Icons.route_outlined,
    ),
    (
      capability: Capability.removeBannerAndExitAds,
      label: 'No ads',
      icon: Icons.block_rounded,
    ),
  ];
  static const _cell = 56.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GameCard(
      padding: const EdgeInsets.fromLTRB(
        GameTokens.spaceSm,
        GameTokens.spaceXs,
        GameTokens.spaceSm,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                const Expanded(child: SizedBox.shrink()),
                for (final column in _columns)
                  SizedBox(
                    width: _cell,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(column.icon, size: 18, color: p.route),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(column.label, style: GameText.caption(p)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          for (final id in _rows) ...[const _Hairline(), _row(p, id)],
        ],
      ),
    );
  }

  Widget _row(BoardPalette p, String id) {
    final granted = productCapabilities[id] ?? const <Capability>{};
    final title = _productInfos[id]!.title;
    final footnote = id == premiumProduct
        ? '+${_coinsText(economy.premiumBonus)} once'
        : null;
    final spoken = StringBuffer('$title. ');
    for (final column in _columns) {
      spoken.write(
        '${column.label} ${granted.contains(column.capability) ? 'included' : 'not included'}. ',
      );
    }
    if (footnote != null) spoken.write('Plus $footnote.');
    return Semantics(
      container: true,
      label: spoken.toString().trim(),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: GameText.label(p)),
                    if (footnote != null)
                      Text(footnote, style: GameText.caption(p)),
                  ],
                ),
              ),
            ),
            for (final column in _columns)
              SizedBox(
                width: _cell,
                child: Center(
                  child: granted.contains(column.capability)
                      ? Icon(
                          Icons.check_circle_rounded,
                          size: 20,
                          color: p.route,
                        )
                      : Icon(
                          Icons.remove_rounded,
                          size: 18,
                          color: p.mutedInk,
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One slim product row: art, name, one line, then the price or its state.
class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.info, required this.offer, super.key});

  final _ProductInfo info;
  final _Offer offer;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final note = offer.status == ProductStatus.available ? offer.note : null;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: GameTokens.spaceXs),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.quiet,
                borderRadius: BorderRadius.circular(GameTokens.smallRadius),
              ),
              child: Padding(
                padding: const EdgeInsets.all(GameTokens.space2xs),
                child: SemanticAssetImage(
                  info.asset,
                  size: 36,
                  fallback: Icon(info.icon, size: 26, color: p.route),
                ),
              ),
            ),
            const SizedBox(width: GameTokens.spaceSm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      info.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GameText.label(p).copyWith(fontSize: 15),
                    ),
                  ),
                  Text(
                    info.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GameText.caption(p),
                  ),
                  if (note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        note,
                        style: GameText.caption(p).copyWith(color: p.ink),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: GameTokens.spaceXs),
            _PurchaseControl(title: info.title, offer: offer),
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
