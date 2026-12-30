import 'package:material_ui/material_ui.dart';

import '../model/app_themes.dart';
import '../model/game_state.dart' show dayKey;
import 'art/game_assets.dart';
import 'game_art.dart';
import 'game_ui.dart';
import 'path_icon.dart';

/// Shared screen-level components. Everything here reads colours from the
/// equipped palette, keeps a 48dp minimum touch target and works at large text
/// scales. Tokens and low-level widgets (`GameCard`, `GameBar`, `GameDialog`,
/// `BalanceChip`, `PricePill`) stay in `game_ui.dart`.

// ---------------------------------------------------------------------------
// Page header
// ---------------------------------------------------------------------------

/// In-body toolbar for pages that already provide their own safe area.
class GamePageHeader extends StatelessWidget {
  const GamePageHeader({
    required this.title,
    this.trailing,
    this.showBack = true,
    super.key,
  });

  final String title;
  final Widget? trailing;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final style = GameText.title(context.palette);
    final heading = Text(title, style: style);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Leave room for Back, the filter and a multi-digit balance.
        final scale = MediaQuery.textScalerOf(context).scale(23) / 23;
        final stacked = constraints.maxWidth < 200 + title.length * 13 * scale;
        final bar = AppBar(
          primary: false,
          automaticallyImplyLeading: false,
          leading: showBack ? pageBackButton(context) : null,
          titleSpacing: 0,
          title: stacked ? null : heading,
          actions: [if (trailing != null) trailing!, const SizedBox(width: 8)],
        );
        if (!stacked) return bar;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            bar,
            Padding(
              padding: const EdgeInsets.only(bottom: GameTokens.spaceXs),
              child: Semantics(header: true, child: heading),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

/// [primary] the one obvious action, [secondary] a supporting action,
/// [rewarded] watching a video for a reward, [tertiary] a text-only action,
/// [purchase] spends coins and shows [GameButton.price].
enum GameButtonVariant { primary, secondary, rewarded, tertiary, purchase }

/// Full-width (by default) action button. At most one [GameButtonVariant.primary]
/// per screen section. Disabled when [onPressed] is null or [loading] is true.
class GameButton extends StatelessWidget {
  const GameButton({
    required this.label,
    required this.onPressed,
    this.variant = GameButtonVariant.primary,
    this.icon,
    this.price,
    this.affordable = true,
    this.loading = false,
    this.cornerRadius,
    this.expand = true,
    this.compact = false,
    this.semanticLabel,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final GameButtonVariant variant;
  final PathGlyph? icon;

  /// Coin price, shown after the label on [GameButtonVariant.purchase]. An
  /// unaffordable purchase stays tappable so the caller can explain why.
  final int? price;
  final bool affordable;
  final bool loading;
  final double? cornerRadius;
  final bool expand;

  /// A 40dp pill for dense rows and cards. The tappable area is still at least
  /// 48dp tall, so the touch target never shrinks.
  final bool compact;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null && !loading;
    final fontSize = compact ? 14.0 : 16.0;
    final largeText = MediaQuery.textScalerOf(context).scale(fontSize) > 20;
    final purchaseBlocked =
        variant == GameButtonVariant.purchase && !affordable;
    final (Color fill, Color ink, Color? border) = switch (variant) {
      GameButtonVariant.primary || GameButtonVariant.purchase
          when enabled && !purchaseBlocked =>
        (p.route, p.onRoute, null),
      GameButtonVariant.rewarded when enabled => (p.accent, p.onAccent, null),
      GameButtonVariant.tertiary => (
        Colors.transparent,
        enabled ? p.route : p.mutedInk,
        null,
      ),
      GameButtonVariant.secondary when enabled => (p.quiet, p.ink, p.cardEdge),
      _ => (p.quiet, p.mutedInk, p.cardEdge),
    };
    final filled =
        enabled &&
        !purchaseBlocked &&
        (variant == GameButtonVariant.primary ||
            variant == GameButtonVariant.purchase);
    final radius = BorderRadius.circular(
      cornerRadius ??
          (expand ? GameCard.innerRadiusOf(context) : null) ??
          GameTokens.pillRadius,
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: ink),
          )
        else if (variant == GameButtonVariant.rewarded)
          PathIcon(PathGlyph.video, size: 24, color: ink)
        else if (icon != null)
          PathIcon(icon, size: 22, color: ink),
        if (label.isNotEmpty &&
            (loading ||
                icon != null ||
                variant == GameButtonVariant.rewarded)) ...[
          const SizedBox(width: GameTokens.spaceXs),
        ],
        if (label.isNotEmpty)
          Flexible(
            child: Text(
              label,
              maxLines: largeText ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          ),
        if (variant == GameButtonVariant.purchase && price != null) ...[
          if (label.isNotEmpty) const SizedBox(width: GameTokens.spaceXs),
          CoinMark(size: compact ? 16 : 18),
          const SizedBox(width: 4),
          Text(
            formatCoins(price!),
            style: GameText.numeric(
              TextStyle(
                color: ink,
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          ),
        ],
      ],
    );
    final spoken =
        semanticLabel ??
        (variant == GameButtonVariant.purchase && price != null
            ? '$label, $price coins'
            : label);
    if (compact) {
      return Semantics(
        button: true,
        enabled: enabled,
        label: spoken,
        excludeSemantics: true,
        onTap: enabled ? onPressed : null,
        child: _fillWidth(
          expand,
          Align(
            widthFactor: expand ? null : 1,
            child: Material(
              color: Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: radius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: !enabled
                    ? null
                    : () {
                        playUiFeedback(context);
                        onPressed!();
                      },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: GameTokens.minTouch,
                    minWidth: GameTokens.minTouch,
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: GameTokens.spaceSm,
                        vertical: GameTokens.space2xs,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        gradient: filled
                            ? LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [p.buttonTop, p.route, p.buttonBottom],
                                stops: const [0, .42, 1],
                              )
                            : null,
                        color: filled ? null : fill,
                        border: border == null
                            ? null
                            : Border.all(color: border),
                      ),
                      child: Center(widthFactor: 1, child: content),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      label: spoken,
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: Align(
        widthFactor: expand ? null : 1,
        heightFactor: 1,
        child: _fillWidth(
          expand,
          Material(
            elevation: filled ? 3 : 0,
            shadowColor: p.route.withValues(alpha: .4),
            surfaceTintColor: Colors.transparent,
            color: filled ? p.route : fill,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: border == null
                  ? BorderSide.none
                  : BorderSide(color: border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: filled
                  ? BoxDecoration(
                      borderRadius: radius,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [p.buttonTop, p.route, p.buttonBottom],
                        stops: const [0, .42, 1],
                      ),
                    )
                  : null,
              child: InkWell(
                onTap: !enabled
                    ? null
                    : () {
                        playUiFeedback(context);
                        onPressed!();
                      },
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: variant == GameButtonVariant.tertiary
                        ? GameTokens.minTouch
                        : GameTokens.buttonHeight,
                    minWidth: GameTokens.minTouch,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GameTokens.spaceMd,
                      vertical: GameTokens.spaceXs,
                    ),
                    child: Center(widthFactor: 1, child: content),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Tightens the width so the whole pill, not just the label, is tappable.
  static Widget _fillWidth(bool expand, Widget child) =>
      expand ? SizedBox(width: double.infinity, child: child) : child;
}

// ---------------------------------------------------------------------------
// Progress and stats
// ---------------------------------------------------------------------------

/// A [GameBar] with a label above it and a value or fraction at the end, for
/// example `Level 12` and `3 / 5`. [value] is 0 to 1.
class GameProgressBar extends StatelessWidget {
  const GameProgressBar({
    required this.value,
    this.label,
    this.valueLabel,
    this.height = 10,
    super.key,
  });

  final double value;
  final String? label;
  final String? valueLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final percent = (value.clamp(0.0, 1.0) * 100).round();
    return Semantics(
      label: label,
      value: valueLabel ?? '$percent percent',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null || valueLabel != null) ...[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: GameTokens.spaceXs,
              runSpacing: GameTokens.space2xs,
              children: [
                if (label != null) Text(label!, style: GameText.caption(p)),
                if (valueLabel != null)
                  Text(valueLabel!, style: GameText.numeric(GameText.label(p))),
              ],
            ),
            const SizedBox(height: 6),
          ],
          GameBar(value: value, height: height),
        ],
      ),
    );
  }
}

/// Progress as [total] equal segments, [filled] of them lit. Falls back to a
/// continuous [GameBar] above [maxSegments] so large ranks stay readable.
class SegmentIndicator extends StatelessWidget {
  const SegmentIndicator({
    required this.filled,
    required this.total,
    this.height = 6,
    this.maxSegments = 12,
    this.semanticLabel,
    super.key,
  });

  final int filled;
  final int total;
  final double height;
  final int maxSegments;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lit = filled.clamp(0, total);
    final Widget body;
    if (total > maxSegments || total <= 0) {
      body = GameBar(value: total <= 0 ? 0 : lit / total, height: height);
    } else {
      body = Row(
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  color: i < lit ? p.route : p.track,
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ],
        ],
      );
    }
    return Semantics(
      label: semanticLabel ?? '$lit of $total',
      excludeSemantics: true,
      child: body,
    );
  }
}

/// One value in a [StatGroupCard].
class StatItem {
  const StatItem({
    required this.value,
    required this.label,
    this.asset,
    this.icon,
    this.highlight = false,
    this.rewardDelta = 0,
    this.rewardAnimationId = 0,
  });

  final String value;
  final String label;
  final SemanticAsset? asset;
  final PathGlyph? icon;

  /// Marks a new best or other notable value with the route colour.
  final bool highlight;
  final int rewardDelta;
  final int rewardAnimationId;
}

/// One compact horizontal card holding two to four related values separated
/// by hairline dividers, for results and profile summaries. Replaces a row of
/// separate stat tiles. Digits are tabular.
class StatGroupCard extends StatelessWidget {
  const StatGroupCard({required this.items, super.key});

  final List<StatItem> items;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GameCard(
      padding: const EdgeInsets.symmetric(
        horizontal: GameTokens.spaceSm,
        vertical: GameTokens.spaceXs,
      ),
      semanticLabel: items.map((i) => '${i.label}, ${i.value}').join('. '),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GameTokens.spaceXs,
                  ),
                  child: VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: p.cardEdge,
                  ),
                ),
              Expanded(child: _StatGroupItem(items[i])),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatGroupItem extends StatelessWidget {
  const _StatGroupItem(this.item);
  final StatItem item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final centered = item.asset == null && item.icon == null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (item.asset != null) ...[
          SemanticAssetImage(item.asset!, size: 26),
          const SizedBox(width: GameTokens.spaceXs),
        ] else if (item.icon != null) ...[
          PathIcon(item.icon, size: 22, color: p.route),
          const SizedBox(width: GameTokens.spaceXs),
        ],
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: centered
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: centered ? Alignment.center : Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.value,
                      maxLines: 1,
                      style: GameText.numeric(
                        GameText.heading(p).copyWith(
                          color: item.highlight ? p.route : p.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (item.rewardDelta > 0) ...[
                      const SizedBox(width: GameTokens.space2xs),
                      _AnimatedRewardDelta(item: item, palette: p),
                    ],
                  ],
                ),
              ),
              Text(
                item.label,
                textAlign: centered ? TextAlign.center : TextAlign.start,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GameText.caption(p),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AnimatedRewardDelta extends StatelessWidget {
  const _AnimatedRewardDelta({required this.item, required this.palette});

  final StatItem item;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey('stat-reward-${item.rewardAnimationId}'),
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 1600),
    curve: Curves.linear,
    builder: (context, progress, child) => Opacity(
      opacity: MediaQuery.disableAnimationsOf(context)
          ? 1
          : (1 - ((progress - .8) / .2).clamp(0, 1)),
      child: Transform.translate(
        offset: Offset(0, -8 * progress),
        child: Transform.scale(
          scale: .78 + .22 * Curves.easeOutBack.transform(progress),
          child: child,
        ),
      ),
    ),
    child: Semantics(
      liveRegion: true,
      label: '+${item.rewardDelta} bonus coins',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.route,
            borderRadius: BorderRadius.circular(GameTokens.pillRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GameTokens.spaceXs,
              vertical: 2,
            ),
            child: Text(
              '+${item.rewardDelta}',
              style: GameText.numeric(
                GameText.caption(
                  palette,
                ).copyWith(color: palette.onRoute, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Achievement banner
// ---------------------------------------------------------------------------

/// A newly unlocked achievement with a direct route to the earned list.
class AchievementBanner extends StatelessWidget {
  const AchievementBanner({
    required this.title,
    required this.description,
    required this.asset,
    required this.onTap,
    super.key,
  });

  final String title, description;
  final SemanticAsset asset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GameCard(
      onTap: onTap,
      selected: true,
      semanticLabel: '$title. $description',
      padding: const EdgeInsets.all(GameTokens.spaceSm),
      child: Row(
        children: [
          SemanticAssetImage(asset, size: 44),
          const SizedBox(width: GameTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: GameText.heading(p)),
                Text(description, style: GameText.caption(p)),
              ],
            ),
          ),
          PathIcon(PathGlyph.chevron, color: p.route),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Result navigation and scaffold
// ---------------------------------------------------------------------------

/// The action area of an end-of-round screen: one full-width [primary] action
/// and, below it, compact [secondary] actions side by side (two per line, one
/// per line at very large text). Used by Campaign, Daily and Time Attack.
class ResultNavigation extends StatelessWidget {
  const ResultNavigation({
    required this.primary,
    this.secondary = const [],
    this.centeredAction,
    super.key,
  });

  final Widget primary;

  /// Build these with `GameButton(compact: true, variant: secondary)`.
  final List<Widget> secondary;
  final Widget? centeredAction;

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(14) > 19;
    final perLine = large ? 1 : 2;
    final inline = !large && secondary.length == 2 && centeredAction != null;
    final lines = <List<Widget>>[
      for (var i = 0; i < secondary.length; i += perLine)
        secondary.sublist(i, (i + perLine).clamp(0, secondary.length)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        primary,
        for (final line in lines) ...[
          const SizedBox(height: GameTokens.gap),
          if (line.length == 1 && perLine == 2)
            FractionallySizedBox(
              widthFactor: .5,
              alignment: Alignment.center,
              child: line.single,
            )
          else
            Row(
              children: [
                for (var i = 0; i < line.length; i++) ...[
                  if (i > 0) const SizedBox(width: GameTokens.gap),
                  if (inline && i == 1) ...[
                    centeredAction!,
                    const SizedBox(width: GameTokens.gap),
                  ],
                  Expanded(child: line[i]),
                ],
              ],
            ),
        ],
        if (centeredAction case final action? when !inline) ...[
          const SizedBox(height: GameTokens.gap),
          Center(child: action),
        ],
      ],
    );
  }
}

/// Layout for end-of-round screens (level complete, Daily, Time Attack).
///
/// Composition: a celebratory group ([hero], [title], [subtitle]) and a
/// results group ([summary], [rewards]) stay together above the pinned
/// [navigation], so the screen reads as one balanced
/// moment instead of content stuck to the top and buttons stuck to the
/// bottom. The content takes its height from its children and scrolls when
/// it does not fit (small phones, large text, many achievements); the
/// navigation stays reachable.
class ResultsScaffold extends StatelessWidget {
  const ResultsScaffold({
    required this.title,
    required this.navigation,
    this.subtitle,
    this.hero,
    this.summary,
    this.rewards,
    this.compactResults = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? hero;
  final Widget? summary;
  final Widget? rewards;

  /// Keeps longer campaign reward stacks closer to their summary card.
  final bool compactResults;

  /// Usually a [ResultNavigation].
  final Widget navigation;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    const padding = EdgeInsets.fromLTRB(
      GameTokens.margin,
      GameTokens.spaceSm,
      GameTokens.margin,
      GameTokens.spaceXs,
    );
    final celebration = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hero != null) ...[
          Center(child: hero),
          const SizedBox(height: GameTokens.spaceSm),
        ],
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style:
                compactResults &&
                    (MediaQuery.textScalerOf(context).scale(14) > 18 ||
                        MediaQuery.sizeOf(context).height < 600)
                ? GameText.heading(p)
                : GameText.display(p),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: GameTokens.space2xs),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: GameText.body(p).copyWith(color: p.ink),
          ),
        ],
      ],
    );
    final results = summary == null && rewards == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (summary != null) summary!,
              if (summary != null && rewards != null)
                SizedBox(
                  height: compactResults
                      ? GameTokens.spaceXs
                      : GameTokens.spaceSm,
                ),
              if (rewards != null) rewards!,
            ],
          );
    final actions = compactResults
        ? GameCard(
            color: p.surface,
            padding: const EdgeInsets.all(GameTokens.spaceXs),
            child: navigation,
          )
        : navigation;
    return LayoutBuilder(
      builder: (context, constraints) {
        final window = constraints.biggest;
        if (window.width >= 740 && window.width > window.height) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: GameTokens.contentWidth * 2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: padding,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          celebration,
                          if (summary != null) ...[
                            const SizedBox(height: GameTokens.spaceSm),
                            summary!,
                          ],
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      primary: false,
                      padding: padding,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (rewards != null) ...[
                            rewards!,
                            const SizedBox(height: GameTokens.spaceSm),
                          ],
                          actions,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: GameTokens.contentWidth,
            ),
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: padding,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: box.maxHeight > padding.vertical
                              ? box.maxHeight - padding.vertical
                              : 0,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            celebration,
                            if (results != null) ...[
                              SizedBox(
                                height: compactResults
                                    ? GameTokens.spaceSm
                                    : GameTokens.spaceMd,
                              ),
                              results,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: window.height * .4),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        GameTokens.margin,
                        GameTokens.spaceXs,
                        GameTokens.margin,
                        GameTokens.spaceSm,
                      ),
                      child: actions,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Cosmetic grid card
// ---------------------------------------------------------------------------

/// [locked] costs coins, [owned] can be equipped, [equipped] is in use.
enum CosmeticStatus { locked, owned, equipped }

/// Number of grid columns for [CosmeticGridCard]: three above 450dp at the
/// default text scale, two when the width is narrower or text is large.
int cosmeticColumns(BuildContext context, double width) {
  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return width >= 450 && scale <= 1.15 ? 3 : 2;
}

/// Grid height for one [CosmeticGridCard] cell of [cellWidth]. It grows with
/// the text scale, so nothing is clipped at large text.
double cosmeticExtent(BuildContext context, double cellWidth) {
  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return cellWidth * .86 + 112 * scale.clamp(1.0, 2.0);
}

/// The one grid card for Themes and Path tips: a preview, the name, optional
/// [meta], and a single compact control. Tapping the preview calls
/// [onPreview] and never equips or buys. [onAction] equips an owned item or
/// buys (and equips) a locked one.
class CosmeticGridCard extends StatelessWidget {
  const CosmeticGridCard({
    required this.name,
    required this.preview,
    required this.status,
    required this.onPreview,
    required this.onAction,
    this.onUpgrade,
    this.price = 0,
    this.affordable = true,
    this.meta,
    super.key,
  });

