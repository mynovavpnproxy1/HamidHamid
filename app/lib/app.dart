import 'package:flutter/material.dart';

import 'localization/app_strings.dart';
import 'screens/splash_screen.dart';
import 'services/storage_service.dart';

class NovaVpnApp extends StatefulWidget {
  const NovaVpnApp({super.key});

  static ValueNotifier<String> languageNotifier(BuildContext context) {
    final state = context.findAncestorStateOfType<_NovaVpnAppState>();
    return state?._languageNotifier ?? ValueNotifier<String>('fa');
  }

  @override
  State<NovaVpnApp> createState() => _NovaVpnAppState();
}

class _NovaVpnAppState extends State<NovaVpnApp> {
  final StorageService _storage = StorageService();
  final ValueNotifier<String> _languageNotifier = ValueNotifier<String>('fa');

  @override
  void initState() {
    super.initState();
    _loadSavedLanguage();
  }

  Future<void> _loadSavedLanguage() async {
    final saved = await _storage.readLanguage();
    final normalized = AppStrings.normalizeCode(saved);
    if (mounted) {
      _languageNotifier.value = normalized;
    }
  }

  @override
  void dispose() {
    _languageNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: _languageNotifier,
        builder: (context, languageCode, _) {
          final strings = AppStrings.of(languageCode);
          return MaterialApp(
            title: strings.appName,
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF3B82F6),
                brightness: Brightness.dark,
                surface: const Color(0xFF101A2B),
              ),
              scaffoldBackgroundColor: const Color(0xFF091321),
              appBarTheme: const AppBarTheme(
                backgroundColor: Color(0xFF091321),
                elevation: 0,
              ),
            ),
            builder: (context, child) => Directionality(
              textDirection: strings.textDirection,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const SplashScreen(),
          );
        },
      );
}
