import 'dart:async';

import 'package:flutter/material.dart';

import '../screens/home_screen.dart';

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
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _scale = Tween<double>(begin: .86, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.forward();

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
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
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
                Color(0xFF07101C),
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
                      // Keep the NOVA shield and remove the colorful square
                      // artwork surrounding it.
                      ClipPath(
                        clipper: _NovaShieldClipper(),
                        child: Image.asset(
                          'assets/brand/nova_logo_new.jpg',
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
                      const SizedBox(height: 24),
                      const Text(
                        'NOVA VPN',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 4,
                          color: Color(0xFF48A9FF),
                          shadows: [
                            Shadow(
                              color: Color(0xFF176BFF),
                              blurRadius: 16,
                            ),
                            Shadow(
                              color: Color(0xFF8A42FF),
                              blurRadius: 9,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'JEYRAN GROUP',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3,
                          color: Color(0xFFF2F5FA),
                          shadows: [
                            Shadow(
                              color: Color(0xFFB7D7FF),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),
                      const Text(
                        'اتصال هوشمند، سریع و امن',
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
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
      );
}

/// Clips the square source image to the NOVA shield silhouette and star.
class _NovaShieldClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path()
      ..moveTo(size.width * .76, size.height * .015)
      ..lineTo(size.width * .83, size.height * .145)
      ..lineTo(size.width * .96, size.height * .18)
      ..lineTo(size.width * .94, size.height * .49)
      ..quadraticBezierTo(
        size.width * .91,
        size.height * .72,
        size.width * .50,
        size.height * .975,
      )
      ..quadraticBezierTo(
        size.width * .09,
        size.height * .72,
        size.width * .06,
        size.height * .49,
      )
      ..lineTo(size.width * .04, size.height * .18)
      ..lineTo(size.width * .66, size.height * .145)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant _NovaShieldClipper oldClipper) => false;
}
