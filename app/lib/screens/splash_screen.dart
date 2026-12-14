import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../screens/home_screen.dart';
import '../services/storage_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  final StorageService _storage = StorageService();
  Timer? _timer;
  String _language = defaultLanguageCode;

  bool get _fa => usesPersianText(_language);
  TextDirection get _textDirection =>
      isRtlLanguage(_language) ? TextDirection.rtl : TextDirection.ltr;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLanguage());
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _scale = Tween<double>(
      begin: .86,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));
    _controller.forward();

    // Keep the branded launch screen visible for 3.5 seconds.
    _timer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
    });
  }

  Future<void> _loadLanguage() async {
    try {
      final language = await _storage.readLanguage();
      if (mounted) setState(() => _language = language);
    } catch (_) {
      // Keep the default language when preferences are unavailable.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: _textDirection,
        child: Scaffold(
          body: Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: Color(0xFF091321),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF101A2B),
                  Color(0xFF091321),
                  Color(0xFF07101C)
                ],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: FadeTransition(
                  opacity: _fade,
                  child: ScaleTransition(
                    scale: _scale,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Mask the colorful square artwork so only the shield logo
                        // (including its small star) appears on the dark splash.
                        ClipPath(
                          clipper: _NovaLogoClipper(),
                          child: Image.asset(
                            'assets/brand/nova_logo_dark.jpg',
                            width: 206,
                            height: 206,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.shield_outlined,
                              size: 164,
                              color: Color(0xFF3B82F6),
                            ),
                          ),
                        ),
                        const SizedBox(height: 30),
                        const Text(
                          'NOVA VPN',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 4,
                            color: Color(0xFFF2F5FA),
                          ),
                        ),
                        const SizedBox(height: 32),
                        Text(
                          _fa
                              ? 'اتصال هوشمند، سریع و امن'
                              : 'Smart, fast and secure connection',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFD4DCE8),
                          ),
                        ),
                        const SizedBox(height: 34),
                        const SizedBox(
                          width: 92,
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                            backgroundColor: Color(0xFF1D2B49),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFF35A8FF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Clips the square source artwork to the outline of the NOVA shield and star.
class _NovaLogoClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path()
      ..moveTo(size.width * .50, size.height * .025)
      ..lineTo(size.width * .70, size.height * .14)
      ..lineTo(size.width * .78, size.height * .015)
      ..lineTo(size.width * .82, size.height * .18)
      ..lineTo(size.width * .96, size.height * .22)
      ..lineTo(size.width * .94, size.height * .49)
      ..quadraticBezierTo(
        size.width * .91,
        size.height * .69,
        size.width * .50,
        size.height * .97,
      )
      ..quadraticBezierTo(
        size.width * .09,
        size.height * .69,
        size.width * .06,
        size.height * .49,
      )
      ..lineTo(size.width * .04, size.height * .22)
      ..lineTo(size.width * .30, size.height * .14)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant _NovaLogoClipper oldClipper) => false;
}
