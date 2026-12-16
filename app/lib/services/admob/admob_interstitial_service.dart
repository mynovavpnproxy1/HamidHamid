import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'admob_config.dart';

/// Owns the lifecycle of the NOVA VPN interstitial ad.
///
/// The Android build must also place [AdMobConfig.appId] in the
/// AndroidManifest.xml application metadata before enabling initialization.
/// No placeholder or test identifiers are used by this service.
class AdMobInterstitialService {
  AdMobInterstitialService._();

  static final AdMobInterstitialService instance =
      AdMobInterstitialService._();

  InterstitialAd? _ad;
  bool _initializationAttempted = false;
  bool _isLoading = false;

  bool get isReady => _ad != null;

  Future<bool> initialize() async {
    if (!AdMobConfig.isConfigured) return false;
    if (_initializationAttempted) return true;

    _initializationAttempted = true;
    await MobileAds.instance.initialize();
    return true;
  }

  Future<void> load() async {
    if (!AdMobConfig.isConfigured || !_initializationAttempted) return;
    if (_isLoading || _ad != null) return;

    _isLoading = true;
    await InterstitialAd.load(
      adUnitId: AdMobConfig.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _ad = ad;
          _isLoading = false;
        },
        onAdFailedToLoad: (error) {
          _ad = null;
          _isLoading = false;
        },
      ),
    );
  }

  /// Returns true only when the full-screen ad is dismissed.
  /// A missing ad or a show failure returns false.
  Future<bool> show() async {
    final ad = _ad;
    if (ad == null) return false;

    _ad = null;
    final result = Completer<bool>();

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (shownAd) {
        shownAd.dispose();
        if (!result.isCompleted) result.complete(true);
      },
      onAdFailedToShowFullScreenContent: (shownAd, error) {
        shownAd.dispose();
        if (!result.isCompleted) result.complete(false);
      },
    );

    try {
      await ad.show();
      return await result.future;
    } catch (_) {
      ad.dispose();
      if (!result.isCompleted) result.complete(false);
      return false;
    }
  }

  void dispose() {
    _ad?.dispose();
    _ad = null;
  }
}
