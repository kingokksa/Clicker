import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'services/mobile_app_state.dart';
import 'screens/mobile/mobile_home_screen.dart';

class MobileClickerApp extends StatefulWidget {
  final String initialThemeMode;
  final Color initialAccentColor;

  const MobileClickerApp({
    super.key,
    this.initialThemeMode = 'dark',
    this.initialAccentColor = const Color(0xFF7C4DFF),
  });

  @override
  State<MobileClickerApp> createState() => _MobileClickerAppState();
}

class _MobileClickerAppState extends State<MobileClickerApp> {
  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MobileAppState()..init(),
      child: Consumer<MobileAppState>(
        builder: (context, state, _) {
          final initialized = state.isInitialized;
          final themeMode = initialized ? state.themeMode : widget.initialThemeMode;
          final accent = initialized ? state.accentColor : widget.initialAccentColor;
          final isDark = themeMode == 'dark';
          return MaterialApp(
            title: 'Clicker',
            debugShowCheckedModeBanner: false,
            theme: _buildTheme(Brightness.light, accent),
            darkTheme: _buildTheme(Brightness.dark, accent),
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: initialized
                ? const MobileHomeScreen()
                : _MobileStartupScreen(accent: accent),
          );
        },
      ),
    );
  }
}

class _MobileStartupScreen extends StatelessWidget {
  final Color accent;

  const _MobileStartupScreen({required this.accent});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: accent),
            const SizedBox(height: 16),
            Text(
              '正在初始化...',
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

ThemeData _buildTheme(Brightness brightness, Color accent) {
  final isDark = brightness == Brightness.dark;
  return ThemeData(
    brightness: brightness,
    colorSchemeSeed: accent,
    useMaterial3: true,
    scaffoldBackgroundColor:
        isDark ? const Color(0xFF121220) : const Color(0xFFF8F8FC),
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
