import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/ad_service.dart';
import '../../logic/billing_service.dart';
import '../../model/app_model.dart';
import '../../model/economy.dart';
import '../../ui/game_components.dart';
import '../../ui/game_ui.dart';
import '../../viewmodels/reward_claim_viewmodel.dart';

/// Shared by falling crates and the existing discovery reveal.
class RewardActions extends StatefulWidget {
  const RewardActions({
    required this.placement,
    required this.choice,
    required this.onFree,
    required this.onEarned,
    this.onClaimed,
    this.onDismiss,
    super.key,
  });

  final RewardPlacement placement;
  final RewardChoice? choice;
  final Future<bool> Function() onFree;
  final Future<bool> Function(String)? onEarned;
  final VoidCallback? onClaimed;
  final VoidCallback? onDismiss;

  @override
  State<RewardActions> createState() => _RewardActionsState();
}

class _RewardActionsState extends State<RewardActions> {
  bool? _video;
  String? _error;

  Future<void> _claim(bool video) async {
    if (_video != null) return;
    final model = context.read<AppModel>();
    final earned = widget.onEarned;
    if (earned == null || model.storageError) return;
    setState(() {
      _video = video;
      _error = null;
    });
    var claimed = false;
    try {
      claimed = video
          ? await claimWithVideo(
              context.read<AdService>(),
              widget.placement,
              earned,
              canPresent: () =>
                  mounted &&
                  model.onlineReady &&
                  ModalRoute.isCurrentOf(context) == true,
            )
          : await widget.onFree();
    } catch (_) {
      // A platform failure leaves the same saved offer available.
    }
    if (!mounted) return;
    if (claimed) {
      widget.onClaimed?.call();
    } else {
      setState(() {
        _video = null;
        _error = model.storageError || !video
            ? 'Could not save. Try again.'
            : 'Video not completed. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<AppModel>();
    final busy = _video != null;
    final disabled =
        busy ||
        model.storageError ||
        widget.onEarned == null ||
        (context.watch<BillingService?>()?.buying ?? false);
    final choice = widget.choice;
    String amount(int n) {
      if (!choice!.hints) return '$n coins';
      return n == 1 ? '1 hint' : '$n hints';
    }

    final message = !model.onlineReady ? 'Video unavailable offline' : _error;
    return PopScope(
      canPop: !busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (choice != null) ...[
            GameButton(
              label: 'Claim ${amount(choice.free)} free',
              variant: GameButtonVariant.secondary,
              loading: _video == false,
              onPressed: disabled ? null : () => _claim(false),
            ),
            const SizedBox(height: 8),
          ],
          GameButton(
            label: _video == true
                ? 'Preparing video…'
                : choice == null
                ? 'Watch ad to claim'
                : 'Watch ad for ${amount(choice.enhanced)}',
            variant: GameButtonVariant.rewarded,
            loading: _video == true,
            onPressed: disabled || !model.onlineReady
                ? null
                : () => _claim(true),
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: GameText.caption(context.palette),
                ),
              ),
            ),
          if (widget.onDismiss != null)
            GameButton(
              label: 'Not now',
              variant: GameButtonVariant.tertiary,
              onPressed: busy ? null : widget.onDismiss,
            ),
        ],
      ),
    );
  }
}
