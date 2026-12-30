import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../model/economy.dart';
import 'ad_frequency.dart';
import 'banner_inventory.dart';

enum RewardPlacement { coins, hint, wheel, crate, boost }

/// Consent-aware cache with post-game placements and a separate opt-in video.
class AdService extends ChangeNotifier {
  AdService({
    this.reserveInterstitial,
    this.onRewardedClosed,
    this.isConnected,
    this.onAdPlayingChanged,
    bool? testAds,
  }) : _test =
           !kReleaseMode &&
           (testAds ??
               ((kDebugMode && !_isFlutterTest) ||
                   const bool.fromEnvironment('PATHWISE_ADS_TEST')));
  final Future<bool> Function()? reserveInterstitial;
  final VoidCallback? onRewardedClosed;
  final void Function(bool playing)? onAdPlayingChanged;

  /// The app's connectivity service. Falls back to a platform check when absent.
  final bool Function()? isConnected;
  final banners = BannerInventory();
  bool _adFree = false;
  Completer<void>? _dismissal;

  void setAdFree(bool value) {
    if (_adFree == value || _disposed) return;
    _adFree = value;
    if (value) {
      banners.clear();
      _interstitialRetry?.cancel();
      _interstitialRetry = null;
      unawaited(_interstitial?.$1.dispose());
      _interstitial = null;
    } else {
      _preload();
    }
    notifyListeners();
  }

  bool _reserving = false;
  final bool _test;
  static const _verifyConsent =
      kReleaseMode && bool.fromEnvironment('PATHWISE_ADS_VERIFY_CONSENT');
  static bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
  static final _enabled =
      (kDebugMode && !_isFlutterTest) ||
      const bool.fromEnvironment('PATHWISE_ADS_ENABLED');
  static const _privacyConfigured = bool.fromEnvironment(
    'PATHWISE_ADS_CONSENT_CONFIGURED',
  );

