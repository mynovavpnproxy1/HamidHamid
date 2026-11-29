import 'dart:async';

import 'package:flutter/material.dart';

import '../screens/home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  static const Color _background = Color(0xFF080B20);

  @override
  void initState() {
    super.initState();

    // Keep the single branded launch screen visible for 3.5 seconds.
    _timer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: _background,
      body: ColoredBox(
        color: _background,
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image(
                  image: AssetImage('assets/brand/nova_logo_dark.jpg'),
                  color: _background,
                  colorBlendMode: BlendMode.lighten,
                  width: 184,
                  height: 184,
                  fit: BoxFit.contain,
                ),
                SizedBox(height: 18),
                _NeonBrandTitle(),
                SizedBox(height: 13),
                _NeonGroupTitle(),
                SizedBox(height: 27),
                _FixedNumber('300766', fontSize: 17),
                SizedBox(height: 8),
                _FixedNumber('4.6.6.0', fontSize: 15),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NeonBrandTitle extends StatelessWidget {
  const _NeonBrandTitle();

  @override
  Widget build(BuildContext context) {
    return Text(
      'NOVA VPN',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 33,
        fontWeight: FontWeight.w900,
        letterSpacing: 3.2,
        foreground: Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFFB7F4FF), Color(0xFF38C8FF), Color(0xFF087DFF)],
          ).createShader(const Rect.fromLTWH(0, 0, 280, 54)),
        shadows: const [
          Shadow(color: Color(0xFF00BFFF), blurRadius: 5, offset: Offset(0, 1)),
          Shadow(color: Color(0xFF087DFF), blurRadius: 17, offset: Offset(0, 3)),
          Shadow(color: Color(0xFF031C56), blurRadius: 1, offset: Offset(0, 4)),
        ],
      ),
    );
  }
}

class _NeonGroupTitle extends StatelessWidget {
  const _NeonGroupTitle();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'JEYRAN GROUP',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Color(0xFFF7FBFF),
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: 2.4,
        shadows: [
          Shadow(color: Color(0xFFFFFFFF), blurRadius: 4),
          Shadow(color: Color(0xFFB7D9FF), blurRadius: 13),
          Shadow(color: Color(0xFF4B8DFF), blurRadius: 20),
        ],
      ),
    );
  }
}

class _FixedNumber extends StatelessWidget {
  const _FixedNumber(this.value, {required this.fontSize});

  final String value;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Text(
      value,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: const Color(0xFFFF343F),
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        letterSpacing: 2.0,
        shadows: const [
          Shadow(color: Color(0xFFFF1728), blurRadius: 5),
          Shadow(color: Color(0xFFFF1728), blurRadius: 14),
        ],
      ),
    );
  }
}
