import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../logic/haptic_service.dart';
import '../logic/sound_service.dart';
import '../model/app_model.dart';
import '../model/app_themes.dart';
import '../model/economy_activity.dart';
import '../model/fortune.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../ui/path_icon.dart';
import 'game_navigation.dart';
import 'store_view.dart';

class FortuneView extends StatefulWidget {
  const FortuneView({super.key});

  @override
  State<FortuneView> createState() => _FortuneViewState();
}

class _FortuneViewState extends State<FortuneView> {
  late Future<FortuneCatalog> _catalog;
  Timer? _ticker;
  FortunePrize? _reveal, _pending;
  double _rotation = 0;
  int? _lastSpoke;
  bool _working = false, _checkingVideos = false, _saveFailed = false;
  bool _preparingSpin = false, _videoFailed = false;

  @override
  void initState() {
    super.initState();
    _catalog = loadFortuneCatalog();
    // The wheel draws its coin medallions in CustomPaint, so Image precaching
    // cannot warm them. Load the shared decoded texture before the first
    // settled frame; GameAssetCache notifies the painter when it is ready.
    unawaited(GameAssetCache.instance.preloadCoin());
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      unawaited(_refreshVideos());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_current()) return;
      context.read<AppModel>().recordActivity(EconomyEvent.wheelOpened);
      unawaited(_refreshVideos());
      unawaited(_resumePendingPrize());
    });
  }

  Future<void> _resumePendingPrize() async {
    final request = _catalog;
    final FortuneCatalog catalog;
    try {
      catalog = await request;
    } catch (_) {
      return; // The catalogue panel supplies the retry action.
    }
    if (!mounted || request != _catalog || _pending != null) return;
    final prize = context.read<AppModel>().pendingFortune;
    if (prize != null) _show(catalog, prize);
  }

  Future<void> _refreshVideos() async {
    if (!_current() || _working || _pending != null || _checkingVideos) return;
    final ads = context.read<AdService>();
    if (!ads.wheelConfigured) return;
    _checkingVideos = true;
    try {
      await ads.prepare(canPresent: _current);
    } finally {
      _checkingVideos = false;
    }
  }

  bool _current() =>
      mounted &&
      ModalRoute.isCurrentOf(context) == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _spin(FortuneCatalog catalog, {bool video = false}) async {
    if (_working || _pending != null) return;
    final model = context.read<AppModel>();
    setState(() {
      _working = true;
      _preparingSpin = video;
      _videoFailed = false;
    });
    try {
      if (video) {
        model.recordActivity(EconomyEvent.wheelRequested);
        final ads = context.read<AdService>();
        final ready = await ads.prepareRewardVideo(
          RewardPlacement.wheel,
          canPresent: _current,
        );
        if (!_current()) return;
        if (!ready) {
          setState(() => _videoFailed = true);
          return;
        }
        var rewarded = false;
        await ads.watchVideo(
          (receipt) async {
            final prize = await model.spinRewardedFortune(catalog, receipt);
            if (prize != null) {
              rewarded = true;
              if (mounted) _show(catalog, prize);
            }
            return prize != null;
          },
          placement: RewardPlacement.wheel,
          canPresent: _current,
          waitForReward: true,
        );
        if (mounted && !rewarded) setState(() => _videoFailed = true);
      } else {
        final prize = await model.spinFreeFortune(catalog);
        if (mounted && prize != null) _show(catalog, prize);
      }
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _preparingSpin = false;
        });
      }
    }
  }

  void _show(FortuneCatalog catalog, FortunePrize prize) {
    context.read<AppModel>().feedback(
      HapticEvent.wheelTick,
      SoundEvent.wheelTick,
    );
    final reduced = MediaQuery.disableAnimationsOf(context);
    _lastSpoke = null;
    setState(() {
      _rotation = catalog.destination(
        _rotation,
        prize,
        rotations: reduced ? 0 : 5,
      );
      _reveal = null;
      _saveFailed = false;
      _pending = prize;
    });
    if (reduced) WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
  }

  Future<void> _finish() async {
    if (!mounted || _pending == null) return;
    final prize = _pending!;
    final model = context.read<AppModel>();
    setState(() {
      _reveal = null;
      _pending = null;
      _saveFailed = false;
      _working = true;
    });
    // The prize is announced only after the coins are credited and saved.
    final saved = await model.settleFortune(prize);
    if (mounted) {
      setState(() {
        _working = false;
        _saveFailed = !saved;
        _reveal = saved ? prize : null;
      });
    }
  }

  Widget _resultLine(BoardPalette palette) {
    if (_pending != null) {
      return Text('Spinning…', style: GameText.heading(palette));
    }
    if (_working && !_preparingSpin) {
      return Text('Adding your coins…', style: GameText.heading(palette));
    }
    if (_saveFailed) {
      return Text(
        'Your reward could not be saved. Try again.',
        textAlign: TextAlign.center,
        style: GameText.body(palette),
      );
    }
    final prize = _reveal;
    if (prize == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RewardAmount(prize.coins, size: 36),
        Text('Coins added to your balance', style: GameText.caption(palette)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final ads = context.watch<AdService>();
    final palette = BoardPalette.palettes[model.theme]!;
    final wait = model.fortuneWait;
    final videoAvailable = model.fortuneVideoAvailable;
    final showVideo = ads.wheelConfigured;
    final busy = _working || _pending != null;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final retryPrize = _saveFailed ? model.pendingFortune : null;
    final canSpin =
        !busy && retryPrize == null && wait == 0 && !model.storageError;
    final canVideoSpin =
        !busy && retryPrize == null && videoAvailable && model.onlineReady;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayFor(palette),
      child: Scaffold(
        bottomNavigationBar: const GameNavigation(tab: GameTab.progress),
        appBar: AppBar(
          leading: pageBackButton(context),
          toolbarHeight: MediaQuery.textScalerOf(context).scale(23) > 26
              ? 86
              : 56,
          titleSpacing: 0,
          title: const Text(
            'Fortune Wheel',
            softWrap: true,
            maxLines: 2,
            textAlign: TextAlign.center,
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
          scenic: true,
          child: SafeArea(
            child: FutureBuilder<FortuneCatalog>(
              future: _catalog,
              builder: (context, snapshot) {
                final catalog = snapshot.data;
                if (snapshot.hasError) {
                  return GameStatePanel.error(
                    title: 'The wheel is unavailable',
                    message:
                        'Try again. If it keeps happening, update the app.',
                    onAction: () {
                      setState(() => _catalog = loadFortuneCatalog());
                      unawaited(_resumePendingPrize());
                    },
                  );
                }
                if (catalog == null) {
                  return const GameStatePanel.loading(
                    title: 'Preparing wheel…',
                  );
                }
                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: GameTokens.spaceXs,
                          ),
                          child: Text(
                            'Spin for a coin reward',
                            textAlign: TextAlign.center,
                            style: GameText.caption(palette),
                          ),
                        ),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 340),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: Semantics(
                                image: true,
                                label: 'Fortune Wheel prizes',
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    TweenAnimationBuilder<double>(
                                      tween: Tween(begin: 0, end: _rotation),
                                      duration: reduced
                                          ? Duration.zero
                                          : const Duration(milliseconds: 3200),
                                      curve: Curves.easeOutQuart,
                                      onEnd: _finish,
                                      builder: (_, turns, _) {
                                        final spoke =
                                            (turns *
                                                    FortuneCatalog.segmentCount)
                                                .floor();
                                        if (!reduced &&
                                            _pending != null &&
                                            _lastSpoke != spoke) {
                                          if (_lastSpoke != null &&
                                              _current()) {
                                            model.feedback(
                                              HapticEvent.wheelTick,
                                              SoundEvent.wheelTick,
                                            );
                                          }
                                          _lastSpoke = spoke;
                                        }
                                        return RepaintBoundary(
                                          child: CustomPaint(
                                            painter: _WheelPainter(
                                              catalog,
                                              turns,
                                              palette,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    IgnorePointer(
                                      child: Center(
                                        child: _WheelHubMedallion(
                                          palette: palette,
                                        ),
                                      ),
                                    ),
                                    Align(
                                      alignment: Alignment.topCenter,
                                      child: SizedBox(
                                        width: 38,
                                        height: 36,
                                        child: CustomPaint(
                                          painter: _PointerPainter(palette),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: GameTokens.spaceSm),
                        GameCard(
                          key: const ValueKey('wheel-actions'),
                          padding: const EdgeInsets.all(GameTokens.spaceSm),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_pending != null ||
                                  _reveal != null ||
                                  _saveFailed ||
                                  (_working && !_preparingSpin)) ...[
                                Semantics(
                                  liveRegion: true,
                                  child: AnimatedSwitcher(
                                    duration: reduced
                                        ? Duration.zero
                                        : const Duration(milliseconds: 220),
                                    child: Center(
                                      key: ValueKey((
                                        _pending?.id,
                                        _reveal?.id,
                                        _working,
                                        _saveFailed,
                                      )),
                                      child: _resultLine(palette),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: GameTokens.spaceXs),
                              ],
                              if (retryPrize != null)
                                GameButton(
                                  label: 'Save reward again',
                                  onPressed: () {
                                    _pending = retryPrize;
                                    unawaited(_finish());
                                  },
                                )
                              else ...[
                                if (wait > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: GameTokens.spaceXs,
                                    ),
                                    child: _WheelCooldown(wait: wait),
                                  ),
                                _WheelSpinButton(
                                  wait: wait,
                                  busy: busy,
                                  canSpin: canSpin,
                                  onSpin: () => _spin(catalog),
                                ),
                                if (wait < 0)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: GameTokens.space2xs,
                                    ),
                                    child: Text(
                                      'Free spins are paused because the device clock is unavailable.',
                                      textAlign: TextAlign.center,
                                      style: GameText.caption(palette),
                                    ),
                                  ),
                                if (showVideo && retryPrize == null) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: GameTokens.spaceXs,
                                    ),
                                    child: Divider(
                                      height: 1,
                                      color: palette.cardEdge,
                                    ),
                                  ),
                                  GameButton(
                                    key: const ValueKey('wheel-video'),
                                    variant: GameButtonVariant.rewarded,
                                    loading: _preparingSpin,
                                    label: !videoAvailable || !model.onlineReady
                                        ? 'Optional video spin unavailable'
                                        : _preparingSpin
                                        ? 'Preparing video…'
                                        : _videoFailed
                                        ? 'Retry optional video spin'
                                        : 'Optional · Watch video to spin',
                                    onPressed: canVideoSpin
                                        ? () => _spin(catalog, video: true)
                                        : null,
                                  ),
                                  if (videoAvailable && !model.onlineReady)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        top: GameTokens.space2xs,
                                      ),
                                      child: Text(
                                        'Connect to watch an ad',
                                        style: GameText.caption(palette),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  if (_videoFailed &&
                                      videoAvailable &&
                                      model.onlineReady)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        top: GameTokens.space2xs,
                                      ),
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          'No video reward received. You can try again.',
                                          style: GameText.caption(palette),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

Future<FortuneCatalog> loadFortuneCatalog() => rootBundle
    .loadString('assets/data/fortune-prizes.json')
    .then(FortuneCatalog.new);

class _WheelHubMedallion extends StatelessWidget {
  const _WheelHubMedallion({required this.palette});
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) {
    final brassLight = Color.lerp(
      palette.accent,
      const Color(0xFFFFE58F),
      .50,
    )!;
    final brassDark = Color.lerp(palette.accent, const Color(0xFF7A5610), .50)!;
    final gemHighlight = Color.lerp(palette.ink, palette.accent, .26)!;
    return Container(
      width: 60,
      height: 60,
      padding: const EdgeInsets.all(4.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [brassLight, palette.accent, brassDark, palette.accent],
          stops: const [0.0, 0.35, 0.72, 1.0],
        ),
        border: Border.all(color: palette.ink, width: 2.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .36),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.32, -0.36),
            radius: 0.95,
            colors: [gemHighlight, palette.ink],
          ),
          border: Border.all(
            color: brassLight.withValues(alpha: .85),
            width: 1.2,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: const Alignment(-0.45, -0.55),
              child: Container(
                width: 16,
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.white.withValues(alpha: .16),
                ),
              ),
            ),
            // The hub is a stationary piece of the wheel, not another tiny
            // wheel. A simple brass rosette reads as a premium mechanical hub
            // at both phone and large-text sizes.
            Center(
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-.35, -.35),
                    colors: [brassLight, palette.accent, brassDark],
                  ),
                  border: Border.all(color: brassLight, width: 1.2),
                ),
                child: PathIcon(PathGlyph.star, size: 10, color: palette.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WheelCooldown extends StatefulWidget {
  const _WheelCooldown({required this.wait});

  final int wait;

  @override
  State<_WheelCooldown> createState() => _WheelCooldownState();
}

class _WheelCooldownState extends State<_WheelCooldown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant _WheelCooldown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wait != widget.wait) _startTimer();
  }

  void _startTimer() {
    if (widget.wait <= 0) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final wait = context.read<AppModel>().fortuneWait;
      if (wait <= 0) {
        _timer?.cancel();
        _timer = null;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = context.read<AppModel>();
    final wait = model.fortuneWait;
    final p = context.palette;
    final progress = (fortuneWindowMs - wait) / fortuneWindowMs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Next free spin', style: GameText.caption(p))),
            Text(
              fortuneCountdown(wait),
              style: GameText.numeric(GameText.label(p)),
            ),
          ],
        ),
        const SizedBox(height: GameTokens.space2xs),
        Semantics(
          label: 'Free spin cooldown',
          value: '${(progress * 100).round()} percent',
          child: GameBar(
            key: const ValueKey('wheel-cooldown-progress'),
            value: progress,
            height: 6,
          ),
        ),
      ],
    );
  }
}

class _WheelSpinButton extends StatefulWidget {
  const _WheelSpinButton({
    required this.wait,
    required this.busy,
    required this.canSpin,
    required this.onSpin,
  });

  final int wait;
  final bool busy;
  final bool canSpin;
  final VoidCallback onSpin;

  @override
  State<_WheelSpinButton> createState() => _WheelSpinButtonState();
}

class _WheelSpinButtonState extends State<_WheelSpinButton> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _WheelSpinButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wait != widget.wait) _sync();
  }

  void _sync() {
    if (widget.wait > 0) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (context.read<AppModel>().fortuneWait <= 0) {
          _timer?.cancel();
          _timer = null;
        }
        setState(() {});
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = context.read<AppModel>();
    final wait = model.fortuneWait;
    final canSpin =
        !widget.busy &&
        !model.storageError &&
        wait == 0 &&
        (widget.canSpin || widget.wait > 0);
    return GameButton(
      key: const ValueKey('wheel-spin'),
      icon: wait > 0 ? PathGlyph.clock : PathGlyph.replay,
      loading: widget.busy,
      label: widget.busy
          ? 'Please wait…'
          : wait < 0
          ? 'Free spin paused'
          : wait > 0
          ? 'Free spin'
          : 'Free spin',
      semanticLabel: wait > 0
          ? 'Free spin. Next free spin in ${fortuneCountdown(wait)}'
          : null,
      onPressed: canSpin ? widget.onSpin : null,
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.catalog, this.turns, this.palette)
    : super(repaint: GameAssetCache.instance);
  final FortuneCatalog catalog;
  final double turns;
  final BoardPalette palette;

  static const _segments = [
    Color(0xFF8C262D),
    Color(0xFF1A6359),
    Color(0xFF2C5082),
    Color(0xFF893E20),
    Color(0xFF673769),
    Color(0xFF87601B),
  ];
  static const _navy = Color(0xFF301809);
  static const _gold = Color(0xFFD4A149);

  @override
  void paint(Canvas canvas, Size size) {
    const full = math.pi * 2;
    const sweep = full * FortuneCatalog.segmentTurns;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 12;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final rimOuter = radius + 10;
    final brassLight = Color.lerp(_gold, const Color(0xFFFFE58F), .50)!;
    final brassDark = Color.lerp(_gold, const Color(0xFF7A5610), .50)!;
    final coinImage = GameAssetCache.instance.imageFor(
      'assets/art/resources/coin.webp',
    );

    // Soft drop shadow behind the wheel.
    canvas.drawCircle(
      center.translate(0, 4),
      rimOuter,
      Paint()
        ..color = Colors.black.withValues(alpha: palette.dark ? .48 : .24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    // Dimensional golden/brass outer rim.
    final rimRect = Rect.fromCircle(center: center, radius: rimOuter);
    canvas.drawCircle(
      center,
      rimOuter,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [brassLight, _gold, brassDark, _gold],
          stops: const [0.0, 0.35, 0.72, 1.0],
        ).createShader(rimRect),
    );
    canvas.drawCircle(
      center,
      rimOuter,
      Paint()
        ..color = _navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(
      center,
      rimOuter - 1.8,
      Paint()
        ..color = brassLight.withValues(alpha: .65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Recessed rim studs / warm jewel bulbs around the brass perimeter.
    const bulbCount = 18;
    final bulbRadius = radius + 5.2;
    const bulbColor = Color(0xffffefba);
    final bulbSocket = Paint()..color = brassDark;
    final bulbGlow = Paint()..color = bulbColor.withValues(alpha: .42);
    final bulbCore = Paint()..color = bulbColor;
    final bulbSpec = Paint()..color = bulbColor.withValues(alpha: .9);
    for (var i = 0; i < bulbCount; i++) {
      final angle = -math.pi / 2 + (i / bulbCount) * full;
      final pt = center + Offset(math.cos(angle), math.sin(angle)) * bulbRadius;
      canvas.drawCircle(pt, 3.6, bulbGlow);
      canvas.drawCircle(pt, 2.7, bulbSocket);
      canvas.drawCircle(pt, 2.0, bulbCore);
      canvas.drawCircle(pt.translate(-0.6, -0.6), 0.7, bulbSpec);
    }

    // Radial/gradient segments.
    final dividerShadow = Paint()
      ..color = _navy.withValues(alpha: .45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    final dividerGold = Paint()
      ..color = brassLight.withValues(alpha: .88)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final imagePaint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.high;
    final fallbackPaint = Paint()..isAntiAlias = true;

    for (final (index, prize) in catalog.prizes.indexed) {
      final start = -math.pi / 2 + ((turns % 1) * full) + index * sweep;
      final base = _segments[index];
      final innerTone = Color.lerp(base, _navy, .26)!;
      final outerTone = Color.lerp(
        base,
        Colors.white,
        palette.dark ? .12 : .20,
      )!;
      final segPaint = Paint()
        ..isAntiAlias = true
        ..shader = RadialGradient(
          colors: [innerTone, base, outerTone, base, innerTone],
          stops: const [0, .42, .77, .95, 1],
        ).createShader(rect);
      canvas.drawArc(rect, start, sweep, true, segPaint);

      final edgeEnd =
          center + Offset(math.cos(start), math.sin(start)) * radius;
      canvas.drawLine(center, edgeEnd, dividerShadow);
      canvas.drawLine(center, edgeEnd, dividerGold);

      final angle = start + sweep / 2;
      final spot =
          center + Offset(math.cos(angle), math.sin(angle)) * (radius * .66);
      const ink = Color(0xFFFFF8E6);
      final coinCenter = spot.translate(0, -radius * .11);
      final coinRadius = radius * .115;

      // Soft shadow behind the wedge coin.
      canvas.drawCircle(
        coinCenter.translate(0, 1.5),
        coinRadius * .92,
        fallbackPaint
          ..color = Colors.black.withValues(alpha: palette.dark ? .42 : .24)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
      );
      fallbackPaint.maskFilter = null;

      if (coinImage != null) {
        final src = Rect.fromLTWH(
          0,
          0,
          coinImage.width.toDouble(),
          coinImage.height.toDouble(),
        );
        final dst = Rect.fromCircle(center: coinCenter, radius: coinRadius);
        canvas.drawImageRect(coinImage, src, dst, imagePaint);
      } else {
        final coinRect = Rect.fromCircle(
          center: coinCenter,
          radius: coinRadius,
        );
        canvas.drawCircle(
          coinCenter,
          coinRadius,
          fallbackPaint
            ..shader = RadialGradient(
              center: const Alignment(-0.35, -0.35),
              colors: [brassLight, _gold, brassDark],
            ).createShader(coinRect),
        );
        fallbackPaint.shader = null;
        canvas.drawCircle(
          coinCenter,
          coinRadius,
          Paint()
            ..color = _navy.withValues(alpha: .6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        canvas.drawCircle(
          coinCenter,
          coinRadius * .68,
          Paint()
            ..color = brassLight.withValues(alpha: .75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }

      final label = TextPainter(
        text: TextSpan(
          text: '${prize.coins}',
          style: TextStyle(
            color: ink,
            fontFamily: 'Bricolage',
            fontWeight: FontWeight.w800,
            fontSize: radius * .152,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: palette.dark ? .45 : .20),
                offset: const Offset(0, 1),
                blurRadius: 2,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, spot.translate(-label.width / 2, radius * .015));
      label.dispose();
    }

    // Subtle top-left lighting sheen across the wheel face.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: palette.dark ? .08 : .14),
            Colors.transparent,
            Colors.black.withValues(alpha: palette.dark ? .16 : .06),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );

    // Inner bezel shadow & gold ring.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = _navy.withValues(alpha: .52)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
    canvas.drawCircle(
      center,
      radius + 1.2,
      Paint()
        ..color = brassLight
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Hub collar beneath the central medallion widget.
    canvas.drawCircle(center, radius * .22, Paint()..color = _navy);
    canvas.drawCircle(
      center,
      radius * .22,
      Paint()
        ..color = brassLight
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.turns != turns || oldDelegate.palette != palette;
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter(this.palette);
  final BoardPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final gold = palette.accent;
    final brassLight = Color.lerp(gold, const Color(0xFFFFE58F), .55)!;
    final brassDark = Color.lerp(gold, const Color(0xFF7A5610), .48)!;
    final cx = size.width / 2;
    final pointer = Path()
      ..moveTo(4, 5)
      ..quadraticBezierTo(cx, 0, size.width - 4, 5)
      ..lineTo(size.width - 6, 13)
      ..lineTo(cx, size.height - 2)
      ..lineTo(6, 13)
      ..close();

    // Soft drop shadow.
    canvas.drawPath(
      pointer.shift(const Offset(0, 2.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: .38)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
    );

    // Dimensional left/right facets.
    final leftFacet = Path()
      ..moveTo(4, 5)
      ..quadraticBezierTo(cx, 0, cx, 2.0)
      ..lineTo(cx, size.height - 2)
      ..lineTo(6, 13)
      ..close();
    final rightFacet = Path()
      ..moveTo(cx, 2.0)
      ..quadraticBezierTo(cx, 0, size.width - 4, 5)
      ..lineTo(size.width - 6, 13)
      ..lineTo(cx, size.height - 2)
      ..close();
    canvas.drawPath(leftFacet, Paint()..color = brassLight);
    canvas.drawPath(rightFacet, Paint()..color = brassDark);

    // Center ridge highlight and crisp outline.
    canvas.drawLine(
      Offset(cx, 12),
      Offset(cx, size.height - 4),
      Paint()
        ..color = Colors.white.withValues(alpha: .45)
        ..strokeWidth = 1.2,
    );
    canvas.drawPath(
      pointer,
      Paint()
        ..color = palette.ink
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.2,
    );

    // Top jewel rivet.
    final rivetCenter = Offset(cx, 9.0);
    canvas.drawCircle(rivetCenter, 4.0, Paint()..color = palette.ink);
    canvas.drawCircle(
      rivetCenter,
      2.6,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          colors: [Colors.white, brassLight, gold],
        ).createShader(Rect.fromCircle(center: rivetCenter, radius: 2.6)),
    );
  }

  @override
  bool shouldRepaint(_PointerPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

String fortuneCountdown(int wait) {
  final seconds = (wait + 999) ~/ 1000;
  final hours = seconds ~/ 3600;
  final minutes = (seconds ~/ 60) % 60;
  return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m ${seconds % 60}s';
}
