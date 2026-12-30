import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

typedef BannerSlot = ({int width, int height, double density, int consent});

/// One native banner per app session. Routes borrow it only while visible.
/// Successful inventory refreshes exclusively through the SDK.
class BannerInventory extends ChangeNotifier {
  BannerSlot? _slot;
  BannerAd? _ad;
  Object? _owner;
  bool _ready = false;
  int _generation = 0;
  int _failures = 0;
  Timer? _retry;
  Timer? _expiry;

  BannerAd? visible(Object owner, BannerSlot slot) =>
      _ready && identical(owner, _owner) && slot == _slot ? _ad : null;

  void attach(Object owner, BannerSlot slot, String unit) {
    _expiry?.cancel();
    if (_slot != slot) {
      clear();
      _slot = slot;
    }
    final changed = _owner != owner;
    _owner = owner;
    if (changed) notifyListeners();
    if (_ad == null && !_sizing && _retry == null) {
      unawaited(_load(slot, unit, ++_generation));
    }
  }

  void detach(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _expiry = Timer(const Duration(minutes: 2), clear);
  }

  bool _sizing = false;
  Future<void> _load(BannerSlot slot, String unit, int generation) async {
    _sizing = true;
    try {
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(
        slot.width,
      );
      if (generation != _generation) return;
      _sizing = false;
      if (_owner == null) return;
      if (size == null || size.height > slot.height || size.height <= 0) {
        _failed('size');
        return;
      }
      final ad = BannerAd(
        size: size,
        adUnitId: unit,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (ad != _ad) return;
            _failures = 0;
            _ready = true;
            if (kDebugMode)
              debugPrint('Pathwise banner loaded ${size.width}x${size.height}');
            notifyListeners();
          },
          onAdFailedToLoad: (ad, error) {
            if (ad != _ad) return;
            final reason = adFailure(error);
            if (_ready) {
              if (kDebugMode) debugPrint('Pathwise banner refresh: $reason');
              return;
            }
            _failed(reason);
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (_) {
      if (generation == _generation && !_ready) _failed('SDK unavailable');
    }
  }

  void _failed(String reason) {
    _generation++;
    _sizing = false;
    final old = _ad;
    _ad = null;
    unawaited(old?.dispose());
    const delays = [15, 30, 60, 120];
    final seconds = delays[_failures.clamp(0, delays.length - 1)];
    _failures++;
    if (kDebugMode)
      debugPrint('Pathwise banner: $reason, retry in ${seconds}s');
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      if (_owner != null) notifyListeners();
    });
  }

  void clear() {
    _generation++;
    _retry?.cancel();
    _expiry?.cancel();
    _retry = null;
    _owner = null;
    _slot = null;
    _sizing = false;
    _failures = 0;
    _ready = false;
    final old = _ad;
    _ad = null;
    unawaited(old?.dispose());
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }
}

String adFailure(LoadAdError error) => switch (error.code) {
  1 => 'invalid request',
  2 => 'network error',
  3 => 'no fill',
  _ => 'SDK error ${error.code}',
};
