import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../services/storage_service.dart';
import 'language_screen.dart';
import 'per_app_vpn_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _storage = StorageService();
  String _language = defaultLanguageCode;
  bool _lightTheme = false;
  bool _perAppVpnEnabled = false;
  int _selectedAppCount = 0;

  bool get _fa => usesPersianText(_language);
  TextDirection get _textDirection =>
      isRtlLanguage(_language) ? TextDirection.rtl : TextDirection.ltr;

  @override
  void initState() {
    super.initState();
    _storage.readLanguage().then((value) {
      if (mounted) setState(() => _language = value);
    });
    _storage.readLightTheme().then((value) {
      if (mounted) setState(() => _lightTheme = value);
    });
    unawaited(_loadPerAppState());
  }

  Future<void> _loadPerAppState() async {
    final enabled = await _storage.readPerAppVpnEnabled();
    final selected = await _storage.readPerAppVpnApps();
    if (mounted) {
      setState(() {
        _perAppVpnEnabled = enabled;
        _selectedAppCount = selected.length;
      });
    }
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(5, 18, 5, 8),
        child: Text(
          title,
          style: const TextStyle(
            color: Color(0xFF8E8C98),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _settingsCard(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color:
              _lightTheme ? const Color(0xFFFFFFFF) : const Color(0xFF191820),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color:
                _lightTheme ? const Color(0xFFD8E3F0) : const Color(0xFF2B2933),
          ),
        ),
        child: Column(children: children),
      );

  Widget _comingSoonRow({
    required IconData icon,
    required String title,
    required String subtitle,
  }) =>
      ListTile(
        enabled: false,
        leading: Icon(icon, color: const Color(0xFF777580), size: 20),
        title: Text(
          title,
          style: TextStyle(
            color:
                _lightTheme ? const Color(0xFF314762) : const Color(0xFFB4B2BD),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color:
                _lightTheme ? const Color(0xFF71839B) : const Color(0xFF777580),
            fontSize: 10,
          ),
        ),
        trailing: Text(
          _fa ? 'به‌زودی' : 'Soon',
          style: TextStyle(
            color:
                _lightTheme ? const Color(0xFF8192A8) : const Color(0xFF66646F),
            fontSize: 9,
          ),
        ),
        dense: true,
      );

  Future<void> _changeTheme(bool value) async {
    await _storage.writeLightTheme(value);
    if (mounted) setState(() => _lightTheme = value);
  }

  Future<void> _openLanguage() async {
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => LanguageScreen(selectedCode: _language),
      ),
    );
    if (!mounted || selected == null) return;
    await _storage.writeLanguage(selected);
    if (mounted) setState(() => _language = selected);
  }

  Future<void> _openPerAppVpn() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PerAppVpnScreen(language: _language)),
    );
    if (mounted) await _loadPerAppState();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: _textDirection,
        child: Scaffold(
          backgroundColor:
              _lightTheme ? const Color(0xFFF2F6FC) : const Color(0xFF100F15),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(17, 10, 17, 24),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: _fa ? 'بستن' : 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Color(0xFFB8B6C1),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _fa ? 'تنظیمات' : 'Settings',
                      style: const TextStyle(
                        color: Color(0xFFF0EFF4),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Icon(
                      Icons.tune_rounded,
                      color: _lightTheme
                          ? const Color(0xFF49688F)
                          : const Color(0xFFE0DFE6),
                      size: 20,
                    ),
                  ],
                ),
                _sectionTitle(_fa ? 'حساب کاربری' : 'Account'),
                _settingsCard([
                  _comingSoonRow(
                    icon: Icons.person_add_alt_1_rounded,
                    title: _fa ? 'عضو شدن' : 'Join',
                    subtitle: _fa
                        ? 'ساخت و مدیریت حساب کاربری به‌زودی'
                        : 'Account creation and management coming soon',
                  ),
                ]),
                _sectionTitle(_fa ? 'شبکه' : 'Network'),
                _settingsCard([
                  ListTile(
                    leading: const Icon(
                      Icons.call_split_rounded,
                      color: Color(0xFF7EA6FF),
                      size: 20,
                    ),
                    title: Text(
                      _fa ? 'تونل برنامه‌های گوشی' : 'Per-app VPN',
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFE0DFE7),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      !_perAppVpnEnabled
                          ? (_fa ? 'خاموش' : 'Off')
                          : _selectedAppCount == 0
                              ? (_fa
                                  ? 'روشن — برنامه‌ای انتخاب نشده است'
                                  : 'On — no apps selected yet')
                              : (_fa
                                  ? 'روشن — $_selectedAppCount برنامه از VPN استفاده می‌کند'
                                  : 'On — $_selectedAppCount apps use the VPN'),
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF71839B)
                            : const Color(0xFF9A98A5),
                        fontSize: 10,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFF777580),
                      size: 20,
                    ),
                    onTap: _openPerAppVpn,
                    dense: true,
                  ),
                ]),
                _sectionTitle(_fa ? 'نمایش' : 'Appearance'),
                _settingsCard([
                  SwitchListTile(
                    secondary: Icon(
                      _lightTheme
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      color: const Color(0xFF4D91FF),
                      size: 20,
                    ),
                    title: Text(
                      _fa ? 'حالت روشن' : 'Light theme',
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFE0DFE7),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      _fa
                          ? 'با خاموش کردن، حالت تیره فعال می‌شود'
                          : 'Turn off to use the dark theme',
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF71839B)
                            : const Color(0xFF9A98A5),
                        fontSize: 10,
                      ),
                    ),
                    value: _lightTheme,
                    activeColor: const Color(0xFF2878E8),
                    onChanged: _changeTheme,
                    dense: true,
                  ),
                ]),
                _sectionTitle(_fa ? 'برنامه' : 'Application'),
                _settingsCard([
                  ListTile(
                    leading: const Icon(
                      Icons.language_rounded,
                      color: Color(0xFF7EA6FF),
                      size: 20,
                    ),
                    title: Text(
                      _fa ? 'زبان' : 'Language',
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFE0DFE7),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      languageName(_language),
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF71839B)
                            : const Color(0xFF9A98A5),
                        fontSize: 10,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFF777580),
                      size: 20,
                    ),
                    onTap: _openLanguage,
                    dense: true,
                  ),
                  Divider(
                    height: 1,
                    color: _lightTheme
                        ? const Color(0xFFD8E3F0)
                        : const Color(0xFF2B2933),
                  ),
                  _comingSoonRow(
                    icon: Icons.mail_outline_rounded,
                    title: _fa ? 'تماس با ما' : 'Contact us',
                    subtitle: _fa
                        ? 'راه ارتباطی رسمی هنوز ثبت نشده است'
                        : 'An official contact channel has not been configured',
                  ),
                  Divider(
                    height: 1,
                    color: _lightTheme
                        ? const Color(0xFFD8E3F0)
                        : const Color(0xFF2B2933),
                  ),
                  _comingSoonRow(
                    icon: Icons.help_outline_rounded,
                    title: _fa ? 'سؤالات متداول' : 'Frequently asked questions',
                    subtitle: _fa
                        ? 'راهنمای برنامه در حال آماده‌سازی است'
                        : 'The app guide is being prepared',
                  ),
                  Divider(
                    height: 1,
                    color: _lightTheme
                        ? const Color(0xFFD8E3F0)
                        : const Color(0xFF2B2933),
                  ),
                  _comingSoonRow(
                    icon: Icons.privacy_tip_outlined,
                    title: _fa ? 'سیاست حفظ حریم خصوصی' : 'Privacy policy',
                    subtitle: _fa
                        ? 'پیش از انتشار عمومی باید تکمیل شود'
                        : 'Must be completed before public release',
                  ),
                  Divider(
                    height: 1,
                    color: _lightTheme
                        ? const Color(0xFFD8E3F0)
                        : const Color(0xFF2B2933),
                  ),
                  _comingSoonRow(
                    icon: Icons.description_outlined,
                    title: _fa ? 'شرایط استفاده از خدمات' : 'Terms of service',
                    subtitle: _fa
                        ? 'پیش از انتشار عمومی باید تکمیل شود'
                        : 'Must be completed before public release',
                  ),
                  Divider(
                    height: 1,
                    color: _lightTheme
                        ? const Color(0xFFD8E3F0)
                        : const Color(0xFF2B2933),
                  ),
                  ListTile(
                    enabled: false,
                    leading: const Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFF777580),
                      size: 20,
                    ),
                    title: Text(
                      _fa ? 'نسخه برنامه' : 'App version',
                      style: const TextStyle(
                        color: Color(0xFFB4B2BD),
                        fontSize: 13,
                      ),
                    ),
                    trailing: const Text(
                      '0.1.0',
                      style: TextStyle(color: Color(0xFF777580), fontSize: 11),
                    ),
                    dense: true,
                  ),
                ]),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    'NOVA VPN',
                    style: TextStyle(
                      color: (_lightTheme
                              ? const Color(0xFF617B9D)
                              : const Color(0xFF777580))
                          .withValues(alpha: .8),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