  static const _ttl = Duration(minutes: 45);
  String get _bannerUnit =>
      const String.fromEnvironment('PATHWISE_ADMOB_BANNER');
  String get _prodInterstitial =>
      const String.fromEnvironment('PATHWISE_ADMOB_INTERSTITIAL');
  String get _prodRewarded =>
      const String.fromEnvironment('PATHWISE_ADMOB_REWARDED');
  static const _network = MethodChannel('com.shenmareparas.pathwise/clock');
  final _frequency = AdFrequency(
    minimumGap: EconomyRules.automaticAdGap,
    rewardedGap: economy.afterRewardedGap,
    exitsPerInterstitial: economy.exitsPerInterstitial,
  );
  final _watch = Stopwatch()..start();
  bool _checkingReward = false;
  bool get canLoadBanner => _canRequest && enabled && !_adFree;
  bool get canStartBannerRequest => canLoadBanner && _foreground && !_disposed;
  int get consentRevision => _consentGeneration;
  String get bannerUnit =>
      _test ? 'ca-app-pub-3940256099942544/9214589741' : _bannerUnit;
  bool get bannerConfigured => _test || validAdUnit(_bannerUnit);
  Future<bool> isOnline() async {
    try {
      return await _network
              .invokeMethod<bool>('online')
              .timeout(const Duration(seconds: 2)) ==
          true;
    } on TimeoutException {
      return false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Set<String> get _productionUnits => [
    _prodInterstitial,
    _bannerUnit,
    for (final placement in RewardPlacement.values)
      if (placement != RewardPlacement.crate &&
          placement != RewardPlacement.boost)
        _unit(placement),
  ].toSet();

  bool get enabled =>
      defaultTargetPlatform == TargetPlatform.android &&
      (_test ||
          (kReleaseMode &&
              !_verifyConsent &&
              _enabled &&
              _privacyConfigured &&
              _productionUnits.length == 5 &&
              _productionUnits.every(validAdUnit)));
  static bool validAdUnit(String id) =>
      RegExp(r'^ca-app-pub-[0-9]{16}/[0-9]{10}$').hasMatch(id) &&
      !id.startsWith('ca-app-pub-3940256099942544/');
  bool get testMode => _test;
  bool get canManagePrivacy =>
      enabled ||
      (_verifyConsent && defaultTargetPlatform == TargetPlatform.android);
  bool get privacyRequired => _privacyRequired;
  bool _privacyRequired = false;
  bool _disposed = false;
  bool _canRequest = false;
  bool _preparing = false;
  Ad? _showing;
  bool get _fullScreen => _showing != null;
  bool _loadingInterstitial = false;
  final _loadingRewarded = <RewardPlacement>{};
  int _consentGeneration = 0;
  (InterstitialAd, DateTime)? _interstitial;
  final _rewarded = <RewardPlacement, (RewardedAd, DateTime)>{};
  bool readyFor(RewardPlacement placement) =>
      ready(_rewarded[placement]) && _canRequest && !_fullScreen;
  bool get wheelConfigured => enabled;
  bool get videoReady => readyFor(RewardPlacement.coins);

  /// Wait for an on-demand reward load already started by [prepare].
  Future<bool> prepareRewardVideo(
    RewardPlacement placement, {
    required bool Function() canPresent,
  }) async {
    bool isReady() =>
        placement == RewardPlacement.coins ? videoReady : readyFor(placement);
    if (!canPresent()) return false;
    if (isReady()) return true;
    await prepare(canPresent: canPresent);
    if (!canPresent()) return false;
    if (isReady()) return true;
    if (!_loadingRewarded.contains(placement)) return false;
    final loaded = Completer<bool>();
    void check() {
      if (loaded.isCompleted) return;
      if (isReady()) {
        loaded.complete(true);
      } else if (!_loadingRewarded.contains(placement)) {
        loaded.complete(false);
      }
    }

    addListener(check);
    try {
      return await loaded.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => false,
      );
    } finally {
      removeListener(check);
    }
  }

  String _unit(RewardPlacement placement) => switch (placement) {
    RewardPlacement.coins ||
    RewardPlacement.crate ||
    RewardPlacement.boost => _prodRewarded,
    RewardPlacement.hint => const String.fromEnvironment(
      'PATHWISE_ADMOB_EXTRA_HINT',
    ),
    RewardPlacement.wheel => const String.fromEnvironment(
      'PATHWISE_ADMOB_WHEEL',
    ),
  };
  String? message;

  bool ready((Ad, DateTime)? cached) =>
      cached != null && DateTime.now().difference(cached.$2) < _ttl;

  Future<void>? _warmup;

  /// Consent UI is only allowed while the initiating screen can present it.
  Future<void> prepare({required bool Function() canPresent}) async {
    if (!canManagePrivacy || _disposed || _fullScreen) return;
    final pending = _warmup;
    if (pending != null) {
      await pending;
      return;
    }
    if (_preparing) return;
    if (_canRequest) {
      _preload();
      return;
    }
    _preparing = true;
    final startup = Completer<void>();
    _warmup = startup.future;
    final updated = Completer<void>();
    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => updated.complete(),
        (error) => updated.completeError(StateError('Consent update failed')),
      );
      await updated.future.timeout(const Duration(seconds: 10));
      if (_disposed) return;
      if (!canPresent()) {
        // The player left Home during UMP. Never open a form over gameplay.
        // UMP may already permit requests based on the prior session.
        await _refreshConsent();
        return;
      }
      final form = Completer<void>();
      ConsentForm.loadAndShowConsentFormIfRequired((error) {
        if (error == null) {
          form.complete();
        } else {
          form.completeError(StateError('Consent form unavailable'));
        }
      });
      await form.future;
      await _refreshConsent();
    } catch (_) {
      if (kDebugMode)
        debugPrint('Pathwise ads: consent or initialization failed');
      _report('Ad services are currently unavailable.');
    } finally {
      _preparing = false;
      _warmup = null;
      startup.complete();
    }
  }

  Future<void> privacyOptions() async {
    if (!_privacyRequired || _fullScreen || _preparing || _disposed) return;
    _preparing = true;
    _canRequest = false;
    _consentGeneration++;
    _clearCache();
    _report(null);
    try {
      final done = Completer<void>();
      ConsentForm.showPrivacyOptionsForm((error) {
        if (error == null) {
          done.complete();
        } else {
          done.completeError(StateError('Privacy choices unavailable'));
        }
      });
      await done.future;
      await _refreshConsent();
    } catch (_) {
      _report('Privacy choices could not be loaded.');
    } finally {
      _preparing = false;
    }
  }

  Future<void> _refreshConsent() async {
    _privacyRequired =
        await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    if (_disposed) return;
    if (enabled &&
        !_disposed &&
        await ConsentInformation.instance.canRequestAds() &&
        !_disposed) {
      await MobileAds.instance.initialize();
      if (_disposed) return;
      _canRequest = true;
      if (kDebugMode) debugPrint('Pathwise ads initialized, test mode: $_test');
      _preload();
    }
    _report(null);
  }

  final _rewardRetries = <RewardPlacement, Timer>{};
  Timer? _interstitialRetry;

  void _interstitialFailed(int generation) {
    if (_disposed || generation != _consentGeneration) return;
    _loadingInterstitial = false;
    _interstitialRetry?.cancel();
    _interstitialRetry = Timer(const Duration(seconds: 30), () {
      _interstitialRetry = null;
      _preload();
    });
  }

  void _rewardLoadFailed(RewardPlacement placement, int generation) {
    if (_disposed || generation != _consentGeneration) return;
    _loadingRewarded.remove(placement);
    _rewardRetries.remove(placement)?.cancel();
    _rewardRetries[placement] = Timer(const Duration(seconds: 30), () {
      _rewardRetries.remove(placement);
      _preload();
    });
    _report('No videos available. Try again later.');
  }

  final _activeTimers = <Timer>{};

  bool _foreground = true;

  void setForeground(bool active) {
    if (_foreground == active || _disposed) return;
    _foreground = active;
    if (active) _preload();
    notifyListeners();
  }

  /// Restore authorized inventory without showing consent over a puzzle.
  void connectivityChanged() => _preload();

  void _preload() {
    if (!_canRequest ||
        _disposed ||
        !_foreground ||
        _fullScreen ||
        isConnected?.call() == false)
      return;
    final generation = _consentGeneration;
    if (!_adFree &&
        _interstitialRetry == null &&
        !_loadingInterstitial &&
        !ready(_interstitial)) {
      _interstitial?.$1.dispose();
      _interstitial = null;
      _loadingInterstitial = true;
      unawaited(
        InterstitialAd.load(
          adUnitId: _test
              ? 'ca-app-pub-3940256099942544/1033173712'
              : _prodInterstitial,
          request: const AdRequest(),
          adLoadCallback: InterstitialAdLoadCallback(
            onAdLoaded: (ad) {
              if (generation == _consentGeneration)
                _loadingInterstitial = false;
              if (_disposed ||
                  _adFree ||
                  !_canRequest ||
                  generation != _consentGeneration) {
                ad.dispose();
              } else {
                _interstitial = (ad, DateTime.now());
              }
            },
            onAdFailedToLoad: (error) {
              if (kDebugMode)
                debugPrint('Pathwise interstitial: ${adFailure(error)}');
              _interstitialFailed(generation);
            },
          ),
        ).catchError((Object _) {
          _interstitialFailed(generation);
        }),
      );
    }
    for (final placement in RewardPlacement.values) {
      if (placement == RewardPlacement.wheel && !wheelConfigured) continue;
      if (!_test && !validAdUnit(_unit(placement))) continue;
      if (_rewardRetries.containsKey(placement) ||
          ready(_rewarded[placement]) ||
          !_loadingRewarded.add(placement))
        continue;
      _rewarded.remove(placement)?.$1.dispose();
      unawaited(
        RewardedAd.load(
          adUnitId: _test
              ? 'ca-app-pub-3940256099942544/5224354917'
              : _unit(placement),
          request: const AdRequest(),
          rewardedAdLoadCallback: RewardedAdLoadCallback(
            onAdLoaded: (ad) {
              if (generation == _consentGeneration)
                _loadingRewarded.remove(placement);

              if (_disposed ||
                  !_canRequest ||
                  generation != _consentGeneration) {
                ad.dispose();
              } else {
                _rewarded[placement] = (ad, DateTime.now());
                _report(null);
              }
            },
            onAdFailedToLoad: (error) {
              if (kDebugMode)
                debugPrint(
                  'Pathwise rewarded ${placement.name}: ${adFailure(error)}',
                );
              _rewardLoadFailed(placement, generation);
            },
          ),
        ).catchError((Object _) => _rewardLoadFailed(placement, generation)),
      );
    }
  }

  Future<void> afterCompletedExit({
    required bool canPresent,
    bool Function()? stillPresent,
  }) async {
    if (!enabled || _disposed || _adFree || _reserving || _fullScreen) {
      if (kDebugMode) {
        debugPrint(
          'Pathwise interstitial skipped: enabled=$enabled disposed=$_disposed',
        );
      }
      return;
    }
    _frequency.completedExit();
    final now = _watch.elapsed;
    if (!canPresent ||
        !_foreground ||
        isConnected?.call() == false ||
        !_canRequest ||
        _fullScreen ||
        !ready(_interstitial) ||
        !_frequency.eligible(now)) {
      if (kDebugMode) {
        debugPrint(
          'Pathwise interstitial deferred: canPresent=$canPresent '
          'canRequest=$_canRequest fullScreen=$_fullScreen '
          'ready=${ready(_interstitial)} eligible=${_frequency.eligible(now)}',
        );
      }
      _preload();
      return;
    }
    final generation = _consentGeneration;
    _reserving = true;
    try {
      if (reserveInterstitial != null && !await reserveInterstitial!()) {
        if (kDebugMode) {
          debugPrint('Pathwise interstitial suppressed: reservation declined');
        }
        return;
      }
      if (_disposed ||
          !_foreground ||
          _adFree ||
          generation != _consentGeneration ||
          isConnected?.call() == false ||
          _fullScreen ||
          !_canRequest ||
          !ready(_interstitial) ||
          stillPresent?.call() == false) {
        if (kDebugMode) {
          debugPrint('Pathwise interstitial cancelled before show');
        }
        return;
      }
    } finally {
      _reserving = false;
    }
    final ad = _interstitial!.$1;
    _interstitial = null;
    _frequency.attemptedInterstitial(_watch.elapsed);
    final dismissed = _dismissal = Completer<void>();
    _showing = ad;
    onAdPlayingChanged?.call(true);
    if (kDebugMode) {
      debugPrint('Pathwise interstitial presenting');
    }
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) => _finished(ad),
      onAdFailedToShowFullScreenContent: (_, _) => _finished(ad),
    );
    try {
      await ad.show();
    } catch (_) {
      _finished(ad);
    }
    await dismissed.future;
  }

  Future<bool> watchVideo(
    Future<bool> Function(String) reward, {
    bool Function()? canPresent,
    RewardPlacement placement = RewardPlacement.coins,
    bool waitForReward = false,
  }) async {
    if (!readyFor(placement) || _disposed || _checkingReward) return false;
    _checkingReward = true;
    final online = isConnected?.call() ?? await isOnline();
    _checkingReward = false;
    if (!online ||
        !readyFor(placement) ||
        _disposed ||
        canPresent?.call() == false) {
      _report('Video unavailable. Check your connection and try again.');
      return false;
    }
    final ad = _rewarded.remove(placement)!.$1;
    _showing = ad;
    onAdPlayingChanged?.call(true);
    var granted = false;
    final settled = waitForReward ? Completer<void>() : null;
    void finishReward() {
      if (settled != null && !settled.isCompleted) settled.complete();
    }

    final id = List.generate(
      3,
      (_) => Random.secure().nextInt(1 << 32).toRadixString(16),
    ).join('-');
    var rewardApplied = false;
    var failedToShow = false;
    late final Timer expiry;
    expiry = Timer(const Duration(minutes: 3), () {
      _activeTimers.remove(expiry);
      _finished(ad);
      finishReward();
    });
    _activeTimers.add(expiry);
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) {
        expiry.cancel();
        _activeTimers.remove(expiry);
        _finished(ad);
        if (!granted) finishReward();
      },
      onAdFailedToShowFullScreenContent: (_, _) {
        expiry.cancel();
        _activeTimers.remove(expiry);
        failedToShow = true;
        _finished(ad);
        finishReward();
      },
    );
    _report(null);
    unawaited(
      ad
          .show(
            onUserEarnedReward: (_, _) async {
              if (granted || failedToShow || _disposed) return;
              granted = true;
              try {
                rewardApplied = await reward(id);
                if (!rewardApplied) {
                  _report('The video bonus could not be saved.');
                }
              } catch (_) {
                _report('The video bonus could not be saved.');
              } finally {
                finishReward();
              }
            },
          )
          .catchError((Object _) {
            expiry.cancel();
            _activeTimers.remove(expiry);
            failedToShow = true;
            _finished(ad);
            finishReward();
          }),
    );
    if (settled != null) {
      await settled.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () {},
      );
      return granted && rewardApplied;
    }
    return !failedToShow;
  }

  void _finished(Ad ad) {
    if (!identical(_showing, ad)) return;
    if (ad is RewardedAd) {
      _frequency.rewardedClosed(_watch.elapsed);
      onRewardedClosed?.call();
    }
    _showing = null;
    _dismissal?.complete();
    _dismissal = null;
    onAdPlayingChanged?.call(false);
    unawaited(ad.dispose());
    _preload();
    _report(null);
  }

  void _report(String? value) {
    if (_disposed) return;
    message = value;
    notifyListeners();
  }

  void _clearCache() {
    banners.clear();
    _interstitialRetry?.cancel();
    _interstitialRetry = null;
    _loadingInterstitial = false;
    _loadingRewarded.clear();
    for (final timer in _rewardRetries.values) {
      timer.cancel();
    }
    _rewardRetries.clear();
    _interstitial?.$1.dispose();
    for (final ad in _rewarded.values) {
      ad.$1.dispose();
    }
    _interstitial = null;
    _rewarded.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _activeTimers) {
      timer.cancel();
    }
    _activeTimers.clear();
    unawaited(_showing?.dispose());
    _showing = null;
    _dismissal?.complete();
    _dismissal = null;
    _clearCache();
    banners.dispose();
    super.dispose();
  }
}
