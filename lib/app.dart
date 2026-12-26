import 'package:fluent_ui/fluent_ui.dart';
import 'package:provider/provider.dart';
import 'services/app_state.dart';
import 'screens/home_screen.dart';

const String _fontFamily = 'Segoe UI Variable';
const List<String> _fontFallback = [
  'Segoe UI',
  'Microsoft YaHei UI',
  'PingFang SC',
  'Noto Sans CJK SC',
  'sans-serif',
];

class ClickerApp extends StatefulWidget {
  final String initialThemeMode;
  final Color initialAccentColor;

  const ClickerApp({
    super.key,
    this.initialThemeMode = 'dark',
    this.initialAccentColor = const Color(0xFF7C4DFF),
  });

  @override
  State<ClickerApp> createState() => _ClickerAppState();
}

class _ClickerAppState extends State<ClickerApp> {
  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppState()..init(),
      child: Consumer<AppState>(
        builder: (context, state, _) {
          final initialized = state.isInitialized;
          final themeMode = initialized ? state.themeMode : widget.initialThemeMode;
          final accent = initialized ? state.accentColor : widget.initialAccentColor;
          final isDark = themeMode == 'dark';
          return FluentApp(
            title: 'Clicker',
            debugShowCheckedModeBanner: false,
            theme: _buildFluentTheme(Brightness.light, accent),
            darkTheme: _buildFluentTheme(Brightness.dark, accent),
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            builder: (context, child) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(textScaler: TextScaler.linear(state.uiScale)),
                child: ExcludeSemantics(child: child!),
              );
            },
            home: initialized
                ? HomeScreen(key: HomeScreen.globalKey)
                : const _StartupScreen(),
          );
        },
      ),
    );
  }
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen();

  @override
  Widget build(BuildContext context) {
    final resources = FluentTheme.of(context).resources;
    return ScaffoldPage(
      content: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ProgressRing(),
            const SizedBox(height: 16),
            Text(
              '正在初始化...',
              style: TextStyle(
                fontSize: 13,
                color: resources.textFillColorSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

FluentThemeData _buildFluentTheme(Brightness brightness, Color accent) {
  final isLight = brightness == Brightness.light;
  return FluentThemeData(
    brightness: brightness,
    accentColor: _toAccent(accent),
    visualDensity: VisualDensity.standard,
    fontFamily: _fontFamily,
    typography: _buildTypography(brightness),
    scaffoldBackgroundColor: isLight
        ? const Color(0xFFF8F8FC)
        : const Color(0xFF16162A),
    cardColor: isLight ? Colors.white : const Color(0xFF22223A),
    navigationPaneTheme: NavigationPaneThemeData(
      backgroundColor: isLight
          ? const Color(0xFFF2F2FA)
          : const Color(0xFF16162A),
    ),
  );
}

Typography _buildTypography(Brightness brightness) {
  final base = Typography.fromBrightness(brightness: brightness);
  TextStyle? styled(TextStyle? style) => style?.copyWith(
        fontFamily: _fontFamily,
        fontFamilyFallback: _fontFallback,
      );
  return Typography.raw(
    display: styled(base.display),
    titleLarge: styled(base.titleLarge),
    title: styled(base.title),
    subtitle: styled(base.subtitle),
    bodyLarge: styled(base.bodyLarge),
    bodyStrong: styled(base.bodyStrong),
    body: styled(base.body),
    caption: styled(base.caption),
  );
}

AccentColor _toAccent(Color c) {
  return AccentColor.swatch({
    'darkest': c,
    'darker': c,
    'dark': c,
    'normal': c,
    'light': Color.lerp(c, Colors.white, 0.2) ?? c,
    'lighter': Color.lerp(c, Colors.white, 0.4) ?? c,
    'lightest': Color.lerp(c, Colors.white, 0.6) ?? c,
  });
}