  final String name;
  final Widget preview;
  final CosmeticStatus status;
  final VoidCallback onPreview;

  /// Null disables the control, for example while a purchase is in flight.
  final VoidCallback? onAction, onUpgrade;
  final int price;
  final bool affordable;
  final String? meta;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GameCard(
      selected: status == CosmeticStatus.equipped,
      padding: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 110;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Preview $name',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onPreview,
                    child: preview,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: GameText.label(p).copyWith(fontWeight: FontWeight.w800),
              ),
              if (meta != null)
                Text(
                  meta!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GameText.caption(p),
                ),
              const SizedBox(height: 6),
              if (onUpgrade != null)
                _ThemeActions(
                  name: name,
                  equipped: status == CosmeticStatus.equipped,
                  onEquip: onAction,
                  onUpgrade: onUpgrade!,
                )
              else
                switch (status) {
                  CosmeticStatus.equipped => GameButton(
                    label: 'Equipped',
                    compact: true,
                    variant: GameButtonVariant.secondary,
                    onPressed: null,
                    semanticLabel: '$name equipped',
                  ),
                  CosmeticStatus.owned => GameButton(
                    label: 'Equip',
                    compact: true,
                    variant: GameButtonVariant.secondary,
                    onPressed: onAction,
                    semanticLabel: 'Equip $name',
                  ),
                  CosmeticStatus.locked => GameButton(
                    label: narrow ? '' : 'Buy',
                    compact: true,
                    variant: GameButtonVariant.purchase,
                    price: price,
                    affordable: affordable,
                    onPressed: onAction,
                    semanticLabel: 'Buy and equip $name for $price coins',
                  ),
                },
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Weekly calendar cell
// ---------------------------------------------------------------------------

/// [done] a played day, [frozen] a day saved by a streak freeze, [today] the
/// day to play now, [recovered] a missed day made up later (it does not add a
/// streak day), [missed] a past day without play, [upcoming] a future day.
enum WeeklyCellState { done, frozen, recovered, today, missed, upcoming }

/// One day in the weekly streak row. [weekday] is a short label such as `Mon`.
class WeeklyCalendarCell extends StatelessWidget {
  const WeeklyCalendarCell({
    required this.weekday,
    required this.state,
    required this.date,
    required this.isToday,
    super.key,
  });

