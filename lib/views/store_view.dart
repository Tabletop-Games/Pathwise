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
import '../ui/path_icon.dart';
import 'components/economy_navigation.dart';
import 'components/puzzle_board.dart';
import 'components/tip_art.dart';
import 'game_navigation.dart';
import 'share_view.dart';
import 'theme_mastery_view.dart';

enum StoreSection { themes, tips, coins, premium }

/// Coin packs in display order. Art comes from `semanticAssetForCoinPack`.
const coinPackOrder = <String>[
  'pathwise_coins_500',
  'pathwise_coins_1250',
  'pathwise_coins_3000',
  'pathwise_coins_7500',
  'pathwise_coins_18000',
];

final hintPackOrder = List<String>.unmodifiable([
  for (final entry in storeProducts.entries)
    if (entry.value.hints > 0) entry.key,
]);

/// Compare Play's current prices within one resource and currency.
/// Suppress the badge if an offer is missing or the best rate is tied.
String? bestValuePack(List<String> ids, List<ProductDetails> products) {
  String? currency, winner;
  var best = double.infinity;
  for (final id in ids) {
    final offers = products.where((p) => p.id == id);
    if (offers.length != 1) return null;
    final offer = offers.single;
    currency ??= offer.currencyCode;
    if (offer.currencyCode != currency ||
        !offer.rawPrice.isFinite ||
        offer.rawPrice <= 0)
      return null;
    final item = storeProducts[id]!;
    final cost = offer.rawPrice / (item.coins + item.hints);
    if ((cost - best).abs() < 1e-9) {
      winner = null;
    } else if (cost < best) {
      best = cost;
      winner = id;
    }
  }
  return winner;
}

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
  int _rewardAnimationId = 0;
  int _rewardAnimationFrom = 0;
  int _rewardAnimationAmount = 0;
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
      StoreSection.coins => 2,
      StoreSection.premium => 3,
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
        bottomNavigationBar: const GameNavigation(tab: GameTab.store),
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
                      trailing: BalanceChip(
                        coins: model.coinBalance,
                        onTap: () => _selectCategory(2),
                        rewardAnimationFrom: _rewardAnimationFrom,
                        rewardAmount: _rewardAnimationAmount,
                        rewardAnimationId: _rewardAnimationId == 0
                            ? null
                            : _rewardAnimationId,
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
                      child: switch (_category) {
                        1 => _tipsGrid(model, palette),
                        2 => _coinsTab(model, billing, ads, palette),
                        3 => _upgradesTab(model, billing),
                        _ => _themesGrid(model),
                      },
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
    required Widget footer,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = cosmeticColumns(context, constraints.maxWidth);
      final cell = (constraints.maxWidth - 24 - (columns - 1) * 8) / columns;
      return CustomScrollView(
        key: storageKey,
        controller: controller,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                mainAxisExtent: cosmeticExtent(context, cell),
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => itemBuilder(index),
                childCount: count,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 20, 12, 24),
              child: footer,
            ),
          ),
        ],
      );
    },
  );

  Widget _collectionFooter({
    required String label,
    required String shareType,
    required int owned,
    required int total,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GameProgressBar(
          value: total == 0 ? 0 : owned / total,
          label: label,
          valueLabel: '$owned / $total',
        ),
        const SizedBox(height: GameTokens.spaceXs),
        ShareResultButton(
          result: ShareResult.collection(
            type: shareType,
            owned: owned,
            total: total,
          ),
          label: 'Share collection',
        ),
      ],
    );
  }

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

      footer: _collectionFooter(
        label: 'Themes on Pathwise',
        shareType: 'themes',
        owned: model.ownedThemes,
        total: PathwiseTheme.values.length,
      ),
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
          onUpgrade: owned ? () => _mastery(theme) : null,
          onPreview: () => _themePreview(model, theme),
          onAction: _busy
              ? null
              : owned
              ? () => model.setTheme(theme)
              : () => _themePreview(model, theme),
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
    footer: _collectionFooter(
      label: 'Path tips on Pathwise',
      shareType: 'path tips',
      owned: model.ownedTipsCount,
      total: PathTip.values.length,
    ),
    itemBuilder: (index) {
      final tip = PathTip.byPrice[index];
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
            : () => _tipPreview(model, tip),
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
        child: Center(
          child: TipArtwork(tip: tip, palette: palette),
        ),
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
        _BillingStatus(billing: billing),
        _packGrid(model, billing, recommended),
        _BillingStatus(billing: billing, messageOnly: true),
      ],
    );
  }

  /// Width of the Watch ad button when it sits beside the offer text.
  static const _watchButtonWidth = 136.0;

  Widget _freeCoinsCard(AppModel model, AdService ads, BoardPalette palette) {
    final perDay = economy.rewardedAdsPerDay;
    final watched = model.adsToday;
    final allClaimed = watched >= perDay;
    final reward = economy.rewardedAdCoins;
    final canEarn = model.canEarnAdBonus;
    final canWatch = ads.enabled && canEarn && model.onlineReady;
    final highContrast = _isSignalPalette(palette);
    // The reason a video cannot start, in the order a player can act on it.
    final String? note;
    if (allClaimed) {
      note = null;
    } else if (!ads.enabled) {
      note = 'Reward videos aren’t available right now.';
    } else if (model.storageError) {
      note = 'Rewards are paused because saving isn’t available.';
    } else if (!canEarn) {
      note = 'Rewards aren’t available right now. Try again later.';
    } else if (!model.onlineReady) {
      note = 'Connect to the internet to watch a video.';
    } else if (_videoFailed && !ads.videoReady) {
      note = 'No video available right now. Try again in a moment.';
    } else {
      note = null;
    }
    final Widget button;
    if (allClaimed) {
      button = const SizedBox.shrink();
    } else if (!canWatch) {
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
          label: allClaimed
              ? 'All video rewards claimed'
              : 'Free coins, +${_coinsText(reward)}',
          excludeSemantics: true,
          child: Text(
            allClaimed ? 'All claimed' : '+${_coinsText(reward)}',
            style: GameText.numeric(GameText.title(palette)),
          ),
        ),
        if (allClaimed) Text('More tomorrow', style: GameText.label(palette)),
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
    const art = SemanticAssetImage(SemanticAsset.coin, size: 48);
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
                    constraints.maxWidth < 328 ||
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
                        if (!stacked && !allClaimed) ...[
                          const SizedBox(width: GameTokens.spaceXs),
                          SizedBox(width: _watchButtonWidth, child: button),
                        ],
                      ],
                    ),
                    if (stacked && !allClaimed) ...[
                      const SizedBox(height: GameTokens.space2xs),
                      button,
                    ],
                  ],
                );
              },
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

  /// One tap on Watch ad: prepare the video when it is not ready, then show it.
  /// The reward guards are the ones the two-step flow always had. The reward is
  /// granted only from the earned callback and saved before it counts.
  Future<void> _requestVideo(AppModel model, AdService ads) async {
    if (_watching) return;
    setState(() {
      _watching = true;
      _preparingVideo = !ads.videoReady;
      _videoFailed = false;
    });
    try {
      if (!ads.videoReady) {
        final ready = await ads.prepareRewardVideo(
          RewardPlacement.coins,
          canPresent: _canPresentVideo,
        );
        if (!_canPresentVideo()) return;
        if (!ready) {
          setState(() => _videoFailed = true);
          return;
        }
        if (!model.canEarnAdBonus) return;
        setState(() => _preparingVideo = false);
      }
      final shown = await ads.watchVideo((id) async {
        final before = model.coinBalance;
        final saved = await model.grantAdBonus(id);
        if (saved && mounted) {
          setState(() {
            _rewardAnimationFrom = before;
            _rewardAnimationAmount = model.coinBalance - before;
            _rewardAnimationId++;
          });
        }
        return saved;
      }, canPresent: () => _canPresentVideo() && model.canEarnAdBonus);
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

  Widget _packGrid(
    AppModel model,
    BillingService billing,
    String? recommended,
  ) {
    final bestCoins = bestValuePack(coinPackOrder, billing.products);
    final bestHints = bestValuePack(hintPackOrder, billing.products);
    ProductDetails? price(String id) =>
        billing.products.where((p) => p.id == id).firstOrNull;
    Widget tile(String id) {
      final entry = storeProducts[id]!;
      final hints = entry.hints > 0;
      final details = price(id);
      return _PackTile(
        key: ValueKey('pack-$id'),
        tier: entry.label.split(' · ').first,
        quantity: hints ? entry.hints : entry.coins,
        hints: hints,
        badge: id == recommended
            ? 'Best fit'
            : id == bestCoins || id == bestHints
            ? 'Best value'
            : null,
        asset: switch (id) {
          'pathwise_hints_12' => SemanticAsset.hintPocket,
          'pathwise_hints_32' => SemanticAsset.hintSack,
          'pathwise_hints_80' => SemanticAsset.hintChest,
          _ => semanticAssetForCoinPack(id),
        },
        product: details,
        enabled:
            billing.enabled &&
            !billing.buying &&
            !billing.isPending(id) &&
            !model.storageError,
        onBuy: billing.buy,
      );
    }

    List<String> featuredFirst(List<String> packs, String? winner) => [
      if (winner != null) winner,
      for (final id in packs)
        if (id != winner) id,
    ];
    final coins = featuredFirst(coinPackOrder, bestCoins);
    final hints = featuredFirst(hintPackOrder, bestHints);
    final ids = [
      for (final (index, id) in coins.indexed) ...[
        id,
        if (index < hints.length) hints[index],
      ],
    ];
    return Column(
      children: [
        for (var i = 0; i < ids.length; i += 2) ...[
          if (i > 0) const SizedBox(height: GameTokens.spaceXs),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tile(ids[i])),
                const SizedBox(width: GameTokens.spaceXs),
                if (i + 1 < ids.length)
                  Expanded(child: tile(ids[i + 1]))
                else
                  const Spacer(),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ---- Premium --------------------------------------------------------------

  Widget _upgradesTab(AppModel model, BillingService billing) {
    final owned = model.ownedProducts;
    final buyable = billing.enabled && !billing.buying && !model.storageError;
    _Offer offer(String id) => _Offer(
      status: productStatus(id, owned, overrides: model.debugPremium),
      note: overlapNote(id, owned, overrides: model.debugPremium),
      pending: billing.isPending(id),
      details: billing.products
          .where((product) => product.id == id)
          .firstOrNull,
      showMissingPrice: billing.products.isNotEmpty,
      enabled: buyable,
      onBuy: billing.buy,
    );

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
          key: const ValueKey('upgrade-$premiumProduct'),
          info: _productInfos[premiumProduct]!,
          offer: offer(premiumProduct),
        ),
        const SizedBox(height: GameTokens.spaceSm),
        _PremiumHero(
          key: const ValueKey('upgrade-$cosmeticsProduct'),
          info: _productInfos[cosmeticsProduct]!,
          offer: offer(cosmeticsProduct),
          featured: false,
        ),
        const SizedBox(height: GameTokens.spaceMd),
        group('Individual upgrades', const [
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

  void _mastery(PathwiseTheme theme) => Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => ThemeMasteryView(theme)));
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
          child: GameDialog(
            title: theme.label,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: candidate.canvas,
                image: DecorationImage(
                  image: AssetImage(themeBackground(theme)),
                  fit: BoxFit.cover,
                  alignment: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(26),
                child: LevelOneBoardPreview(
                  palette: candidate,
                  tip: model.equippedTip,
                ),
              ),
            ),
            actions: [
              if (owned)
                GameButton(
                  label: 'Upgrade',
                  expand: false,
                  onPressed: () {
                    Navigator.pop(dialog);
                    _mastery(theme);
                  },
                ),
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
                    semanticLabel:
                        'Buy and equip ${theme.label} for $price coins',
                    onPressed: () {
                      Navigator.pop(dialog);
                      _purchase(
                        model,
                        theme.label,
                        price,
                        () => model.unlockTheme(theme),
                      );
                    },
                  ),
            ],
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
                semanticLabel:
                    'Buy and equip ${tip.label} for ${tip.price} coins',
                onPressed: () {
                  Navigator.pop(dialog);
                  _purchase(
                    model,
                    tip.label,
                    tip.price,
                    () => model.buyTip(tip),
                  );
                },
              ),
        ],
      ),
    );
  }

  // The full artwork preview is the only purchase confirmation.
  Future<void> _purchase(
    AppModel model,
    String name,
    int price,
    Future<bool> Function() buy,
  ) async {
    if (_busy) return;
    if (model.coinBalance < price) {
      await showInsufficientCoins(
        context,
        itemName: name,
        requiredCoins: price,
        currentBalance: model.coinBalance,
      );
      return;
    }
    setState(() => _busy = true);
    final purchased = await buy();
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
      style: GameText.caption(context.palette)
          .copyWith(fontWeight: FontWeight.w800, letterSpacing: .4),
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
      if (message == null || !billing.enabled || billing.products.isEmpty) {
        return const SizedBox.shrink();
      }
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
                PathIcon(PathGlyph.info, size: 16, color: p.mutedInk),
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

/// "1 coin", "2 coins", "1,000 coins".
String _coinsText(int amount) =>
    '${formatCoins(amount)} ${amount == 1 ? 'coin' : 'coins'}';

/// One resource pack. The whole tile buys. The price strip is fused to the bottom
/// edge. A pack without a Google Play price shows a muted lock glyph; the
/// shared `_BillingStatus` explains why.
class _PackTile extends StatelessWidget {
  const _PackTile({
    required this.tier,
    required this.quantity,
    required this.hints,
    required this.asset,
    required this.product,
    required this.enabled,
    required this.onBuy,
    this.badge,
    super.key,
  });

  final String tier;
  final int quantity;
  final bool hints;
  final String? badge;
  final SemanticAsset asset;
  final ProductDetails? product;
  final bool enabled;
  final void Function(ProductDetails) onBuy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final details = product;
    final buyable = details != null && enabled;
    final highlight = badge != null;
    final featured = badge == 'Best value';
    const gold = Color(0xffffd269);
    final jewel = hints ? const Color(0xff392065) : const Color(0xff073d37);
    final units = hints ? 'hints' : 'coins';
    final description = '${formatCoins(quantity)} $units';
    final art = SemanticAssetImage(asset, size: featured ? 76 : 58);
    final amount = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        description,
        style: GameText.numeric(
          GameText.title(p)
              .copyWith(fontSize: 21, color: featured ? Colors.white : p.ink),
        ),
      ),
    );

    final Widget priceLabel = details == null
        ? Semantics(
            label: 'Price unavailable',
            excludeSemantics: true,
            child: PathIcon(PathGlyph.lock, size: 18, color: p.mutedInk),
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              details.price,
              maxLines: 1,
              style: GameText.numeric(
                TextStyle(
                  color: buyable
                      ? (featured
                            ? const Color(0xff352006)
                            : highlight
                            ? p.onRoute
                            : p.route)
                      : p.mutedInk,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  height: 1.1,
                ),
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
        color: buyable && highlight ? (featured ? gold : p.route) : p.quiet,
        border: buyable && highlight
            ? null
            : Border(top: BorderSide(color: p.cardEdge)),
      ),
      child: priceLabel,
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  art,
                  const SizedBox(height: 5),
                  amount,
                  if (badge == 'Best fit')
                    Text(badge!, style: GameText.caption(p)),
                ],
              ),
            ),
          ),
        ),
        strip,
      ],
    );
    final tile = Material(
      elevation: 2,
      shadowColor: Colors.black26,
      surfaceTintColor: Colors.transparent,
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GameTokens.cardRadius),
        side: BorderSide(
          color: featured
              ? gold
              : highlight
              ? p.route
              : p.cardEdge,
          width: highlight ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: buyable
            ? () {
                playUiFeedback(context);
                onBuy(details);
              }
            : null,
        child: Ink(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -.45),
              radius: .85,
              colors: featured
                  ? [
                      hints ? const Color(0xff955ac7) : const Color(0xff198975),
                      jewel,
                      jewel,
                    ]
                  : [Color.lerp(p.card, p.accent, .15)!, p.card],
            ),
          ),
          child: featured
              ? CustomPaint(
                  key: ValueKey('award-' + details!.id),
                  painter: const _PackBurst(),
                  child: body,
                )
              : body,
        ),
      ),
    );
    if (details == null) {
      return Semantics(
        container: true,
        label: '$tier, $description',
        child: tile,
      );
    }
    return Semantics(
      button: true,
      enabled: buyable,
      label:
          'Buy $description for ${details.price}'
          '${badge == null ? '' : ', $badge'}',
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
});

