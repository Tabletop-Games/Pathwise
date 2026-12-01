import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../model/app_model.dart';
import '../model/progression.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_components.dart';
import '../ui/game_ui.dart';
import '../viewmodels/crate_viewmodel.dart';

class FallingCrate extends StatefulWidget {
  const FallingCrate({required this.crate, super.key});
  final Crate crate;

  @override
  State<FallingCrate> createState() => _FallingCrateState();
}

class _FallingCrateState extends State<FallingCrate>
    with SingleTickerProviderStateMixin {
  static const _size = 52.0;
  static const _edge = 4.0;
  late final AnimationController _flight;
  final _horizontal = Random().nextDouble();
  double? _flightHeight;
  double? _flightWidth;
  bool _caught = false;

  @override
  void initState() {
    super.initState();
    final model = context.read<AppModel>();
    _flight =
        AnimationController(
          vsync: this,
          duration: model.progression.crateFlightTime,
          animationBehavior: AnimationBehavior.preserve,
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed)
            model.dismissCrate(widget.crate);
        });
    _flight.forward();
  }

  Future<void> _catchCrate() async {
    final model = context.read<AppModel>();
    final crate = widget.crate;
    if (ModalRoute.isCurrentOf(context) != true || !model.revealCrate(crate))
      return;
    _flight.stop();
    setState(() => _caught = true);
    try {
      await showGameDialog<void>(
        context,
        builder: (_) => _CrateReward(crate: crate),
      );
    } finally {
      model.dismissCrate(crate);
    }
  }

  @override
  void dispose() {
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_caught) return const SizedBox.shrink();
    final reduce = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (_, constraints) {
        // Keep one trajectory when a banner finishes sizing during flight.
        // A width change can be a rotation, which needs a new flight area.
        if (_flightWidth != constraints.maxWidth) {
          _flightWidth = constraints.maxWidth;
          _flightHeight = constraints.maxHeight;
        }
        final height = _flightHeight!;
        return ClipRect(
          child: AnimatedBuilder(
            animation: _flight,
            builder: (_, child) {
              final time = _flight.value;
              final distance = time * (.65 + .35 * time);
              final minLeft = max(_edge, constraints.maxWidth * 0.10);
              final maxLeft = max(
                minLeft,
                min(
                  constraints.maxWidth - _size - _edge,
                  constraints.maxWidth * 0.90 - _size,
                ),
              );
              final horizontalRoom = max(0.0, maxLeft - minLeft);
              return Stack(
                children: [
                  Positioned(
                    left: minLeft + _horizontal * horizontalRoom,
                    top: reduce
                        ? height * .12
                        : -_size + (height + _size) * distance,
                    child: Transform.rotate(
                      angle: reduce ? 0 : .14 * (time * 2 - 1),
                      child: child,
                    ),
                  ),
                ],
              );
            },
            child: IconButton(
              tooltip: 'Catch supply crate',
              onPressed: _catchCrate,
              padding: EdgeInsets.zero,
              icon: const SemanticAssetImage(
                SemanticAsset.supplyCrate,
                size: _size,
                fallback: Icon(Icons.inventory_2_rounded),
              ),
              constraints: const BoxConstraints.tightFor(
                width: _size,
                height: _size,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CrateReward extends StatefulWidget {
  const _CrateReward({required this.crate});
  final Crate crate;

  @override
  State<_CrateReward> createState() => _CrateRewardState();
}

class _CrateRewardState extends State<_CrateReward> {
  bool _busy = false;
  String? _error;

  bool _current() => mounted && ModalRoute.isCurrentOf(context) == true;

  Future<void> _claim() async {
    if (_busy) return;
    final ads = context.read<AdService>();
    final model = context.read<AppModel>();
    final vm = CrateViewModel(model: model, ads: ads);
    setState(() {
      _busy = true;
      _error = null;
    });
    var result = (shown: false, claimed: false);
    try {
      result = await vm.claimWithVideo(widget.crate, canPresent: _current);
    } finally {
      if (mounted && !result.claimed && model.fallingCrate == widget.crate) {
        setState(() {
          _busy = false;
          _error = result.shown
              ? 'The video ended before the reward was ready. No coins were added. Try again.'
              : 'No video is available right now. Try again shortly.';
        });
      }
    }
    if (!mounted) return;
    if (result.claimed || model.fallingCrate != widget.crate) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: GameDialog(
      art: TweenAnimationBuilder<double>(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        tween: Tween(begin: .92, end: 1),
        curve: Curves.easeOut,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: const SemanticAssetImage(
          SemanticAsset.supplyCrate,
          size: 84,
          fallback: Icon(Icons.inventory_2_rounded, size: 56),
        ),
      ),
      title: 'Supply crate',
      body: 'Finish the video to earn the coins in this crate.',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(child: RewardAmount(widget.crate.coins, size: 40)),
          // Reserved height so an error never resizes the dialog.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error ?? '',
                  textAlign: TextAlign.center,
                  style: GameText.label(context.palette)
                      .copyWith(color: context.palette.mutedInk),
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (kDebugMode && widget.crate.id.startsWith('crate/debug/')) ...[
          ActionPill(
            label: 'Simulate failure',
            onTap: _busy
                ? null
                : () => setState(
                    () => _error =
                        'No video is available right now. Try again shortly.',
                  ),
          ),
          ActionPill(
            label: 'Simulate reward',
            onTap: _busy
                ? null
                : () async {
                    final model = context.read<AppModel>();
                    if (await model.claimVerifiedCrate(
                          widget.crate,
                          widget.crate.id,
                        ) &&
                        mounted) {
                      Navigator.of(this.context).pop();
                    }
                  },
          ),
        ],
        GameButton(
          label: 'Not now',
          variant: GameButtonVariant.tertiary,
          expand: false,
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
        ),
        GameButton(
          label: _busy ? 'Opening…' : 'Watch ad to open',
          variant: GameButtonVariant.rewarded,
          expand: false,
          loading: _busy,
          onPressed: _claim,
        ),
      ],
    ),
  );
}
