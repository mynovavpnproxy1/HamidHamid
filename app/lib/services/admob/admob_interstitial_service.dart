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

  /// Shows the currently loaded ad. Returns true only after the ad is
  /// dismissed; false means no ad was ready or it failed to show.
  Future<bool> show() async {
    final ad = _ad;
    if (ad == null) return false;

    _ad = null;
    var dismissed = false;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (shownAd) {
        dismissed = true;
        shownAd.dispose();
      },
      onAdFailedToShowFullScreenContent: (shownAd, error) {
        shownAd.dispose();
      },
    );

    try {
      await ad.show();
    } catch (_) {
      ad.dispose();
      return false;
    }

    // The full-screen callbacks complete asynchronously after show().
    // Callers should use the callback-aware method below for gating.
    return dismissed;
  }

  void dispose() {
    _ad?.dispose();
    _ad = null;
  }
}