const _productInfos = <String, _ProductInfo>{
  premiumProduct: (
    title: 'Premium',
    description: 'All current and future themes and path tips, with banner and exit ads removed.',
    asset: SemanticAsset.premium,
  ),
  cosmeticsProduct: (
    title: 'Complete Cosmetics',
    description: 'All current and future themes and path tips.',
    asset: SemanticAsset.completeCosmetics,
  ),
  removeAdsProduct: (
    title: 'Remove Ads',
    description:
        'No banner or exit ads. Optional reward videos remain available.',
    asset: SemanticAsset.removeAds,
  ),
  themePassProduct: (
    title: 'Themes Forever',
    description: 'Every current and future theme.',
    asset: SemanticAsset.themesForever,
  ),
  pathTipsProduct: (
    title: 'Path Tips Forever',
    description: 'Every current and future path tip.',
    asset: SemanticAsset.pathTipsForever,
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
    required this.showMissingPrice,
    required this.enabled,
    required this.onBuy,
  });

  final ProductStatus status;
  final String? note;
  final bool pending, enabled;
  final bool showMissingPrice;
  final ProductDetails? details;
  final void Function(ProductDetails) onBuy;
}

/// A localized price when Play provides one, otherwise a readable status.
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
            : details == null && offer.showMissingPrice
            ? 'Price unavailable'
            : null,
    };
    if (badge != null) {
      return _StateBadge(
        text: badge,
        settled: status != ProductStatus.available,
        wide: prominent,
      );
    }
    if (details == null) return const SizedBox.shrink();
    return GameButton(
      label: details.price,
      cornerRadius: prominent ? GameTokens.smallRadius : null,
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
            PathIcon(PathGlyph.check, size: 16, color: p.route),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: GameText.caption(p)
                  .copyWith(color: settled ? p.route : p.mutedInk),
            ),
          ),
        ],
      ),
    );
    return Semantics(label: text, container: true, child: badge);
  }
}

