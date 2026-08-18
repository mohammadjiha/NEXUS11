import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../features/auth/data/auth_repository.dart';
import '../services/ad_manager.dart';

class AdNativeWidget extends ConsumerStatefulWidget {
  const AdNativeWidget({super.key});

  @override
  ConsumerState<AdNativeWidget> createState() => _AdNativeWidgetState();
}

class _AdNativeWidgetState extends ConsumerState<AdNativeWidget> {
  NativeAd? _nativeAd;
  bool _isLoaded = false;

  final String adUnitId = Platform.isAndroid
      ? 'ca-app-pub-5042589312000747/3877840256' // NEXUS Android - Native (live)
      : 'ca-app-pub-5042589312000747/8946283775'; // NEXUS iOS - Native (live)

  @override
  void initState() {
    super.initState();
    _loadAd();
  }

  void _loadAd() {
    _nativeAd = NativeAd(
      adUnitId: adUnitId,
      // If nativeTemplateStyle is provided, it uses the Dart-side templates.
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.medium,
        mainBackgroundColor: Colors.white,
        cornerRadius: 16.0,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white,
          backgroundColor: const Color(0xFF007AFF),
          style: NativeTemplateFontStyle.bold,
          size: 16.0,
        ),
        primaryTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFF1C1C1E),
          backgroundColor: Colors.transparent,
          style: NativeTemplateFontStyle.bold,
          size: 16.0,
        ),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFF8E8E93),
          backgroundColor: Colors.transparent,
          style: NativeTemplateFontStyle.normal,
          size: 14.0,
        ),
        tertiaryTextStyle: NativeTemplateTextStyle(
          textColor: const Color(0xFF8E8E93),
          backgroundColor: Colors.transparent,
          style: NativeTemplateFontStyle.normal,
          size: 14.0,
        ),
      ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (mounted) {
            setState(() {
              _isLoaded = true;
            });
          }
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('NativeAd failed to load: $err');
          ad.dispose();
        },
      ),
      request: const AdRequest(),
    )..load();
  }

  @override
  void dispose() {
    _nativeAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserModelProvider).asData?.value;
    final isPremium = AdManager().isUserPremium(currentUser);

    if (isPremium) {
      return const SizedBox.shrink();
    }

    if (_isLoaded && _nativeAd != null) {
      return Container(
        height: 320, // Medium native template typically takes up to 320 height
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              spreadRadius: 0,
              offset: const Offset(0, 4),
            )
          ]
        ),
        clipBehavior: Clip.hardEdge,
        alignment: Alignment.center,
        child: AdWidget(ad: _nativeAd!),
      );
    }
    return const SizedBox(height: 50); // placeholder size while loading
  }
}