  final String weekday;
  final WeeklyCellState state;
  final DateTime date;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (Color fill, Color ink, Color edge) = switch (state) {
      WeeklyCellState.done => (p.route, p.onRoute, p.route),
      WeeklyCellState.frozen => (p.quiet, p.ink, p.route),
      WeeklyCellState.recovered => (p.quiet, p.ink, p.route),
      WeeklyCellState.today => (p.surface, p.ink, p.route),
      WeeklyCellState.missed => (p.quiet, p.mutedInk, p.cardEdge),
      WeeklyCellState.upcoming => (Colors.transparent, p.mutedInk, p.cardEdge),
    };
    final status = switch (state) {
      WeeklyCellState.done => 'Completed',
      WeeklyCellState.frozen => 'saved by a freeze',
      WeeklyCellState.recovered => 'recovered, does not add a streak day',
      WeeklyCellState.today => 'No completion recorded',
      WeeklyCellState.missed => 'No completion recorded',
      WeeklyCellState.upcoming => 'Upcoming',
    };
    final dateText = Text(
      '${date.day}',
      style: GameText.numeric(
        TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w800),
      ),
    );
    // Keep the date and its status in a vertical layout. A corner badge made
    // the check mark collide with two-digit dates on narrow calendar cells.
    final Widget mark = switch (state) {
      WeeklyCellState.done => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          dateText,
          PathIcon(PathGlyph.check, size: 13, color: ink),
        ],
      ),
      WeeklyCellState.frozen => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          dateText,
          SemanticAssetImage(SemanticAsset.freeze, size: 12),
        ],
      ),
      WeeklyCellState.recovered => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          dateText,
          PathIcon(PathGlyph.history, size: 13, color: ink),
        ],
      ),
      _ => dateText,
    };
    return Semantics(
      label: '${dayKey(date)}, ${isToday ? 'today, ' : ''}$status',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(weekday, style: GameText.caption(p)),
          const SizedBox(height: GameTokens.space2xs),
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fill,
              border: Border.all(
                color: edge,
                width: state == WeeklyCellState.today ? 2.5 : 1.5,
              ),
            ),
            child: mark,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Checkpoint indicator