class _PremiumHero extends StatelessWidget {
  const _PremiumHero({
    required this.info,
    required this.offer,
    this.featured = true,
    super.key,
  });

  final _ProductInfo info;
  final _Offer offer;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final highContrast = _isSignalPalette(p);
    final useGradient = featured && !highContrast;
    final note = offer.status == ProductStatus.available ? offer.note : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(
          GameTokens.outerRadius(GameTokens.smallRadius, GameTokens.spaceMd),
        ),
        color: useGradient ? null : p.cardTop,
        gradient: !useGradient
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
          color: featured
              ? (highContrast
                    ? p.accent
                    : Color.lerp(p.cardEdge, p.accent, .6)!)
              : p.cardEdge,
          width: featured ? 1.5 : 1,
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
                    borderRadius: BorderRadius.circular(GameTokens.smallRadius),
                    border: Border.all(color: p.cardEdge),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(GameTokens.spaceXs),
                    child: SemanticAssetImage(
                      info.asset,
                      size: featured ? 64 : 36,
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
                        child: Text(
                          info.title,
                          style: featured
                              ? GameText.title(p)
                              : GameText.heading(p),
                        ),
                      ),
                      const SizedBox(height: GameTokens.space2xs),
                      Text(info.description, style: GameText.body(p)),
                      if (featured) ...[
                        const SizedBox(height: GameTokens.spaceXs),
                        Wrap(
                          spacing: GameTokens.space2xs,
                          runSpacing: GameTokens.space2xs,
                          children: const [
                            _EntitlementTag(
                              icon: PathGlyph.palette,
                              label: 'Themes',
                            ),
                            _EntitlementTag(
                              icon: PathGlyph.route,
                              label: 'Path tips',
                            ),
                            _EntitlementTag(
                              icon: PathGlyph.blocked,
                              label: 'No banner or exit ads',
                            ),
                          ],
                        ),
                      ],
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

class _EntitlementTag extends StatelessWidget {
  const _EntitlementTag({required this.icon, required this.label});

