/// AdMob identifiers are supplied only after the NOVA VPN AdMob account
/// and ad units have been created. Empty values keep ads disabled.
class AdMobConfig {
  AdMobConfig._();

  static const String appId = String.fromEnvironment('ADMOB_APP_ID');
  static const String interstitialAdUnitId =
      String.fromEnvironment('ADMOB_INTERSTITIAL_AD_UNIT_ID');

  static bool get isConfigured =>
      appId.trim().isNotEmpty && interstitialAdUnitId.trim().isNotEmpty;
}
