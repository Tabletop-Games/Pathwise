import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../logic/billing_service.dart';
import '../logic/connectivity_service.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy.dart';
import '../model/journey.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import 'components/puzzle_board.dart';
import 'components/tip_art.dart';

class CompletionBonus extends StatefulWidget {
  const CompletionBonus(this.model, {this.onRewardFlowFinished, super.key});
  final AppModel model;
  final VoidCallback? onRewardFlowFinished;

  @override
  State<CompletionBonus> createState() => _CompletionBonusState();
}

class _CompletionBonusState extends State<CompletionBonus>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _track = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1750),
  );
  bool _busy = false;
  String? _message;
  var _visiblePosition = 0.0;
  var _reduced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    _updateMotion(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _updateMotion(state);

  void _updateMotion(AppLifecycleState? state) {
    if (!_reduced &&
        widget.model.selectedMultiplier == null &&
        widget.model.canMultiplyCompletion &&
        (state == null || state == AppLifecycleState.resumed)) {
      if (!_track.isAnimating) {
        _track.repeat(reverse: true);
      }
    } else {
      _track.stop();
    }
  }

  bool get _current =>
      mounted &&
      ModalRoute.isCurrentOf(context) == true &&
      widget.model.canMultiplyCompletion;

  Future<void> _claim(AdService ads) async {
    final model = widget.model;
    final bonusBefore = model.completionBonusCoins;
    if (model.selectedMultiplier == null) {
      model.selectCompletionMultiplier(accessibleMultiplier);
    }
    final reward = model.completionRewardCallback();
    if (_busy || reward == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    var shown = false;
    var attempted = false;
    try {
      if (model.onlineReady && _current && !ads.videoReady) {
        await ads.prepareRewardVideo(
          RewardPlacement.coins,
          canPresent: () => _current && model.onlineReady,
        );
      }
      if (model.onlineReady && _current && ads.videoReady) {
        attempted = true;
        shown = await ads.watchVideo(
          reward,
          waitForReward: true,
          canPresent: () => _current && model.onlineReady,
        );
      }
    } finally {
      if (mounted) {
        if (model.completionBonusCoins > bonusBefore) {
          widget.onRewardFlowFinished?.call();
        }
        setState(() {
          _busy = false;
          _message = shown
              ? null
              : attempted
              ? 'Ad not completed. Try again or continue.'
              : 'Video unavailable. Try again or continue.';
        });
      }
    }
  }

  void _stopAtCurrent() {
    final model = widget.model;
    if (model.selectedMultiplier != null) return;
    _track.stop();
    _track.value = _visiblePosition;
    model.selectCompletionMultiplier(multiplierAt(_visiblePosition));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _track.dispose();
    super.dispose();
  }

  static const _curve = _MultiplierGlideCurve();

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final palette = context.palette;
    final collected = model.completionBonusCoins;
    if (collected > 0) {
      // Collected: no track, heading or ad button, and no leftover space.
      final multiplier = model.completionCoins > 0
          ? collected ~/ model.completionCoins + 1
          : model.selectedMultiplier ?? accessibleMultiplier;
      return _BonusCard(
        child: Semantics(
          liveRegion: true,
          child: Row(
            children: [
              const CoinMark(size: 20),
              const SizedBox(width: GameTokens.spaceXs),
              Expanded(
                child: Text(
                  '$multiplier× bonus collected! '
                  '$collected extra ${collected == 1 ? 'coin' : 'coins'} added.',
                  style: GameText.numeric(GameText.label(palette)),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (!model.canMultiplyCompletion) return const SizedBox.shrink();
    final ads = context.read<AdService>();
    final selected = model.selectedMultiplier;
    final mult = selected ?? accessibleMultiplier;
    final extra = economy.completionBonusCoins(
      mult,
      coins: model.completionCoins,
    );
    final buying = context.watch<BillingService>().buying;
    final stopped = selected != null || _reduced;
    return _BonusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Coin bonus',
                        style: GameText.heading(palette),
                      ),
                    ),
                    Text(
                      stopped
                          ? '$mult× your coins · +$extra'
                          : 'Aim for the 4× center',
                      style: GameText.caption(palette),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: GameTokens.spaceXs),
              if (!stopped)
                GameButton(
                  label: 'Stop',
                  compact: true,
                  expand: false,
                  variant: GameButtonVariant.secondary,
                  onPressed: _stopAtCurrent,
                )
              else
                GameButton(
                  label: _busy ? 'Preparing…' : 'Watch ad',
                  compact: true,
                  expand: false,
                  variant: GameButtonVariant.rewarded,
                  loading: _busy,
                  onPressed: _busy || buying ? null : () => _claim(ads),
                ),
            ],
          ),
          if (!_reduced) ...[
            const SizedBox(height: GameTokens.space2xs),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: selected == null ? _stopAtCurrent : null,
              child: AnimatedBuilder(
                animation: _track,
                builder: (context, _) {
                  if (selected == null) {
                    _visiblePosition = _curve.transform(_track.value);
                  }
                  return _MultiplierTrack(
                    _visiblePosition,
                    stopped: selected != null,
                    palette: palette,
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: GameTokens.space2xs),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: GameTokens.space2xs),
              child: Text(_message!, style: GameText.caption(palette)),
            ),
        ],
      ),
    );
  }
}

class _BonusCard extends StatelessWidget {
  const _BonusCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      GameCard(padding: const EdgeInsets.all(10), child: child);
}

class _MultiplierTrack extends StatelessWidget {
  const _MultiplierTrack(
    this.position, {
    required this.stopped,
    required this.palette,
  });
  final double position;
  final bool stopped;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final active = multiplierRegions.indexWhere((zone) => position <= zone.$1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // Use the same boundaries as the payout calculation, including at 4×.
        return SizedBox(
          height: 76,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _BonusRail(
                      palette,
                      active,
                      stopped,
                      MediaQuery.textScalerOf(context).scale(18),
                    ),
                    child: Stack(
                      children: [
                        for (final (i, region) in multiplierRegions.indexed)
                          Positioned(
                            left:
                                width *
                                (i == 0 ? 0 : multiplierRegions[i - 1].$1),
                            right: width * (1 - region.$1),
                            top: 28,
                            bottom: 6,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${region.$2}×',
                                    key: ValueKey('bonus-zone-$i'),
                                    style: TextStyle(
                                      color: multiplierColors(
                                        palette,
                                        region.$2,
                                        selected: stopped && i == active,
                                      ).ink,
                                      fontWeight: FontWeight.w900,
                                      fontSize: region.$2 == 4 ? 21 : 18,
                                      height: 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: width * position - 14,
                top: 0,
                child: const SizedBox(
                  key: ValueKey('multiplier-pointer'),
                  width: 28,
                  height: 34,
                  child: CustomPaint(
                    painter: _CoinPin(),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: CoinMark(size: 25),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Enamel inlays sit in a bronze channel. Only the pin moves between zones.
class _BonusRail extends CustomPainter {
  const _BonusRail(this.palette, this.active, this.stopped, this.labelSize);
  final double labelSize;
  final BoardPalette palette;
  final int active;
  final bool stopped;

  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    final paint = Paint();
    const bronze = Color(0xff583315);
    const gold = Color(0xffffd477);
    const shine = Color(0xfffff5bf);
    final rail = RRect.fromRectAndRadius(
      Rect.fromLTRB(0, 27, w, 72),
      const Radius.circular(23),
    );
    c.drawRRect(rail.shift(const Offset(0, 3)), paint..color = bronze);
    c.drawRRect(
      rail,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [shine, Color(0xffc9893f), gold, Color(0xffa96626)],
        ).createShader(rail.outerRect),
    );
    c.drawRRect(rail.deflate(2), paint..color = const Color(0xff34261f));
    double left = 0;
    for (final (i, zone) in multiplierRegions.indexed) {
      final right = w * zone.$1;
      final jackpot = zone.$2 == 4;
      final lit = i == active;
      final scheme = multiplierColors(
        palette,
        zone.$2,
        selected: stopped && lit,
      );
      final rect = Rect.fromLTRB(
        left + (i == 0 ? 4 : 1),
        jackpot ? 24 : 31,
        right - (i == 4 ? 4 : 1),
        jackpot ? 74 : 68,
      );
      final shape = RRect.fromRectAndCorners(
        rect,
        topLeft: Radius.circular(i == 0 ? 20 : 5),
        bottomLeft: Radius.circular(i == 0 ? 20 : 5),
        topRight: Radius.circular(i == 4 ? 20 : 5),
        bottomRight: Radius.circular(i == 4 ? 20 : 5),
      );
      if (jackpot || lit) {
        c.drawRRect(shape.inflate(1.3), paint..color = lit ? shine : bronze);
      }
      c.drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: scheme.gradient,
          ).createShader(rect),
      );
      if (lit && !stopped) c.drawRRect(shape, paint..color = scheme.tint);
      c.save();
      c.clipRRect(shape);
      c.drawRRect(
        shape.shift(const Offset(0, 2)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white.withValues(alpha: .38),
      );
      c.drawRRect(
        shape.shift(const Offset(0, -2)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.black.withValues(alpha: .20),
      );
      if (jackpot) {
        for (final y in [rect.top + 8, rect.bottom - 8]) {
          final x = rect.center.dx;
          c.drawPath(
            Path()
              ..moveTo(x - 4, y)
              ..lineTo(x, y - 3)
              ..lineTo(x + 4, y)
              ..lineTo(x, y + 3)
              ..close(),
            paint..color = bronze,
          );
        }
      } else if (rect.width > 44 + 1.25 * labelSize) {
        final dir = i < 2 ? 1.0 : -1.0;
        final x = rect.center.dx - dir * (rect.width / 2 - 12);
        for (final dx in [0.0, 5.0]) {
          final a = x + dir * dx;
          c.drawPath(
            Path()
              ..moveTo(a, 44)
              ..lineTo(a + dir * 3, 49)
              ..lineTo(a, 54),
            Paint()
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = scheme.ink.withValues(alpha: .38),
          );
        }
      }
      c.restore();
      if (lit) {
        c.drawRRect(
          shape.deflate(1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = shine,
        );
      }
      left = right;
    }
  }

  @override
  bool shouldRepaint(_BonusRail old) =>
      old.labelSize != labelSize ||
      old.active != active ||
      old.stopped != stopped ||
      old.palette != palette;
}

class _CoinPin extends CustomPainter {
  const _CoinPin();
  @override
  void paint(Canvas c, Size size) {
    final pin = Path()
      ..moveTo(3, 18)
      ..lineTo(14, 34)
      ..lineTo(25, 18)
      ..close();
    c.drawPath(pin, Paint()..color = const Color(0xffffd86e));
    c.drawPath(
      pin,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xff482717),
    );
    c.drawCircle(
      const Offset(14, 12.5),
      12.7,
      Paint()..color = const Color(0xff673512),
    );
  }

  @override
  bool shouldRepaint(_CoinPin old) => false;
}

/// Keep the label readable across the whole gradient and moving highlight.
({List<Color> gradient, Color ink, Color tint}) multiplierColors(
  BoardPalette palette,
  int multiplier, {
  required bool selected,
}) {
  final isJackpot = multiplier == 4;
  final colors = isJackpot
      ? const [Color(0xffffeb91), Color(0xffffb935)]
      : selected
      ? [palette.buttonTop, palette.buttonBottom]
      : multiplier == 3
      ? const [Color(0xff187065), Color(0xff09443f)]
      : const [Color(0xff30566a), Color(0xff182f46)];
  return (
    gradient: colors,
    ink: isJackpot
        ? const Color(0xff432508)
        : selected
        ? palette.onRoute
        : Colors.white,
    tint: const Color(0x16000000),
  );
}

class _MultiplierGlideCurve extends Curve {
  const _MultiplierGlideCurve();

  // Smooth C1 endpoint deceleration over outer 10% of each half-cycle
  // (velocity = 0 at t=0 and t=1, constant 1.111x glide across 3x/4x/3x).
  static const _d = 0.10;
  static const _v = 1.0 / (1.0 - _d);

  @override
  double transformInternal(double t) {
    if (t <= _d) return 0.5 * _v / _d * t * t;
    if (t >= 1.0 - _d) {
      final r = 1.0 - t;
      return 1.0 - 0.5 * _v / _d * r * r;
    }
    return _v * (t - 0.5 * _d);
  }
}

/// Progressive bottom-to-top reveal of the upcoming mystery collectible.
class ProgressiveDiscoveryArt extends StatelessWidget {
  const ProgressiveDiscoveryArt({
    required this.item,
    required this.palette,
    required this.progress,
    this.size = 96,
    super.key,
  });

  final String item;
  final BoardPalette palette;
  final double progress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final parsed = Discovery(0, item);
    final tip = parsed.tip;
    final theme = parsed.theme;
    final boost = parsed.boost;
    final themePreviewRadius = BorderRadius.circular(size * .14);
    final shadowColor = Color.lerp(palette.tile, palette.ink, .28)!;
    final (topFrac, bottomFrac) = tip != null
        ? (tipVisibleVerticalBounds[tip] ?? (0.02, 0.98))
        : (0.04, 0.96);
    final Widget revealed = tip != null
        ? TipArtwork(tip: tip, palette: palette)
        : boost != null
        ? SemanticAssetImage(semanticAssetForBoost(boost), size: size)
        : theme != null
        ? ClipRRect(
            borderRadius: themePreviewRadius,
            child: LevelOneBoardPreview(palette: BoardPalette.palettes[theme]!),
          )
        : SemanticAssetImage(SemanticAsset.coinPackSilver, size: size);
    final Widget silhouette = tip != null
        ? TipArtwork(tip: tip, palette: palette, concealed: true)
        : theme != null
        ? ClipRRect(
            borderRadius: themePreviewRadius,
            child: ColoredBox(
              color: shadowColor,
              child: const SizedBox.expand(),
            ),
          )
        : ColorFiltered(
            colorFilter: ColorFilter.mode(shadowColor, BlendMode.srcATop),
            child: revealed,
          );
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  (clamped >= 1 ? palette.accent : palette.route).withValues(
                    alpha: clamped >= 1
                        ? (palette.dark ? .34 : .24)
                        : (palette.dark ? .20 : .12),
                  ),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          Padding(padding: EdgeInsets.all(size * .08), child: silhouette),
          if (clamped > 0)
            Padding(
              padding: EdgeInsets.all(size * .08),
              child: clamped >= 1
                  ? revealed
                  : ShaderMask(
                      // A soft leading edge instead of a hard rectangular
                      // clip, so the reveal never shows a straight seam.
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) {
                        final edge =
                            bottomFrac - (bottomFrac - topFrac) * clamped;
                        final lead = (edge - .07).clamp(0.0, 1.0).toDouble();
                        final tail = (edge + .07).clamp(0.0, 1.0).toDouble();
                        return LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [lead, tail],
                          colors: const [Colors.transparent, Colors.white],
                          tileMode: TileMode.clamp,
                        ).createShader(rect);
                      },
                      child: revealed,
                    ),
            ),
        ],
      ),
    );
  }
}

/// Compact horizontal mystery-discovery progress for the level-complete screen:
/// a small masked artwork with stable bounds, the percentage, a bar and one
/// short line. A freshly earned discovery is shown by [DiscoveryRow] instead.
class MysteryDiscoveryCard extends StatelessWidget {
  const MysteryDiscoveryCard({
    required this.model,
    required this.palette,
    super.key,
  });

  final AppModel model;
  final BoardPalette palette;

  static const double _art = 56;

  @override
  Widget build(BuildContext context) {
    final start = (model.discoveryStartPercent ?? model.discoveryPercent) / 100;
    final end = model.discoveryPercent / 100;
    return TweenAnimationBuilder<double>(
      key: ValueKey(
        'discovery-${model.activeId?.level}-${model.discoveryPercent}',
      ),
      tween: Tween(begin: start, end: end),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
      builder: (context, progress, _) {
        final percent = (progress * 100).round();
        final clears = model.discoveryPercent * discoveryInterval ~/ 100;
        final left = discoveryInterval - clears;
        final text = left == discoveryInterval
            ? 'A new mystery starts. Clear $left levels to reveal it.'
            : left == 1
            ? 'One more level reveals it.'
            : '$left more levels reveal it.';
        return GameCard(
          padding: const EdgeInsets.all(10),
          semanticLabel: 'Mystery discovery, $percent percent. $text',
          child: Row(
            children: [
              SizedBox.square(
                dimension: _art,
                child: ProgressiveDiscoveryArt(
                  item: model.upcomingDiscoveryItem,
                  palette: palette,
                  progress: progress,
                  size: _art,
                ),
              ),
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
                            'Mystery discovery',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GameText.label(palette),
                          ),
                        ),
                        Text(
                          '$percent%',
                          style: GameText.numeric(GameText.label(palette)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    GameBar(value: progress, height: 6),
                    const SizedBox(height: 6),
                    Text(text, style: GameText.caption(palette)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class DiscoveryRow extends StatefulWidget {
  const DiscoveryRow(
    this.discovery, {
    this.reveal = false,
    this.onSkip,
    super.key,
  });
  final Discovery discovery;
  final bool reveal;
  final VoidCallback? onSkip;

  @override
  State<DiscoveryRow> createState() => _DiscoveryRowState();
}

class _DiscoveryRowState extends State<DiscoveryRow> {
  bool _busy = false;
  bool _unavailable = false;
  Discovery? _claimed;
  bool _justApplied = false;

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final ads = context.watch<AdService>();
    final billing = context.watch<BillingService>();
    final palette = BoardPalette.palettes[model.theme]!;
    final discovery = _claimed ?? model.displayedDiscovery(widget.discovery);
    final isClaimed = _claimed != null || model.latestDiscoveryClaimed;
    final tip = discovery.tip;
    final theme = discovery.theme;
    final boost = discovery.boost;
    final equipped = tip != null
        ? model.equippedTip == tip
        : theme != null && model.theme == theme;
    final stacked =
        widget.reveal ||
        MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(14) > 17;
    final art = SizedBox.square(
      dimension: widget.reveal ? 84 : 52,
      child: tip != null
          ? TipArtwork(tip: tip, palette: palette)
          : boost != null
          ? SemanticAssetImage(
              semanticAssetForBoost(boost),
              size: widget.reveal ? 84 : 52,
            )
          : theme != null
          ? ClipRRect(
              borderRadius: BorderRadius.circular(widget.reveal ? 18 : 8),
              child: LevelOneBoardPreview(
                palette: BoardPalette.palettes[theme]!,
              ),
            )
          : SemanticAssetImage(
              SemanticAsset.coinPackSilver,
              size: widget.reveal ? 84 : 52,
            ),
    );
    return GameCard(
      padding: const EdgeInsets.all(12),
      child: Flex(
        direction: stacked ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.reveal)
            Stack(
              alignment: Alignment.topCenter,
              children: [
                Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: .88, end: 1),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 310),
                    curve: Curves.easeOut,
                    builder: (context, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: art,
                  ),
                ),
                if (!isClaimed && widget.onSkip != null && !_busy)
                  Align(
                    alignment: Alignment.topRight,
                    child: TextButton(
                      onPressed: widget.onSkip,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.ink,
                        minimumSize: const Size(56, 48),
                      ),
                      child: const Text('Skip'),
                    ),
                  ),
              ],
            )
          else
            art,
          SizedBox(width: 12, height: widget.reveal ? 8 : 0),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: stacked
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                if (!isClaimed)
                  Text('New discovery', style: GameText.caption(palette)),
                Text(
                  tip?.label ??
                      theme?.label ??
                      (boost != null
                          ? '${boost.multiplier}× ${boost.title}'
                          : '${discovery.coinAmount} ${discovery.coinAmount == 1 ? 'coin' : 'coins'}'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: widget.reveal ? 17 : 15,
                  ),
                ),
                if (isClaimed) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        size: 16,
                        color: palette.route,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        discovery.isCoins
                            ? '+${discovery.coinAmount} ${discovery.coinAmount == 1 ? 'coin' : 'coins'} added!'
                            : boost != null
                            ? 'Added to Boosts!'
                            : 'Unlocked!',
                        style: TextStyle(
                          color: palette.route,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  if (tip != null || theme != null) ...[
                    const SizedBox(height: 6),
                    if (equipped)
                      ActionPill(
                        label: 'Equipped',
                        icon: _justApplied
                            ? Icons.check_circle_rounded
                            : Icons.check_rounded,
                        tone: ActionTone.selected,
                      )
                    else
                      ActionPill(
                        label: 'Equip',
                        tone: ActionTone.primary,
                        onTap: () async {
                          if (tip != null) {
                            final ok = await model.equipTip(tip);
                            if (ok && mounted) {
                              setState(() => _justApplied = true);
                            }
                          } else if (theme != null) {
                            model.setTheme(theme);
                            if (mounted) {
                              setState(() => _justApplied = true);
                            }
                          }
                        },
                      ),
                  ],
                ] else ...[
                  const SizedBox(height: 6),
                  GameButton(
                    label: _busy
                        ? 'Preparing video…'
                        : !model.onlineReady
                        ? 'Reconnect to claim'
                        : _unavailable
                        ? 'Try video again'
                        : 'Watch ad to claim',
                    variant: GameButtonVariant.rewarded,
                    expand: false,
                    loading: _busy,
                    onPressed: !_busy && !billing.buying && !model.storageError
                        ? () async {
                            final callback = model.mysteryRewardCallback();
                            if (callback == null) return;
                            setState(() {
                              _busy = true;
                              _unavailable = false;
                            });
                            var shown = false;
                            try {
                              if (!model.onlineReady && mounted) {
                                await context
                                    .read<ConnectivityService?>()
                                    ?.retry();
                              }
                              if (mounted &&
                                  model.onlineReady &&
                                  !ads.videoReady) {
                                await ads.prepareRewardVideo(
                                  RewardPlacement.coins,
                                  canPresent: () =>
                                      mounted &&
                                      model.onlineReady &&
                                      ModalRoute.isCurrentOf(context) == true,
                                );
                              }
                              if (mounted &&
                                  model.onlineReady &&
                                  ads.videoReady) {
                                shown = await ads.watchVideo(
                                  callback,
                                  waitForReward: true,
                                  canPresent: () =>
                                      mounted &&
                                      model.onlineReady &&
                                      ModalRoute.isCurrentOf(context) == true,
                                );
                              }
                            } finally {
                              if (mounted) {
                                setState(() {
                                  _busy = false;
                                  _unavailable = !shown;
                                  if (shown && model.latestDiscoveryClaimed) {
                                    _claimed = model.latestDiscovery;
                                  }
                                });
                              }
                            }
                          }
                        : null,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