// ---------------------------------------------------------------------------

enum CheckpointState { reached, current, upcoming }

/// A numbered checkpoint dot, as shown on the board and in tutorials and
/// progress strips. The current checkpoint is filled with the accent colour so
/// it reads without relying on the route colour alone.
class CheckpointIndicator extends StatelessWidget {
  const CheckpointIndicator({
    required this.number,
    this.state = CheckpointState.upcoming,
    this.size = 32,
    super.key,
  });

  final int number;
  final CheckpointState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (Color fill, Color ink, Color edge) = switch (state) {
      CheckpointState.reached => (p.route, p.onRoute, p.route),
      CheckpointState.current => (p.accent, p.onAccent, p.ink),
      CheckpointState.upcoming => (p.tile, p.ink, p.cardEdge),
    };
    final status = switch (state) {
      CheckpointState.reached => 'reached',
      CheckpointState.current => 'next',
      CheckpointState.upcoming => 'not reached',
    };
    return Semantics(
      label: 'Checkpoint $number, $status',
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: Border.all(
            color: edge,
            width: state == CheckpointState.current ? 2.5 : 1.5,
          ),
        ),
        child: Text(
          '$number',
          style: GameText.numeric(
            TextStyle(
              color: ink,
              fontSize: size * .44,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty, loading and error states
// ---------------------------------------------------------------------------

enum _PanelKind { empty, loading, error }

/// Centered panel for the three non-content states of a screen or section.
/// Use [GameStatePanel.empty] when there is nothing to show yet,
/// [GameStatePanel.loading] while data is on its way, and
/// [GameStatePanel.error] when something failed and the player can retry.
class GameStatePanel extends StatelessWidget {
  const GameStatePanel.empty({
    required this.title,
    this.message,
    this.asset,
    this.actionLabel,
    this.onAction,
    super.key,
  }) : _kind = _PanelKind.empty;

  const GameStatePanel.loading({this.title = 'Loading', super.key})
    : message = null,
      asset = null,
      actionLabel = null,
      onAction = null,
      _kind = _PanelKind.loading;

  const GameStatePanel.error({
    required this.title,
    this.message,
    this.actionLabel = 'Try again',
    this.onAction,
    super.key,
  }) : asset = null,
       _kind = _PanelKind.error;

  final String title;
  final String? message;
  final SemanticAsset? asset;
  final String? actionLabel;
  final VoidCallback? onAction;
  final _PanelKind _kind;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final Widget lead = switch (_kind) {
      _PanelKind.loading => SizedBox.square(
        dimension: 36,
        child: CircularProgressIndicator(strokeWidth: 3.5, color: p.route),
      ),
      _PanelKind.error => PathIcon(
        PathGlyph.error,
        size: 48,
        color: p.rejection,
      ),
      _PanelKind.empty =>
        asset == null
            ? PathIcon(PathGlyph.inbox, size: 48, color: p.mutedInk)
            : SemanticAssetImage(asset!, size: 72),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GameTokens.spaceLg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Semantics(
            container: true,
            liveRegion: _kind != _PanelKind.empty,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                lead,
                const SizedBox(height: GameTokens.spaceMd),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: GameText.heading(p),
                ),
                if (message != null) ...[
                  const SizedBox(height: GameTokens.space2xs),
                  Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: GameText.body(p),
                  ),
                ],
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: GameTokens.spaceMd),
                  GameButton(
                    label: actionLabel!,
                    onPressed: onAction,
                    variant: _kind == _PanelKind.error
                        ? GameButtonVariant.primary
                        : GameButtonVariant.secondary,
                    expand: false,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Standard dialog
// ---------------------------------------------------------------------------

/// The standard confirmation dialog: [GameDialog] with a primary confirm
/// button and a tertiary cancel. Resolves to true when confirmed, false when
/// cancelled and false when dismissed. Omit [cancelLabel] for an
/// acknowledgement-only dialog.
Future<bool> showStandardDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? body,
  String? cancelLabel = 'Cancel',
  Widget? art,
  Widget? content,
  bool barrierDismissible = true,
}) async {
  final result = await showGameDialog<bool>(
    context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) => GameDialog(
      art: art,
      title: title,
      body: body,
      actions: [
        if (cancelLabel != null)
          GameButton(
            label: cancelLabel,
            variant: GameButtonVariant.tertiary,
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
        GameButton(
          label: confirmLabel,
          expand: false,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: content,
    ),
  );
  return result ?? false;
}

class _ThemeActions extends StatelessWidget {
  const _ThemeActions({
    required this.name,
    required this.equipped,
    required this.onEquip,
    required this.onUpgrade,
  });
  final String name;
  final bool equipped;
  final VoidCallback? onEquip;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = GameText.label(p)
        .copyWith(fontWeight: FontWeight.w800, fontSize: 13);
    Widget action(
      String label,
      VoidCallback? tap,
      Color background,
      Color ink, {
      bool check = false,
    }) => Semantics(
      button: true,
      label: check ? '$name equipped' : '$label $name',
      enabled: tap != null,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: tap,
          child: ExcludeSemantics(
            child: Container(
              height: 48,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: check
                  ? PathIcon(PathGlyph.check, color: ink)
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, style: style.copyWith(color: ink)),
                    ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: action(
            'Equip',
            equipped ? null : onEquip,
            equipped ? p.route : p.quiet,
            equipped ? p.onRoute : p.ink,
            check: equipped,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          flex: 7,
          child: action('Upgrade', onUpgrade, Colors.transparent, p.route),
        ),
      ],
    );
  }
}
