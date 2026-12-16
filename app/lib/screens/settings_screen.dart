import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app.dart';
import '../localization/app_strings.dart';
import '../services/storage_service.dart';
import 'per_app_vpn_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.initialLanguage,
  });

  final String? initialLanguage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const MethodChannel _installedAppsChannel =
      MethodChannel('nova_vpn/installed_apps');

  final StorageService _storage = StorageService();
  late String _selectedLanguage;
  ValueNotifier<String>? _languageNotifier;

  static const Map<String, String> _languages = <String, String>{
    'fa': 'فارسی',
    'en': 'English',
    'ar': 'العربية',
    'tr': 'Türkçe',
    'az': 'Azərbaycan',
    'ur': 'اردو',
    'hi': 'हिन्दी',
    'bn': 'বাংলা',
    'zh': '中文',
    'ja': '日本語',
    'ko': '한국어',
    'id': 'Bahasa Indonesia',
    'ms': 'Bahasa Melayu',
    'th': 'ไทย',
    'vi': 'Tiếng Việt',
    'tl': 'Filipino',
    'ru': 'Русский',
    'uk': 'Українська',
    'de': 'Deutsch',
    'fr': 'Français',
    'es': 'Español',
    'pt': 'Português',
    'it': 'Italiano',
    'nl': 'Nederlands',
    'pl': 'Polski',
    'sv': 'Svenska',
    'no': 'Norsk',
    'da': 'Dansk',
    'fi': 'Suomi',
    'el': 'Ελληνικά',
    'he': 'עברית',
    'fa-AF': 'دری',
    'sw': 'Kiswahili',
    'ro': 'Română',
    'cs': 'Čeština',
    'hu': 'Magyar',
    'sr': 'Српски',
  };

  @override
  void initState() {
    super.initState();
    _selectedLanguage = AppStrings.normalizeCode(
      widget.initialLanguage ?? 'fa',
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final notifier = NovaVpnApp.languageNotifier(context);
    if (_languageNotifier != notifier) {
      _languageNotifier?.removeListener(_onExternalLanguageChanged);
      _languageNotifier = notifier;
      _languageNotifier?.addListener(_onExternalLanguageChanged);
    }

    final current = AppStrings.normalizeCode(
      widget.initialLanguage ?? notifier.value,
    );
    if (current != _selectedLanguage) {
      _selectedLanguage = current;
    }
  }

  void _onExternalLanguageChanged() {
    if (!mounted || _languageNotifier == null) return;
    final current = AppStrings.normalizeCode(_languageNotifier!.value);
    if (current != _selectedLanguage) {
      setState(() => _selectedLanguage = current);
    }
  }

  @override
  void dispose() {
    _languageNotifier?.removeListener(_onExternalLanguageChanged);
    super.dispose();
  }

  Future<void> _onLanguageSelected(String code) async {
    final normalized = AppStrings.normalizeCode(code);
    setState(() => _selectedLanguage = normalized);
    _languageNotifier?.value = normalized;
    try {
      await _storage.writeLanguage(normalized);
    } catch (_) {}
  }

  Future<List<InstalledAppItem>> _loadInstalledApps() async {
    final rawList =
        await _installedAppsChannel.invokeMethod<List<dynamic>>('getInstalledApps');
    if (rawList == null) return <InstalledAppItem>[];

    final apps = <InstalledAppItem>[];
    for (final item in rawList) {
      if (item is Map) {
        final name = (item['name'] as String?) ?? '';
        final packageName = (item['packageName'] as String?) ?? '';
        final icon = item['iconBytes'];
        if (packageName.isNotEmpty) {
          apps.add(
            InstalledAppItem(
              name: name.isNotEmpty ? name : packageName,
              packageName: packageName,
              iconBytes: icon is Uint8List ? icon : null,
            ),
          );
        }
      }
    }
    return apps;
  }

  Future<void> _openPerAppVpn() async {
    final savedList = await _storage.readSelectedVpnApps();
    if (!mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: Color(0xFF60A5FA)),
      ),
    );

    List<InstalledAppItem> installedApps = <InstalledAppItem>[];
    try {
      installedApps = await _loadInstalledApps();
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    if (!mounted) return;

    final updatedList = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => PerAppVpnScreen(
          apps: installedApps,
          initialSelectedPackages: savedList.toSet(),
        ),
      ),
    );

    if (updatedList != null) {
      await _storage.writeSelectedVpnApps(updatedList);
      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _openLanguagePicker() async {
    final strings = AppStrings.of(_selectedLanguage);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF101A2B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                strings.language,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: AppStrings.supportedCodes.length,
                itemBuilder: (context, index) {
                  final code = AppStrings.supportedCodes[index];
                  final nativeName = _languages[code] ?? code;
                  final isSelected = code == _selectedLanguage;
                  return ListTile(
                    title: Text(
                      nativeName,
                      style: TextStyle(
                        color: isSelected
                            ? const Color(0xFF60A5FA)
                            : Colors.white,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                    subtitle: Text(
                      code,
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    trailing: isSelected
                        ? const Icon(Icons.check_circle,
                            color: Color(0xFF60A5FA))
                        : null,
                    onTap: () => Navigator.of(context).pop(code),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

    if (chosen != null) {
      await _onLanguageSelected(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(_selectedLanguage);
    final currentLangName = _languages[_selectedLanguage] ?? _selectedLanguage;

    return Directionality(
      textDirection: strings.textDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFF091321),
        appBar: AppBar(
          backgroundColor: const Color(0xFF091321),
          title: Text(strings.settings),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              leading: const Icon(Icons.language, color: Color(0xFF60A5FA)),
              title: Text(
                strings.language,
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                '$currentLangName ($_selectedLanguage)',
                style: const TextStyle(color: Colors.white70),
              ),
              trailing:
                  const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: _openLanguagePicker,
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              leading: const Icon(Icons.apps, color: Color(0xFF60A5FA)),
              title: const Text(
                'تونل کردن برنامه‌های گوشی',
                style: TextStyle(color: Colors.white),
              ),
              trailing:
                  const Icon(Icons.chevron_right, color: Colors.white54),
              onTap: _openPerAppVpn,
            ),
          ],
        ),
      ),
    );
  }
}
