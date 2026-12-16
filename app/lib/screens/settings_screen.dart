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

  Widget _settingsCard(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color:
              _lightTheme ? const Color(0xFFFFFFFF) : const Color(0xFF191820),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
              color: _lightTheme
                  ? const Color(0xFFD8E3F0)
                  : const Color(0xFF2B2933)),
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
              color: _lightTheme
                  ? const Color(0xFF314762)
                  : const Color(0xFFB4B2BD),
              fontSize: 13,
              fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
              color: _lightTheme
                  ? const Color(0xFF71839B)
                  : const Color(0xFF777580),
              fontSize: 10),
        ),
        trailing: Text(
          _fa ? 'به‌زودی' : 'Soon',
          style: TextStyle(
              color: _lightTheme
                  ? const Color(0xFF8192A8)
                  : const Color(0xFF66646F),
              fontSize: 9),
        ),
        dense: true,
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
            color:
                _lightTheme ? const Color(0xFF263B59) : const Color(0xFFE0DFE7),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color:
                _lightTheme ? const Color(0xFF71839B) : const Color(0xFF9A98A5),
            fontSize: 10,
          ),
        ),
        trailing: Icon(
          _fa ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
          color:
              _lightTheme ? const Color(0xFF71839B) : const Color(0xFF777580),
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
          content: Text(_fa
              ? 'برنامه ایمیل روی دستگاه پیدا نشد.'
              : 'No email app is available on this device.'),
        ),
      );
    }
  }

  void _openInfoPage({
    required String title,
    required List<String> paragraphs,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          backgroundColor:
              _lightTheme ? const Color(0xFFF2F6FC) : const Color(0xFF100F15),
          appBar: AppBar(
            backgroundColor:
                _lightTheme ? const Color(0xFFF2F6FC) : const Color(0xFF100F15),
            foregroundColor:
                _lightTheme ? const Color(0xFF263B59) : const Color(0xFFE0DFE7),
            title: Text(title, style: const TextStyle(fontSize: 16)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              for (final paragraph in paragraphs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    paragraph,
                    textDirection: _fa ? TextDirection.rtl : TextDirection.ltr,
                    textAlign: TextAlign.start,
                    style: TextStyle(
                      height: 1.7,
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
                      icon: const Icon(Icons.close_rounded,
                          color: Color(0xFFB8B6C1)),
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
                    Icon(Icons.tune_rounded,
                        color: _lightTheme
                            ? const Color(0xFF49688F)
                            : const Color(0xFFE0DFE6),
                        size: 20),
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
                  _comingSoonRow(
                    icon: Icons.call_split_rounded,
                    title: _fa ? 'تونل برنامه‌های گوشی' : 'Per-app VPN',
                    subtitle: _fa
                        ? 'انتخاب برنامه‌هایی که از VPN استفاده می‌کنند'
                        : 'Choose which phone apps use the VPN',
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
                    leading: const Icon(Icons.language_rounded,
                        color: Color(0xFF7EA6FF), size: 20),
                    title: Text(
                      _fa ? 'زبان' : 'Language',
                      style: TextStyle(
                          color: _lightTheme
                              ? const Color(0xFF263B59)
                              : const Color(0xFFE0DFE7),
                          fontSize: 13,
                          fontWeight: FontWeight.w700),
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
                          fontSize: 12),
                      items: const [
                        DropdownMenuItem(value: 'fa', child: Text('فارسی')),
                        DropdownMenuItem(value: 'en', child: Text('English')),
                        DropdownMenuItem(value: 'ar', child: Text('العربية')),
                        DropdownMenuItem(value: 'tr', child: Text('Türkçe')),
                        DropdownMenuItem(
                            value: 'az', child: Text('Azərbaycan')),
                        DropdownMenuItem(value: 'ur', child: Text('اردو')),
                        DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                        DropdownMenuItem(value: 'bn', child: Text('বাংলা')),
                        DropdownMenuItem(value: 'zh', child: Text('中文')),
                        DropdownMenuItem(value: 'ja', child: Text('日本語')),
                        DropdownMenuItem(value: 'ko', child: Text('한국어')),
                        DropdownMenuItem(
                            value: 'id', child: Text('Bahasa Indonesia')),
                        DropdownMenuItem(
                            value: 'ms', child: Text('Bahasa Melayu')),
                        DropdownMenuItem(value: 'th', child: Text('ไทย')),
                        DropdownMenuItem(
                            value: 'vi', child: Text('Tiếng Việt')),
                        DropdownMenuItem(value: 'tl', child: Text('Filipino')),
                        DropdownMenuItem(value: 'ru', child: Text('Русский')),
                        DropdownMenuItem(
                            value: 'uk', child: Text('Українська')),
                        DropdownMenuItem(value: 'de', child: Text('Deutsch')),
                        DropdownMenuItem(value: 'fr', child: Text('Français')),
                        DropdownMenuItem(value: 'es', child: Text('Español')),
                        DropdownMenuItem(value: 'pt', child: Text('Português')),
                        DropdownMenuItem(value: 'it', child: Text('Italiano')),
                        DropdownMenuItem(
                            value: 'nl', child: Text('Nederlands')),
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
                  Divider(
                      height: 1,
                      color: _lightTheme
                          ? const Color(0xFFD8E3F0)
                          : const Color(0xFF2B2933)),
                  _actionRow(
                    icon: Icons.mail_outline_rounded,
                    title: _fa ? 'تماس با ما' : 'Contact us',
                    subtitle: 'novavpn.contact@proton.me',
                    onTap: _contactUs,
                  ),
                  Divider(
                      height: 1,
                      color: _lightTheme
                          ? const Color(0xFFD8E3F0)
                          : const Color(0xFF2B2933)),
                  _actionRow(
                    icon: Icons.help_outline_rounded,
                    title: _fa ? 'سؤالات متداول' : 'Frequently asked questions',
                    subtitle: _fa
                        ? 'راهنمای استفاده از NOVA VPN'
                        : 'NOVA VPN user guide',
                    onTap: () => _openInfoPage(
                      title:
                          _fa ? 'سؤالات متداول' : 'Frequently asked questions',
                      paragraphs: _fa
                          ? [
                              'چطور وصل شوم؟ از صفحه اصلی، سرور موردنظر یا گزینه انتخاب خودکار را انتخاب کنید و دکمه اتصال را بزنید.',
                              'چرا اتصال دستگاه جدید تأیید نمی‌شود؟ دستگاه‌های تازه ثبت‌شده ممکن است تا زمان تأیید مدیر در وضعیت انتظار باشند. در صورت مشاهده این پیام با پشتیبانی تماس بگیرید.',
                              'چرا ممکن است اتصال یا دریافت کانفیگ انجام نشود؟ خاموش بودن سرور، محدودیت شبکه، اختلال اینترنت یا پاسخ‌ندادن سرویس ارائه‌دهنده می‌تواند باعث خطا شود. کمی بعد دوباره تلاش کنید.',
                              'چرا اتصال پس از مدتی قطع می‌شود؟ نشست اتصال ممکن است طبق محدودیت زمانی سرویس پایان یابد. برای اتصال دوباره، به صفحه اصلی برگردید و مراحل اتصال را انجام دهید.',
                              'چطور مشکل را گزارش کنم؟ از گزینه تماس با ما استفاده کنید و متن خطا، مدل گوشی و نسخه برنامه را بنویسید. هرگز رمز یا فایل کانفیگ خصوصی خود را ارسال نکنید.',
                            ]
                          : [
                              'How do I connect? Choose a server or Auto Select on the home screen, then tap Connect.',
                              'Why is a new device awaiting approval? Newly registered devices may remain pending until an administrator approves them. Contact support if this is unexpected.',
                              'Why can connection or configuration retrieval fail? A server outage, network restrictions, internet instability, or an upstream provider issue may cause an error. Try again later.',
                              'Why can a session disconnect after some time? A session may end according to the service time limit. Return to the home screen and connect again.',
                              'How do I report a problem? Use Contact us and include the error text, phone model, and app version. Never send passwords or private VPN configuration files.',
                            ],
                    ),
                  ),
                  Divider(
                      height: 1,
                      color: _lightTheme
                          ? const Color(0xFFD8E3F0)
                          : const Color(0xFF2B2933)),
                  _actionRow(
                    icon: Icons.privacy_tip_outlined,
                    title: _fa ? 'سیاست حفظ حریم خصوصی' : 'Privacy policy',
                    subtitle: _fa
                        ? 'اطلاعات و شیوه پردازش داده‌ها'
                        : 'Information about data processing',
                    onTap: () => _openInfoPage(
                      title: _fa ? 'سیاست حفظ حریم خصوصی' : 'Privacy policy',
                      paragraphs: _fa
                          ? [
                              'این متن نسخه اولیه اطلاع‌رسانی حریم خصوصی NOVA VPN است. پیش از انتشار عمومی باید با شیوه عملیاتی نهایی سرویس و الزامات قانونی محل عرضه تطبیق داده و بازبینی شود.',
                              'برای ثبت و مدیریت دسترسی، برنامه یک شناسه نصب/دستگاه به سرویس NOVA ارسال می‌کند. طبق طراحی فعلی بک‌اند، دستگاه جدید می‌تواند در وضعیت انتظار ثبت شود و مدیر سرویس امکان تأیید یا لغو دسترسی آن را دارد.',
                              'برای برقراری اتصال، اطلاعات سرور و پیکربندی اتصال از زیرساخت بک‌اند دریافت می‌شود. در ادغام فعلی Vox، درخواست دریافت پیکربندی از سرویس ارائه‌دهنده زیرساخت نیز عبور می‌کند. کلید محرمانه ارائه‌دهنده در بک‌اند نگهداری می‌شود و نباید در برنامه اندروید قرار گیرد.',
                              'اطلاعاتی که هنگام استفاده از VPN توسط سیستم‌عامل، شبکه، سرورهای مقصد یا ارائه‌دهندگان زیرساخت پردازش می‌شوند ممکن است تابع سیاست‌های مستقل همان سرویس‌ها باشند. این برنامه در این متن ادعای «عدم ثبت هیچ‌گونه داده» یا «عدم نگهداری گزارش» نمی‌کند.',
                              'مدت نگهداری داده‌ها، محل پردازش، اشخاص دریافت‌کننده و جزئیات دقیق گزارش‌های عملیاتی باید پیش از انتشار عمومی توسط مالک سرویس مشخص و در همین سیاست تکمیل شوند.',
                              'برای درخواست اطلاعات یا طرح پرسش‌های حریم خصوصی با novavpn.contact@proton.me تماس بگیرید.',
                            ]
                          : [
                              'This is the initial NOVA VPN privacy notice. Before public release, it must be reconciled with the final operating practices and reviewed for the laws of the markets where the app is offered.',
                              'For access registration and management, the app sends an installation/device identifier to the NOVA service. Under the current backend design, a new device may be registered as pending, and the service administrator can approve or revoke its access.',
                              'Connection server details and configuration are retrieved from the backend. In the current Vox integration, configuration requests also involve the infrastructure provider. The provider credential is held by the backend and must not be embedded in the Android app.',
                              'Information processed by the operating system, networks, destination servers, or infrastructure providers may be subject to those parties’ own policies. This notice does not claim that no data or logs are ever retained.',
                              'Data retention periods, processing locations, recipients, and exact operational logging practices must be confirmed by the service owner and completed here before public release.',
                              'For privacy questions or requests, contact novavpn.contact@proton.me.',
                            ],
                    ),
                  ),
                  Divider(
                      height: 1,
                      color: _lightTheme
                          ? const Color(0xFFD8E3F0)
                          : const Color(0xFF2B2933)),
                  ListTile(
                    leading: const Icon(Icons.info_outline_rounded,
                        color: Color(0xFF777580), size: 20),
                    title: Text(
                      _fa ? 'نسخه برنامه' : 'App version',
                      style: TextStyle(
                          color: _lightTheme
                              ? const Color(0xFF263B59)
                              : const Color(0xFFE0DFE7),
                          fontSize: 13),
                    ),
                    trailing: Text(_appVersion,
                        style: const TextStyle(
                            color: Color(0xFF777580), fontSize: 11)),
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
