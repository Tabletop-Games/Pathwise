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
        await ads.prepare(canPresent: () => _current && model.onlineReady);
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
              const CoinMark(size: 22),
              const SizedBox(width: GameTokens.spaceXs),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Coin bonus', style: GameText.label(palette)),
                ),
              ),
              Text('Optional', style: GameText.caption(palette)),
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
          Row(
            children: [
              Expanded(
                child: Text(
                  stopped
                      ? '$mult× your coins · +$extra'
                      : 'Stop the marker for up to 4× coins.',
                  style: stopped
                      ? GameText.numeric(GameText.label(palette))
                      : GameText.caption(palette),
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
    final activeIndex = multiplierRegions.indexWhere(
      (zone) => position <= zone.$1,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final pointerX = (constraints.maxWidth * position).clamp(
          10.0,
          constraints.maxWidth - 10.0,
        );
        return SizedBox(
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 15,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.all(Radius.circular(14)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: palette.dark ? .40 : .14,
                        ),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(14)),
                    child: Row(
                      children: [
                        for (final (index, region) in multiplierRegions.indexed)
                          Expanded(
                            flex:
                                ((region.$1 -
                                            (index == 0
                                                ? 0
                                                : multiplierRegions[index - 1]
                                                      .$1)) *
                                        100)
                                    .round(),
                            child: _MultiplierSegment(
                              multiplier: region.$2,
                              active: index == activeIndex,
                              stopped: stopped,
                              isFirst: index == 0,
                              isLast: index == multiplierRegions.length - 1,
                              palette: palette,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: pointerX - 12,
                top: 0,
                height: 18,
                child: SizedBox(
                  key: const ValueKey('multiplier-pointer'),
                  width: 24,
                  child: CustomPaint(painter: _PointerPainter(palette)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Keep the label readable across the whole gradient and moving highlight.
({List<Color> gradient, Color ink, Color tint}) multiplierColors(
  BoardPalette palette,
  int multiplier, {
  required bool selected,
}) {
  final isJackpot = multiplier == 4;
  final jackpotGold = Color.lerp(
    palette.accent,
    const Color(0xFFFFC247),
    palette.dark ? .55 : .42,
  )!;
  final colors = selected
      ? (isJackpot
            ? [Color.lerp(jackpotGold, Colors.white, .22)!, jackpotGold]
            : [palette.buttonTop, palette.buttonBottom])
      : isJackpot
      ? [
          Color.lerp(palette.surface, jackpotGold, palette.dark ? .83 : .68)!,
          Color.lerp(palette.surface, jackpotGold, palette.dark ? .67 : .44)!,
        ]
      : multiplier == 3
      ? [
          Color.lerp(palette.surface, palette.route, palette.dark ? .24 : .34)!,
          Color.lerp(palette.surface, palette.route, palette.dark ? .14 : .18)!,
        ]
      : [
          Color.lerp(palette.cardTop, palette.ink, palette.dark ? .06 : .04)!,
          Color.lerp(palette.quiet, palette.ink, palette.dark ? .08 : .06)!,
        ];
  final labelColor = isJackpot
      ? const Color(0xff2b1a04)
      : selected
      ? palette.onRoute
      : palette.ink;
  final tint = (isJackpot ? jackpotGold : palette.route).withValues(
    alpha: palette.dark ? .14 : .12,
  );
  return (gradient: colors, ink: labelColor, tint: tint);
}

class _MultiplierSegment extends StatelessWidget {
  const _MultiplierSegment({
    required this.multiplier,
    required this.active,
    required this.stopped,
    required this.isFirst,
    required this.isLast,
    required this.palette,
  });

  final int multiplier;
  final bool active;
  final bool stopped;
  final bool isFirst;
  final bool isLast;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final selected = stopped && active;
    final isJackpot = multiplier == 4;
    final scheme = multiplierColors(palette, multiplier, selected: selected);
    final colors = scheme.gradient;
    final labelColor = scheme.ink;
    final segmentRadius = BorderRadius.horizontal(
      left: isFirst ? const Radius.circular(14) : Radius.zero,
      right: isLast ? const Radius.circular(14) : Radius.zero,
    );
    return ClipRRect(
      borderRadius: segmentRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: segmentRadius,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
          border: selected
              ? Border.all(
                  color: isJackpot ? palette.ink : palette.accent,
                  width: 2.2,
                )
              : (!stopped && active)
              ? Border.all(
                  color: (isJackpot ? labelColor : palette.route).withValues(
                    alpha: .85,
                  ),
                  width: 1.5,
                )
              : null,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!selected && !(!stopped && active)) ...[
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 1,
                child: ColoredBox(
                  color: Colors.white.withValues(
                    alpha: palette.dark ? .22 : .65,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 1.5,
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: palette.dark ? .42 : .18,
                  ),
                ),
              ),
              if (!isLast)
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 1,
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: palette.dark ? .35 : .14,
                    ),
                  ),
                ),
            ],
            if (!stopped && active)
              DecoratedBox(decoration: BoxDecoration(color: scheme.tint)),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$multiplier×',
                  maxLines: 1,
                  style: TextStyle(
                    color: labelColor,
                    fontWeight: isJackpot ? FontWeight.w900 : FontWeight.w800,
                    fontSize: isJackpot ? 18 : 15,
                    letterSpacing: -.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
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

class _PointerPainter extends CustomPainter {
  const _PointerPainter(this.palette);
  final BoardPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final halo = Paint()
      ..color = palette.surface
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeJoin = StrokeJoin.round;
    final goldCap = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(palette.accent, Colors.white, .34)!,
          palette.accent,
        ],
      ).createShader(Rect.fromLTWH(cx - 10, 0, 20, 17))
      ..style = PaintingStyle.fill;
    final head = Path()
      ..moveTo(cx - 9.5, 1.5)
      ..lineTo(cx + 9.5, 1.5)
      ..lineTo(cx, 16.5)
      ..close();
    canvas.drawPath(head, halo);
    canvas.drawPath(head, goldCap);
    canvas.drawPath(
      head,
      Paint()
        ..color = palette.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PointerPainter old) => old.palette != palette;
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
    final art = SizedBox.square(
      dimension: widget.reveal ? 112 : 52,
      child: tip != null
          ? TipArtwork(tip: tip, palette: palette)
          : boost != null
          ? SemanticAssetImage(
              semanticAssetForBoost(boost),
              size: widget.reveal ? 112 : 52,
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
              size: widget.reveal ? 112 : 52,
            ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Flex(
        direction: widget.reveal ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.reveal)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: .88, end: 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 310),
              curve: Curves.easeOut,
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: art,
            )
          else
            art,
          SizedBox(width: 12, height: widget.reveal ? 8 : 0),
          Flexible(
            child: Column(
              crossAxisAlignment: widget.reveal
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Text(
                  tip?.label ??
                      theme?.label ??
                      (boost != null
                          ? '${boost.multiplier}× ${boost.title}'
                          : '${discovery.coinAmount} ${discovery.coinAmount == 1 ? 'coin' : 'coins'}'),
                  style: TextStyle(
                    color: palette.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: widget.reveal ? 17 : 15,
                  ),
                ),
                if (isClaimed) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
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
                                await ads.prepare(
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
                  if (widget.onSkip != null && !_busy)
                    TextButton(
                      onPressed: widget.onSkip,
                      style: TextButton.styleFrom(
                        foregroundColor: palette.ink,
                        backgroundColor: palette.surface,
                        minimumSize: const Size(72, 48),
                      ),
                      child: const Text('Skip'),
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
