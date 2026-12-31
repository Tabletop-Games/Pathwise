import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../logic/ad_service.dart';
import '../model/app_model.dart';
import '../model/progression.dart';
import '../ui/art/game_assets.dart';
import '../ui/game_art.dart';
import '../ui/game_ui.dart';
import 'components/reward_actions.dart';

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

class _CrateReward extends StatelessWidget {
  const _CrateReward({required this.crate});
  final Crate crate;

  @override
  Widget build(BuildContext context) {
    final model = context.read<AppModel>();
    void close() => Navigator.of(context).pop();
    return GameDialog(
      art: TweenAnimationBuilder<double>(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        tween: Tween(begin: .92, end: 1),
        curve: Curves.easeOut,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: const SemanticAssetImage(SemanticAsset.supplyCrate, size: 84),
      ),
      title: 'Supply crate',
      actions: [
        RewardActions(
          placement: RewardPlacement.crate,
          choice: crate.reward,
          onFree: () => model.claimFreeCrate(crate),
          onEarned: model.crateRewardCallback(crate),
          onClaimed: close,
          onDismiss: close,
        ),
      ],
    );
  }
}
