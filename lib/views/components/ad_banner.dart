import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/ad_service.dart';
import '../../model/app_model.dart';

/// Owns a banner for the lifetime of one route so short navigation keeps it warm.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});
  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  static const double _fallbackHeight = 50;
  Timer? _retry;
  int _failures = 0;
  BannerAd? _ad;
  bool _loaded = false;
  double _reservedHeight = _fallbackHeight;
  (int, Orientation, int)? _request;

  @override
  Widget build(BuildContext context) {
    final ads = context.watch<AdService>();
    final adFree = context.select((AppModel model) => model.adFree);
    final active = ModalRoute.isCurrentOf(context) == true;
    final online = context.select((AppModel model) => model.onlineReady);
    if (adFree || !ads.canLoadBanner || !ads.bannerConfigured) {
      if (_request != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _discard();
        });
      }
      return const SizedBox.shrink();
    }
    if (MediaQuery.sizeOf(context).height < 570) {
      return const SizedBox.shrink();
    }
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final orientation = MediaQuery.orientationOf(context);
          final request = (
            bounds.maxWidth.floor(),
            orientation,
            ads.consentRevision,
          );
          if (active && online && _request != request) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _request != request && _canLoad(ads, request))
                unawaited(_load(ads, request));
            });
          }
          final ad = _ad;
          final ready = _loaded && ad != null && _request == request;
          final height = ready ? ad.size.height.toDouble() : _reservedHeight;
          return SizedBox(
            height: height,
            child: ready
                ? Center(
                    heightFactor: 1,
                    child: SizedBox(
                      width: ad.size.width.toDouble(),
                      height: height,
                      child: AdWidget(ad: ad),
                    ),
                  )
                : const SizedBox.shrink(),
          );
        },
      ),
    );
  }

  bool _canLoad(AdService ads, (int, Orientation, int) request) {
    final model = context.read<AppModel>();
    return ads.canStartBannerRequest &&
        ads.consentRevision == request.$3 &&
        model.onlineReady &&
        !model.adFree &&
        ModalRoute.isCurrentOf(context) == true;
  }

  void _retryLater() {
    setState(() => _discard(keepRequest: true));
    const delays = [15, 30, 60];
    final seconds = delays[_failures.clamp(0, delays.length - 1)];
    _failures++;
    _retry = Timer(Duration(seconds: seconds), () {
      if (mounted) setState(() => _request = null);
    });
  }

  Future<void> _load(AdService ads, (int, Orientation, int) request) async {
    _discard();
    _request = request;
    try {
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(
        request.$1,
      );
      if (!mounted || _request != request) return;
      if (size == null || !_canLoad(ads, request)) {
        _retryLater();
        return;
      }
      setState(() => _reservedHeight = size.height.toDouble());
      final ad = BannerAd(
        size: size,
        adUnitId: ads.bannerUnit,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (!mounted || _ad != ad) return;
            _failures = 0;
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, error) {
            if (mounted && _ad == ad) _retryLater();
            debugPrint('Pathwise banner load failed (${error.code}).');
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (_) {
      if (mounted && _request == request && _retry == null) _retryLater();
    }
  }

  void _discard({bool keepRequest = false}) {
    _retry?.cancel();
    _retry = null;
    unawaited(_ad?.dispose());
    _ad = null;
    _loaded = false;
    if (!keepRequest) _request = null;
  }

  @override
  void dispose() {
    _discard();
    super.dispose();
  }
}
