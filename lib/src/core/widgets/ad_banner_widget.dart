import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import '../../features/auth/data/auth_repository.dart';
import '../services/ad_manager.dart';

/// Height (in logical pixels) currently occupied by the persistent banner that
/// sits above the bottom nav bar — 0 when no ad is loaded.
///
/// The dashboard feeds this into the tab subtree's MediaQuery bottom padding,
/// so every screen that uses SafeArea automatically gains the extra clearance
/// and nothing ends up hidden underneath the banner.
///
/// NotifierProvider (not StateProvider) — Riverpod 3 dropped StateProvider,
/// and this matches the pattern used elsewhere in the app.
final adBannerHeightProvider =
    NotifierProvider<AdBannerHeightNotifier, double>(
  AdBannerHeightNotifier.new,
);

class AdBannerHeightNotifier extends Notifier<double> {
  @override
  double build() => 0;

  void setHeight(double height) => state = height;
}

/// Gap under the ad so it never sits flush against the nav icons (accidental
/// clicks are an AdMob policy risk).
const double _kBannerBottomGap = 6;

/// How long a banner waits after its screen opens before requesting an ad.
const Duration _kBannerLoadDelay = Duration(milliseconds: 1200);

class AdBannerWidget extends ConsumerStatefulWidget {
  /// When true, this banner publishes its height to [adBannerHeightProvider].
  /// Only the persistent banner pinned above the bottom nav bar should do this
  /// — inline banners inside a scrolling list must not, since they don't
  /// overlay anything.
  final bool reportHeight;

  const AdBannerWidget({super.key, this.reportHeight = false});

  @override
  ConsumerState<AdBannerWidget> createState() => _AdBannerWidgetState();
}

class _AdBannerWidgetState extends ConsumerState<AdBannerWidget> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;

  final adUnitId = Platform.isAndroid
      ? 'ca-app-pub-5042589312000747/6483771960' // NEXUS Android - Banner (live)
      : 'ca-app-pub-5042589312000747/8908318422'; // NEXUS iOS - Banner (live)

  Timer? _deferredLoad;

  @override
  void initState() {
    super.initState();
    // Not on the first frame: the screen under the banner is fetching its
    // own data then, and an ad request (plus the ad's creative and its
    // trackers) competes with it for the same connection. The banner slot
    // stays empty until the ad is in anyway, so a short wait costs nothing
    // visible and lets the content land first.
    _deferredLoad = Timer(_kBannerLoadDelay, () {
      if (mounted) _loadAd();
    });
  }

  void _publishHeight(double height) {
    if (!widget.reportHeight) return;
    // Deferred: the ad callbacks can land mid-build, and writing to a provider
    // during a build throws.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(adBannerHeightProvider.notifier).setHeight(height);
    });
  }

  void _loadAd() {
    _bannerAd = BannerAd(
      adUnitId: adUnitId,
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (mounted) {
            setState(() {
              _isLoaded = true;
            });
            _publishHeight(
              (ad as BannerAd).size.height.toDouble() + _kBannerBottomGap,
            );
          }
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('BannerAd failed to load: $err');
          ad.dispose();
          _publishHeight(0);
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _deferredLoad?.cancel();
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Check if user is premium
    final currentUser = ref.watch(currentUserModelProvider).asData?.value;
    final isPremium = AdManager().isUserPremium(currentUser);

    if (isPremium) {
      return const SizedBox.shrink(); // Hide ad for premium users
    }

    if (_isLoaded && _bannerAd != null) {
      return Container(
        color: Hp.fill,
        alignment: Alignment.center,
        width: double.infinity,
        padding: const EdgeInsets.only(bottom: _kBannerBottomGap),
        child: SizedBox(
          width: _bannerAd!.size.width.toDouble(),
          height: _bannerAd!.size.height.toDouble(),
          child: AdWidget(ad: _bannerAd!),
        ),
      );
    }
    // Collapse to nothing until an ad actually loads. A fixed placeholder left
    // an empty strip hovering above the bottom nav bar whenever no ad filled.
    return const SizedBox.shrink();
  }
}
