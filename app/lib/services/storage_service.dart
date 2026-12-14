import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_language.dart';

class StorageService {
  static const _serverKey = 'nova.selected_server';
  static const _languageKey = 'nova.language';
  static const _lightThemeKey = 'nova.light_theme';
  static const _favoriteServersKey = 'nova.favorite_servers';
  static const _perAppVpnKey = 'nova.per_app_vpn_enabled';
  static const _perAppVpnAppsKey = 'nova.per_app_vpn_apps';

  Future<String?> readServerId() async =>
      (await SharedPreferences.getInstance()).getString(_serverKey);

  Future<void> writeServerId(String id) async =>
      (await SharedPreferences.getInstance()).setString(_serverKey, id);

  Future<String> readLanguage() async {
    final value = (await SharedPreferences.getInstance()).getString(
      _languageKey,
    );
    return isSupportedLanguage(value) ? value! : defaultLanguageCode;
  }

  Future<void> writeLanguage(String language) async {
    final value =
        isSupportedLanguage(language) ? language : defaultLanguageCode;
    await (await SharedPreferences.getInstance()).setString(
      _languageKey,
      value,
    );
  }

  Future<bool> readLightTheme() async =>
      (await SharedPreferences.getInstance()).getBool(_lightThemeKey) ?? false;

  Future<void> writeLightTheme(bool enabled) async =>
      (await SharedPreferences.getInstance()).setBool(_lightThemeKey, enabled);

  Future<List<String>> readFavoriteServerIds() async =>
      (await SharedPreferences.getInstance()).getStringList(
        _favoriteServersKey,
      ) ??
      <String>[];

  Future<bool> toggleFavoriteServer(String serverId) async {
    final preferences = await SharedPreferences.getInstance();
    final ids = preferences.getStringList(_favoriteServersKey) ?? <String>[];
    final isFavorite = ids.contains(serverId);
    if (isFavorite) {
      ids.remove(serverId);
    } else {
      ids.insert(0, serverId);
    }
    await preferences.setStringList(_favoriteServersKey, ids);
    return !isFavorite;
  }

  Future<bool> readPerAppVpnEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_perAppVpnKey) ?? false;

  Future<void> writePerAppVpnEnabled(bool enabled) async =>
      (await SharedPreferences.getInstance()).setBool(_perAppVpnKey, enabled);

  Future<List<String>> readPerAppVpnApps() async {
    final preferences = await SharedPreferences.getInstance();
    return normalizePackageNames(
      preferences.getStringList(_perAppVpnAppsKey) ?? const <String>[],
    );
  }

  Future<void> writePerAppVpnApps(Iterable<String> packageNames) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(
      _perAppVpnAppsKey,
      normalizePackageNames(packageNames),
    );
  }
}

/// Trims, de-duplicates, and sorts Android package names before persistence.
List<String> normalizePackageNames(Iterable<String> packageNames) {
  final unique = <String>{};
  for (final packageName in packageNames) {
    final normalized = packageName.trim();
    if (normalized.isNotEmpty) unique.add(normalized);
  }
  return unique.toList()..sort();
}