  final PathGlyph icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: p.quiet,
        borderRadius: BorderRadius.circular(GameTokens.pillRadius),
        border: Border.all(color: p.cardEdge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PathIcon(icon, size: 14, color: p.route),
          const SizedBox(width: 4),
          Flexible(child: Text(label, style: GameText.caption(p))),
        ],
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
                child: SemanticAssetImage(info.asset, size: 36),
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
                      style: GameText.label(p).copyWith(fontSize: 15),
                    ),
                  ),
                  Text(info.description, style: GameText.caption(p)),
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

class _PackBurst extends CustomPainter {
  const _PackBurst();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, 48);
    final light = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x77ffdf78), Color(0x00fff8bb)],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: 78));
    final beam = Path()
      ..lineTo(-7, -78)
      ..lineTo(7, -78)
      ..close();
    for (var i = 0; i < 18; i++) {
      canvas.drawPath(beam, light);
      canvas.rotate(0.34906585);
    }
    canvas.restore();
    for (final (x, y, r) in [
      (-.33, 37.0, 6.0),
      (.31, 55.0, 5.0),
      (.25, 21.0, 3.0),
      (-.26, 67.0, 3.0),
    ]) {
      canvas.save();
      canvas.translate(size.width * (.5 + x), y);
      final spark = Path()..moveTo(0, -r * 1.4);

      canvas.drawPath(
        spark
          ..quadraticBezierTo(0, 0, r, 0)
          ..quadraticBezierTo(0, 0, 0, r * 1.4)
          ..quadraticBezierTo(0, 0, -r, 0)
          ..quadraticBezierTo(0, 0, 0, -r * 1.4),
        Paint()..color = const Color(0xffffea94),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PackBurst oldDelegate) => false;
}
