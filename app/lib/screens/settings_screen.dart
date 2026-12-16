import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/storage_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _storage = StorageService();
  String _language = 'fa';
  bool _lightTheme = false;
  String _appVersion = '0.1.4+2132';

  bool get _fa => _language == 'fa';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        setState(() => _appVersion = '${info.version}+${info.buildNumber}');
      }
    });
    _storage.readLanguage().then((value) {
      if (mounted) setState(() => _language = value);
    });
    _storage.readLightTheme().then((value) {
      if (mounted) setState(() => _lightTheme = value);
    });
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

  Widget _divider() => Divider(
        height: 1,
        color: _lightTheme
            ? const Color(0xFFD8E3F0)
            : const Color(0xFF2B2933),
      );

  Widget _settingsCard(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color: _lightTheme ? const Color(0xFFFFFFFF) : const Color(0xFF191820),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color: _lightTheme
                ? const Color(0xFFD8E3F0)
                : const Color(0xFF2B2933),
          ),
        ),
        child: Column(children: children),
      );

  Widget _actionRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      ListTile(
        leading: Icon(icon, color: const Color(0xFF4D91FF), size: 20),
        title: Text(
          title,
          style: TextStyle(
            color: _lightTheme
                ? const Color(0xFF263B59)
                : const Color(0xFFE0DFE7),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: _lightTheme
                ? const Color(0xFF71839B)
                : const Color(0xFF9A98A5),
            fontSize: 10,
          ),
        ),
        trailing: Icon(
          _fa ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
          color: _lightTheme
              ? const Color(0xFF71839B)
              : const Color(0xFF777580),
        ),
        onTap: onTap,
        dense: true,
      );

  Future<void> _contactUs() async {
    final uri = Uri(
      scheme: 'mailto',
      path: 'novavpn.contact@proton.me',
      queryParameters: {'subject': 'NOVA VPN Support'},
    );
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _fa
                ? 'برنامه ایمیل روی دستگاه پیدا نشد. ایمیل پشتیبانی: novavpn.contact@proton.me'
                : 'No email app found. Support email: novavpn.contact@proton.me',
          ),
        ),
      );
    }
  }

  void _openPerAppVpnPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Directionality(
          textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            backgroundColor:
                _lightTheme ? const Color(0xFFF2F6FC) : const Color(0xFF100F15),
            appBar: AppBar(
              backgroundColor: _lightTheme
                  ? const Color(0xFFF2F6FC)
                  : const Color(0xFF100F15),
              foregroundColor: _lightTheme
                  ? const Color(0xFF263B59)
                  : const Color(0xFFE0DFE7),
              title: Text(
                _fa ? 'تونل برنامه‌های گوشی' : 'Per-app VPN',
                style: const TextStyle(fontSize: 16),
              ),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                Text(
                  _fa
                      ? 'در این بخش می‌توانید انتخاب کنید کدام برنامه‌های نصب‌شده روی گوشی از تونل VPN عبور کنند. به‌صورت پیش‌فرض، تمام ترافیک برنامه‌ها از مسیر امن NOVA VPN هدایت می‌شود.'
                      : 'Choose which installed apps use the VPN tunnel. By default, traffic for all apps is routed through the secure NOVA VPN connection.',
                  style: TextStyle(
                    height: 1.7,
                    fontSize: 13,
                    color: _lightTheme
                        ? const Color(0xFF314762)
                        : const Color(0xFFD4D2DC),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openInfoPage({
    required String title,
    required List<String> paragraphs,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Directionality(
          textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
          child: Scaffold(
            backgroundColor:
                _lightTheme ? const Color(0xFFF2F6FC) : const Color(0xFF100F15),
            appBar: AppBar(
              backgroundColor: _lightTheme
                  ? const Color(0xFFF2F6FC)
                  : const Color(0xFF100F15),
              foregroundColor: _lightTheme
                  ? const Color(0xFF263B59)
                  : const Color(0xFFE0DFE7),
              title: Text(title, style: const TextStyle(fontSize: 16)),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                for (final paragraph in paragraphs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: SelectableText(
                      paragraph,
                      textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
                      textAlign: TextAlign.start,
                      style: TextStyle(
                        height: 1.75,
                        fontSize: 13,
                        color: _lightTheme
                            ? const Color(0xFF314762)
                            : const Color(0xFFD4D2DC),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _changeTheme(bool value) async {
    await _storage.writeLightTheme(value);
    if (mounted) setState(() => _lightTheme = value);
  }

  Future<void> _changeLanguage(String? value) async {
    if (value == null) return;
    await _storage.writeLanguage(value);
    if (mounted) setState(() => _language = value);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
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
                      icon: Icon(
                        Icons.close_rounded,
                        color: _lightTheme
                            ? const Color(0xFF49688F)
                            : const Color(0xFFB8B6C1),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _fa ? 'تنظیمات' : 'Settings',
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFF0EFF4),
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
                _sectionTitle(_fa ? 'شبکه' : 'Network'),
                _settingsCard([
                  _actionRow(
                    icon: Icons.call_split_rounded,
                    title: _fa ? 'تونل برنامه‌های گوشی' : 'Per-app VPN',
                    subtitle: _fa
                        ? 'انتخاب برنامه‌هایی که از VPN استفاده می‌کنند'
                        : 'Choose which phone apps use the VPN',
                    onTap: _openPerAppVpnPage,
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
                    trailing: DropdownButton<String>(
                      value: _language,
                      dropdownColor: _lightTheme
                          ? const Color(0xFFFFFFFF)
                          : const Color(0xFF24222B),
                      underline: const SizedBox.shrink(),
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFE0DFE7),
                        fontSize: 12,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'fa', child: Text('فارسی')),
                        DropdownMenuItem(value: 'en', child: Text('English')),
                        DropdownMenuItem(value: 'ar', child: Text('العربية')),
                        DropdownMenuItem(value: 'tr', child: Text('Türkçe')),
                        DropdownMenuItem(value: 'az', child: Text('Azərbaycan')),
                        DropdownMenuItem(value: 'ur', child: Text('اردو')),
                        DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                        DropdownMenuItem(value: 'bn', child: Text('বাংলা')),
                        DropdownMenuItem(value: 'zh', child: Text('中文')),
                        DropdownMenuItem(value: 'ja', child: Text('日本語')),
                        DropdownMenuItem(value: 'ko', child: Text('한국어')),
                        DropdownMenuItem(
                          value: 'id',
                          child: Text('Bahasa Indonesia'),
                        ),
                        DropdownMenuItem(
                          value: 'ms',
                          child: Text('Bahasa Melayu'),
                        ),
                        DropdownMenuItem(value: 'th', child: Text('ไทย')),
                        DropdownMenuItem(
                          value: 'vi',
                          child: Text('Tiếng Việt'),
                        ),
                        DropdownMenuItem(value: 'tl', child: Text('Filipino')),
                        DropdownMenuItem(value: 'ru', child: Text('Русский')),
                        DropdownMenuItem(
                          value: 'uk',
                          child: Text('Українська'),
                        ),
                        DropdownMenuItem(value: 'de', child: Text('Deutsch')),
                        DropdownMenuItem(value: 'fr', child: Text('Français')),
                        DropdownMenuItem(value: 'es', child: Text('Español')),
                        DropdownMenuItem(value: 'pt', child: Text('Português')),
                        DropdownMenuItem(value: 'it', child: Text('Italiano')),
                        DropdownMenuItem(
                          value: 'nl',
                          child: Text('Nederlands'),
                        ),
                        DropdownMenuItem(value: 'pl', child: Text('Polski')),
                        DropdownMenuItem(value: 'sv', child: Text('Svenska')),
                        DropdownMenuItem(value: 'no', child: Text('Norsk')),
                        DropdownMenuItem(value: 'da', child: Text('Dansk')),
                        DropdownMenuItem(value: 'fi', child: Text('Suomi')),
                        DropdownMenuItem(value: 'el', child: Text('Ελληνικά')),
                        DropdownMenuItem(value: 'he', child: Text('עברית')),
                        DropdownMenuItem(value: 'fa-AF', child: Text('دری')),
                        DropdownMenuItem(value: 'sw', child: Text('Kiswahili')),
                        DropdownMenuItem(value: 'ro', child: Text('Română')),
                        DropdownMenuItem(value: 'cs', child: Text('Čeština')),
                        DropdownMenuItem(value: 'hu', child: Text('Magyar')),
                        DropdownMenuItem(value: 'sr', child: Text('Српски')),
                      ],
                      onChanged: _changeLanguage,
                    ),
                    dense: true,
                  ),
                  _divider(),
                  _actionRow(
                    icon: Icons.mail_outline_rounded,
                    title: _fa ? 'تماس با ما' : 'Contact us',
                    subtitle: 'novavpn.contact@proton.me',
                    onTap: _contactUs,
                  ),
                  _divider(),
                  _actionRow(
                    icon: Icons.help_outline_rounded,
                    title: _fa ? 'سؤالات متداول' : 'Frequently asked questions',
                    subtitle: _fa
                        ? 'راهنمای استفاده از NOVA VPN'
                        : 'NOVA VPN user guide',
                    onTap: () => _openInfoPage(
                      title: _fa
                          ? 'سؤالات متداول'
                          : 'Frequently asked questions',
                      paragraphs: _fa
                          ? [
                              '۱. آیا استفاده از NOVA VPN رایگان است؟\nبله، NOVA VPN کاملاً رایگان است و هیچ هزینه یا اشتراکی از کاربران دریافت نمی‌کند. هزینه‌های نگهداری سرورها از طریق تبلیغات درون‌برنامه‌ای (Google AdMob) تأمین می‌شود.',
                              '۲. آیا برای استفاده نیاز به ثبت‌نام یا وارد کردن ایمیل است؟\nخیر. برنامه هیچ نیازی به ساخت حساب کاربری، وارد کردن ایمیل یا شماره تلفن ندارد. بلافاصله پس از نصب می‌توانید کشور موردنظر یا حالت انتخاب خودکار را برگزینید و دکمه اتصال را بزنید.',
                              '۳. چرا پس از مدتی اتصال قطع می‌شود و تبلیغ نمایش داده می‌شود؟\nبرای حفظ پایداری سرورها و ارائه رایگان سرویس، هر دوره اتصال ممکن است محدودیت زمانی (مثلاً دو ساعته) داشته باشد. پس از پایان هر دوره، با مشاهده یک تبلیغ کوتاه می‌توانید بلافاصله دوباره متصل شوید.',
                              '۴. چرا ممکن است اتصال برقرار نشود؟\nاختلال موقت اینترنت، محدودیت‌های شبکه محلی یا به‌روزرسانی سرورها می‌تواند باعث خطای اتصال شود. در این حالت چند لحظه صبر کنید، سرور دیگری را امتحان کنید و دوباره دکمه اتصال را بزنید.',
                              '۵. چگونه با پشتیبانی ارتباط بگیرم؟\nاز بخش «تماس با ما» در همین صفحه می‌توانید از طریق ایمیل novavpn.contact@proton.me با تیم پشتیبانی JEYRAN GROUP در ارتباط باشید.',
                            ]
                          : [
                              '1. Is NOVA VPN free to use?\nYes, NOVA VPN is completely free and charges no fees or subscriptions. Server maintenance costs are supported through in-app advertisements (Google AdMob).',
                              '2. Do I need to register or enter an email?\nNo. The app requires no account creation, email, or phone number. Right after installation, simply choose a server or Auto Select and tap Connect.',
                              '3. Why does the connection disconnect after a while and show an ad?\nTo keep servers running smoothly for free, each session may have a time limit (such as two hours). Once a session ends, watching a short ad lets you reconnect immediately.',
                              '4. Why might a connection fail?\nTemporary internet instability, local network restrictions, or server maintenance may interrupt connection. Wait a moment, try another server, and tap Connect again.',
                              '5. How can I contact support?\nTap "Contact us" on this screen to reach the JEYRAN GROUP support team via novavpn.contact@proton.me.',
                            ],
                    ),
                  ),
                  _divider(),
                  _actionRow(
                    icon: Icons.privacy_tip_outlined,
                    title: _fa ? 'سیاست حفظ حریم خصوصی' : 'Privacy policy',
                    subtitle: _fa
                        ? 'حفظ حریم شخصی و امنیت اطلاعات کاربران'
                        : 'User privacy and data security',
                    onTap: () => _openInfoPage(
                      title: _fa ? 'سیاست حفظ حریم خصوصی' : 'Privacy policy',
                      paragraphs: _fa
                          ? [
                              'نام برنامه: NOVA VPN\nتوسعه‌دهنده: JEYRAN GROUP\nراه ارتباطی: novavpn.contact@proton.me',
                              '۱. معرفی و نحوه عملکرد برنامه\nNOVA VPN یک سرویس شبکه خصوصی مجازی (VPN) رایگان است که با هدف فراهم کردن دسترسی امن‌تر به اینترنت و حفظ حریم خصوصی کاربران طراحی شده است. کاربران بدون نیاز به ثبت‌نام، ایمیل یا وارد کردن دستی تنظیمات، تنها با انتخاب سرور و فشردن دکمه اتصال می‌توانند از سرویس استفاده کنند.',
                              '۲. حریم خصوصی و عدم جمع‌آوری اطلاعات شخصی\nحفظ حریم شخصی کاربران اصل اساسی NOVA VPN است. این برنامه هیچ‌گونه اطلاعات هویتی (مانند نام، ایمیل، شماره تماس یا اطلاعات حساب کاربری) دریافت و ذخیره نمی‌کند و هیچ دخالت یا سوءاستفاده‌ای در داده‌های کاربران ندارد. تنها حداقل اطلاعات فنی لازم برای برقراری پایدار اتصال در لحظه پردازش می‌شود و سابقه فعالیت‌ها یا تاریخچه مرورگری کاربران ثبت و نگهداری نمی‌شود.',
                              '۳. امنیت ارتباطات\nNOVA VPN با بهره‌گیری از پروتکل‌های رمزنگاری‌شده، ترافیک اینترنت شما را در مسیر انتقال ایمن می‌کند تا از شنود جلوگیری شده و آدرس IP واقعی شما در برابر وب‌سایت‌ها پنهان بماند.',
                              '۴. تبلیغات درون‌برنامه‌ای (Google AdMob)\nNOVA VPN کاملاً رایگان است و برای تأمین هزینه‌های زیرساخت و سرورها از تبلیغات درون‌برنامه‌ای از جمله Google AdMob استفاده می‌کند. پس از پایان هر دوره اتصال (مانند دوره‌های دو ساعته)، ممکن است برای اتصال مجدد یک تبلیغ نمایش داده شود. سرویس‌دهنده تبلیغات ممکن است مطابق سیاست‌های حریم خصوصی گوگل، شناسه‌های تبلیغاتی دستگاه را برای نمایش و اندازه‌گیری تبلیغات پردازش کند.',
                              '۵. مسئولیت کاربران و ارتباط با ما\nاستفاده از NOVA VPN باید مطابق قوانین و مقررات انجام شود. JEYRAN GROUP ممکن است در صورت به‌روزرسانی امکانات، این متن را اصلاح کند. برای هرگونه پرسش یا پیشنهاد از طریق ایمیل novavpn.contact@proton.me با ما در ارتباط باشید.',
                            ]
                          : [
                              'App Name: NOVA VPN\nDeveloper: JEYRAN GROUP\nContact: novavpn.contact@proton.me',
                              '1. Overview & How It Works\nNOVA VPN is a free Virtual Private Network (VPN) service designed to provide safer internet access and protect user privacy. Without requiring sign-up, email, or manual configuration files, users can simply select a server and tap Connect.',
                              '2. User Privacy & No Personal Data Collection\nRespecting user privacy is the core principle of NOVA VPN. The app does not require, collect, or store personal identity information such as your name, email address, or phone number. Only minimal technical data required to establish an active tunnel is processed in real time, and browsing history or activity logs are not recorded.',
                              '3. Communication Security\nNOVA VPN uses encrypted tunneling protocols to protect your internet traffic in transit against eavesdropping and to mask your real IP address from destination websites.',
                              '4. In-App Advertising (Google AdMob)\nNOVA VPN is completely free and relies on in-app advertising, including Google AdMob, to cover server and infrastructure costs. After each connection session (such as a two-hour session), an advertisement may be shown before reconnecting. Advertising partners may process device advertising identifiers in accordance with Google’s privacy policies.',
                              '5. User Responsibility & Contact\nUsers agree to use NOVA VPN in compliance with applicable laws. JEYRAN GROUP may update this policy as features evolve. For any questions or requests, contact us at novavpn.contact@proton.me.',
                            ],
                    ),
                  ),
                  _divider(),
                  ListTile(
                    leading: const Icon(
                      Icons.info_outline_rounded,
                      color: Color(0xFF777580),
                      size: 20,
                    ),
                    title: Text(
                      _fa ? 'نسخه برنامه' : 'App version',
                      style: TextStyle(
                        color: _lightTheme
                            ? const Color(0xFF263B59)
                            : const Color(0xFFE0DFE7),
                        fontSize: 13,
                      ),
                    ),
                    trailing: Text(
                      _appVersion,
                      style: const TextStyle(
                        color: Color(0xFF777580),
                        fontSize: 11,
                      ),
                    ),
                    dense: true,
                  ),
                ]),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    'NOVA VPN • JEYRAN GROUP',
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
