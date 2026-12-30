import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/ad_service.dart';
import '../../logic/banner_inventory.dart';
import '../../model/app_model.dart';

class AdBanner extends StatefulWidget {
  const AdBanner({super.key});
  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerInventory? _inventory;
  BannerSlot? _pending;

  @override
  Widget build(BuildContext context) {
    final ads = context.watch<AdService>();
    final inventory = ads.banners;
    if (_inventory != inventory) _inventory?.detach(this);
    _inventory = inventory;
    final adFree = context.select((AppModel model) => model.adFree);
    final active = ModalRoute.isCurrentOf(context) == true;
    final online = context.select((AppModel model) => model.onlineReady);
    final window = MediaQuery.sizeOf(context);
    final density = MediaQuery.devicePixelRatioOf(context);
    _pending = null;
    if (adFree ||
        !ads.enabled ||
        !ads.bannerConfigured ||
        window.height < 570) {
      inventory.detach(this);
      return const SizedBox.shrink();
    }
    // Reserve the anchored adaptive upper bound before consent, sizing or
    // network callbacks. Never derive gameplay constraints from the creative.
    final height = (window.height * .15).ceil();
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final width = bounds.maxWidth.floor();
          if (width < 320) {
            inventory.detach(this);
            return const SizedBox.shrink();
          }
          final slot = (
            width: width,
            height: height,
            density: density,
            consent: ads.consentRevision,
          );
          final eligible = active && online && ads.canStartBannerRequest;
          _pending = eligible ? slot : null;
          if (!eligible) inventory.detach(this);
          return SizedBox(
            height: height.toDouble(),
            child: ListenableBuilder(
              listenable: inventory,
              builder: (context, _) {
                if (!eligible) return const SizedBox.shrink();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted &&
                      context.mounted &&
                      _pending == slot &&
                      ads.canStartBannerRequest &&
                      ads.consentRevision == slot.consent &&
                      !context.read<AppModel>().adFree &&
                      context.read<AppModel>().onlineReady &&
                      ModalRoute.isCurrentOf(context) == true) {
                    inventory.attach(this, slot, ads.bannerUnit);
                  }
                });
                final ad = inventory.visible(this, slot);
                if (ad == null) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    width: ad.size.width.toDouble(),
                    height: ad.size.height.toDouble(),
                    child: AdWidget(key: ObjectKey(ad), ad: ad),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _inventory?.detach(this);
    super.dispose();
  }
}
