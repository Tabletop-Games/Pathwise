import '../logic/ad_service.dart';

/// An ad being shown is not evidence of a payout. Only accept an earned
/// callback for this presentation, and wait for its save to settle.
Future<bool> claimWithVideo(
  AdService ads,
  RewardPlacement placement,
  Future<bool> Function(String) onEarned, {
  required bool Function() canPresent,
}) async {
  if (!canPresent()) return false;
  if (!ads.readyFor(placement)) {
    var preparing = true;
    try {
      final ready = await ads
          .prepareRewardVideo(
            placement,
            canPresent: () => preparing && canPresent(),
          )
          .timeout(const Duration(seconds: 10), onTimeout: () => false);
      if (!ready) return false;
    } finally {
      preparing = false;
    }
  }
  if (!canPresent()) return false;
  var accepting = true;
  var claimed = false;
  try {
    await ads.watchVideo(
      (receipt) async {
        if (!accepting || receipt.trim().isEmpty) return false;
        accepting = false;
        claimed = await onEarned(receipt);
        return claimed;
      },
      placement: placement,
      canPresent: canPresent,
      waitForReward: true,
    );
    return claimed;
  } finally {
    accepting = false;
  }
}
