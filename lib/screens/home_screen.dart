
import 'dart:async';
import 'dart:io';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/services.dart';
import '../services/app_state.dart';
import '../services/system_tray_service.dart';
import '../services/plugin/plugin_manager.dart';
import '../services/plugin/plugin_host.dart';
import '../services/plugin/plugin_manifest.dart';
import '../services/plugin/icon_resolver.dart';
import 'clicker/clicker_page.dart';
import 'settings/settings_page.dart';
import 'sidebar/plugin_page.dart';
import 'floating_window.dart';

class _NavItem {
  final String pageId;
  final String label;
  final IconData icon;
  const _NavItem({required this.pageId, required this.label, required this.icon});
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static final GlobalKey<HomeScreenState> globalKey = GlobalKey();

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WindowListener, TickerProviderStateMixin {
  String _currentPageId = 'clicker';
  bool _isFloatingMode = false;
  bool _isMaximized = false;
  bool _isClosing = false;

  late final AnimationController _pageFade;

  late final AnimationController _windowTransition;
  late final Animation<double> _windowScale;
  late final Animation<double> _windowFade;

  final Map<String, Widget> _pluginPageCache = {};
  final Set<String> _activatingPages = {};
  List<_NavItem>? _navItemsCache;

  void navigateTo(String pageId) {
    if (!mounted) return;
    if (_currentPageId == pageId) return;
    setState(() => _currentPageId = pageId);
    _animatePageSwitch();
  }

  List<_NavItem> _navItems() {
    if (_navItemsCache != null) return _navItemsCache!;
    final pm = PluginManager.instance;
    final items = <_NavItem>[];
    for (final desc in pm.plugins) {
      if (!pm.isInstalled(desc.id) || !pm.isEnabled(desc.id)) continue;
      for (final page in desc.manifest.contributions.pages) {
        if (!page.showInNav) continue;
        items.add(_NavItem(
          pageId: resolveFullPageId(desc.id, page.id),
          label: page.title,
          icon: resolvePluginIcon(page.icon ?? desc.manifest.icon),
        ));
      }
    }
    final orders = <String, int>{};
    for (final desc in pm.plugins) {
      for (final page in desc.manifest.contributions.pages) {
        orders[resolveFullPageId(desc.id, page.id)] = page.order;
      }
    }
    items.sort((a, b) =>
        (orders[a.pageId] ?? 100).compareTo(orders[b.pageId] ?? 100));
    _navItemsCache = items;
    return items;
  }

  int _pageIdToIndex(String pageId, List<_NavItem> navItems) {
    if (pageId == 'clicker') return 0;
    for (int i = 0; i < navItems.length; i++) {
      if (navItems[i].pageId == pageId) return i + 1;
    }
    final n = navItems.length;
    if (pageId == 'plugin_center') return n + 1;
    if (pageId == 'settings') return n + 2;
    return 0;
  }

  String _indexToPageId(int index, List<_NavItem> navItems) {
    final n = navItems.length;
    if (index == 0) return 'clicker';
    if (index >= 1 && index <= n) return navItems[index - 1].pageId;
    if (index == n + 1) return 'plugin_center';
    if (index == n + 2) return 'settings';
    return 'clicker';
  }

  void _selectPage(String pageId) {
    if (_currentPageId == pageId) return;
    setState(() => _currentPageId = pageId);
    _animatePageSwitch();
    final reg = PluginHost.instance.page(pageId);
    if (reg == null) _ensurePageActivated(pageId);
  }

  void _animatePageSwitch() {
    if (!context.read<AppState>().uiAnimations) return;
    _pageFade.forward(from: 0.0);
  }

  void _ensurePageActivated(String pageId) {
    if (_activatingPages.contains(pageId)) return;
    _activatingPages.add(pageId);
    PluginManager.instance.ensurePageActivated(pageId).whenComplete(() {
      _activatingPages.remove(pageId);
    });
  }

  Widget _buildPageContent(String pageId) {
    if (pageId == 'clicker') return const ClickerPage();
    if (pageId == 'plugin_center') return const PluginPage();
    if (pageId == 'settings') return const SettingsPage();

    final cached = _pluginPageCache[pageId];
    if (cached != null) return cached;

    final reg = PluginHost.instance.page(pageId);
    if (reg != null) {
      final widget = Builder(builder: reg.builder);
      _pluginPageCache[pageId] = widget;
      return widget;
    }

    _ensurePageActivated(pageId);
    return const Center(child: ProgressRing());
  }

  static const _platformChannel = MethodChannel('com.clicker.pro/platform');

  @override
  void initState() {
    super.initState();
    _pageFade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 1.0,
    );
    _windowTransition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
    _windowScale = Tween<double>(begin: 0.97, end: 1.0).animate(
      CurvedAnimation(parent: _windowTransition, curve: Curves.easeOutCubic),
    );
    _windowFade = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _windowTransition, curve: Curves.easeOut),
    );
    windowManager.addListener(this);
    _initSystemTray();
    _checkMaximized();
    PluginManager.instance.addListener(_onPluginStateChanged);
    PluginHost.instance.addListener(_onPluginStateChanged);
  }

  @override
  void dispose() {
    _pageFade.dispose();
    _windowTransition.dispose();
    _pluginPageCache.clear();
    PluginManager.instance.removeListener(_onPluginStateChanged);
    PluginHost.instance.removeListener(_onPluginStateChanged);
    windowManager.removeListener(this);
    super.dispose();
  }

  void _onPluginStateChanged() {
    if (!mounted) return;
    _navItemsCache = null;
    final validIds = _navItems().map((i) => i.pageId).toSet();
    _pluginPageCache.removeWhere((id, _) => !validIds.contains(id));
    if (!validIds.contains(_currentPageId) &&
        _currentPageId != 'clicker' &&
        _currentPageId != 'plugin_center' &&
        _currentPageId != 'settings') {
      _currentPageId = 'clicker';
    }
    setState(() {});
  }

  void _checkMaximized() {
    windowManager.isMaximized().then((m) {
      if (mounted) setState(() => _isMaximized = m);
    });
  }

  @override
  void onWindowMaximize() {
    setState(() => _isMaximized = true);
    _animateWindowTransition();
  }
  @override
  void onWindowUnmaximize() {
    setState(() => _isMaximized = false);
    _animateWindowTransition();
  }

  void _animateWindowTransition() {
    if (!mounted) return;
    if (!context.read<AppState>().uiAnimations) return;
    _windowTransition.forward(from: 0.0);
  }

  Future<void> _initSystemTray() async {
    if (!Platform.isWindows) return;
    final tray = SystemTrayService();
    tray.onShowFloatingWindow = _switchToFloating;
    tray.onShowMainWindow = _switchToMain;
    await tray.init();
  }

  @override
  void onWindowClose() {
    if (_isClosing) return;
    final state = context.read<AppState>();
    if (Platform.isWindows) {
      if (state.hasAskedMinimizeToTray) {
        if (state.minimizeToTray) {
          SystemTrayService().hideToTray();
        } else {
          _cleanupAndExit();
        }
      } else {
        _showCloseDialog(state);
      }
    } else {
      _cleanupAndExit();
    }
  }

  void _cleanupAndExit() {
    if (_isClosing) return;
    _isClosing = true;
    final state = context.read<AppState>();
    state.clickService.stop();
    state.stopAutomation();
    state.cancelRecording();
    state.platformInput.stopListening();
    unawaited(PluginManager.instance.shutdown());
    _platformChannel.invokeMethod('destroyWindow');
  }

  Future<void> _showCloseDialog(AppState state) async {
    bool remember = false;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ContentDialog(
          title: const Text('关闭确认'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('你希望如何关闭？'),
            const SizedBox(height: 16),
            Row(children: [
              Checkbox(
                checked: remember,
                onChanged: (v) => setDialogState(() => remember = v ?? false),
              ),
              const SizedBox(width: 8),
              const Text('记住我的选择', style: TextStyle(fontSize: 13)),
            ]),
          ]),
          actions: [
            Button(
              onPressed: () => Navigator.pop(ctx, 'close'),
              child: const Text('直接退出'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'tray'),
              child: const Text('最小化到托盘'),
            ),
          ],
        ),
      ),
    );

    if (result == 'tray') {
      if (remember) state.setMinimizeToTray(true);
      SystemTrayService().hideToTray();
    } else if (result == 'close') {
      if (remember) state.setMinimizeToTray(false);
      _cleanupAndExit();
    }
  }

  Future<void> _switchToFloating() async {
    final state = context.read<AppState>();
    setState(() => _isFloatingMode = true);
    windowManager.setMinimumSize(const Size(180, 60));
    await _platformChannel.invokeMethod('switchToFloatingWindow', [state.floatingAlwaysOnTop]);
  }

  Future<void> _switchToMain() async {
    setState(() => _isFloatingMode = false);
    final state = context.read<AppState>();
    windowManager.setMinimumSize(const Size(500, 680));
    await _platformChannel.invokeMethod('switchToMainWindow', [state.alwaysOnTop]);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;

    if (_isFloatingMode) {
      return FloatingWindow(onSwitchToMain: _switchToMain);
    }

    final navItems = _navItems();
    final uiAnimations = context.select<AppState, bool>((s) => s.uiAnimations);

    final currentIndex = _pageIdToIndex(_currentPageId, navItems);

    final allPageIds = <String>[
      'clicker',
      for (final item in navItems) item.pageId,
      'plugin_center',
      'settings',
    ];

    final pages =
        allPageIds.map(_buildPageContent).toList();

    return DragToResizeArea(
      resizeEdgeSize: 6,
      child: Column(children: [
        _GlassTitleBar(isDark: isDark, isMaximized: _isMaximized, onFloatingMode: _switchToFloating, animations: uiAnimations),
        Expanded(child: Row(children: [
          _buildSidebar(isDark, navItems, currentIndex),
          Expanded(child: ColoredBox(
            color: FluentTheme.of(context).scaffoldBackgroundColor,
            child: FadeTransition(
              opacity: _pageFade,
              child: ScaleTransition(
                scale: _windowScale,
                child: FadeTransition(
                  opacity: _windowFade,
                  child: IndexedStack(
                    index: currentIndex,
                    children: pages,
                  ),
                ),
              ),
            ),
          )),
        ])),
      ]),
    );
  }

  Widget _buildSidebar(bool isDark, List<_NavItem> navItems, int selectedIndex) {
    final accent = FluentTheme.of(context).accentColor;
    const compactWidth = 50.0;
    final bgColor = isDark ? const Color(0xFF16162A) : const Color(0xFFF2F2FA);

    final items = <_SidebarItem>[
      const _SidebarItem(icon: FluentIcons.touch, label: '连点', index: 0),
      for (int i = 0; i < navItems.length; i++)
        _SidebarItem(icon: navItems[i].icon, label: navItems[i].label, index: i + 1),
      _SidebarItem(icon: FluentIcons.puzzle, label: '插件中心', index: navItems.length + 1),
      _SidebarItem(icon: FluentIcons.settings, label: '设置', index: navItems.length + 2),
    ];

    return Container(
      width: compactWidth,
      color: bgColor.withValues(alpha: 0.75),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('C', style: TextStyle(
            fontSize: 14, fontWeight: FontWeight.w700,
            fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
            color: FluentTheme.of(context).resources.textFillColorPrimary,
          )),
        ),
        Expanded(child: ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: items.length - 2,
          itemBuilder: (ctx, i) => _buildSidebarItem(items[i], navItems, selectedIndex, accent, isDark),
        )),
        ...List.generate(2, (i) => _buildSidebarItem(items[items.length - 2 + i], navItems, selectedIndex, accent, isDark)),
        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _buildSidebarItem(_SidebarItem item, List<_NavItem> navItems, int selectedIndex, AccentColor accent, bool isDark) {
    final selected = item.index == selectedIndex;
    final selectedBg = accent.withValues(alpha: 0.15);
    final state = context.watch<AppState>();
    final animations = state.uiAnimations;

    return Tooltip(
      message: item.label,
      child: _SidebarItemButton(
        item: item,
        selected: selected,
        selectedBg: selectedBg,
        accent: accent,
        isDark: isDark,
        animations: animations,
        onTap: () => _selectPage(_indexToPageId(item.index, navItems)),
      ),
    );
  }
}

class _SidebarItemButton extends StatefulWidget {
  final _SidebarItem item;
  final bool selected;
  final Color selectedBg;
  final AccentColor accent;
  final bool isDark;
  final bool animations;
  final VoidCallback onTap;
  const _SidebarItemButton({
    required this.item,
    required this.selected,
    required this.selectedBg,
    required this.accent,
    required this.isDark,
    required this.animations,
    required this.onTap,
  });
  @override
  State<_SidebarItemButton> createState() => _SidebarItemButtonState();
}

class _SidebarItemButtonState extends State<_SidebarItemButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final hoverColor = widget.isDark ? const Color(0xFF303050) : const Color(0xFFE0E0F0);
    final bgColor = widget.selected
      ? widget.selectedBg
      : (_hovering ? hoverColor : Colors.transparent);
    final iconColor = widget.selected
      ? widget.accent
      : (widget.isDark ? const Color(0xFF9090B0) : const Color(0xFF6A6A80));

    return GestureDetector(
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: AnimatedContainer(
          duration: widget.animations ? const Duration(milliseconds: 200) : Duration.zero,
          curve: Curves.easeOutCubic,
          width: 50,
          height: 42,
          margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Center(child: AnimatedScale(
            duration: widget.animations ? const Duration(milliseconds: 200) : Duration.zero,
            curve: Curves.easeOutCubic,
            scale: widget.selected ? 1.15 : 1.0,
            child: Icon(widget.item.icon, size: 16, color: iconColor),
          )),
        ),
      ),
    );
  }
}

class _SidebarItem {
  final IconData icon;
  final String label;
  final int index;
  const _SidebarItem({required this.icon, required this.label, required this.index});
}


class _GlassTitleBar extends StatelessWidget {
  final bool isDark;
  final bool isMaximized;
  final VoidCallback onFloatingMode;
  final bool animations;
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');
  const _GlassTitleBar({required this.isDark, required this.isMaximized, required this.onFloatingMode, required this.animations});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    void toggleMaximize() {
      if (isMaximized) {
        _platformChannel.invokeMethod('unmaximizeWindow');
      } else {
        _platformChannel.invokeMethod('maximizeWindow');
      }
    }

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: isDark
          ? const Color(0xFF16162A).withValues(alpha: 0.88)
          : const Color(0xFFF0F0FA).withValues(alpha: 0.88),
        border: Border(
          bottom: BorderSide(
            color: FluentTheme.of(context).resources.cardStrokeColorDefault,
            width: 1,
          ),
        ),
      ),
      child: Row(children: [
        Expanded(child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: toggleMaximize,
          onPanStart: (_) => windowManager.startDragging(),
          child: Row(children: [
            const SizedBox(width: 12),
            Icon(FluentIcons.touch, size: 14, color: FluentTheme.of(context).accentColor),
            const SizedBox(width: 8),
            Text('Clicker', style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600,
              fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
              color: FluentTheme.of(context).resources.textFillColorPrimary,
            )),
          ]),
        )),
        _TopMostButton(isDark: isDark, isPinned: state.alwaysOnTop, animations: animations, onToggle: () {
          final v = !state.alwaysOnTop;
          state.setAlwaysOnTop(v);
          windowManager.setAlwaysOnTop(v);
        }),
        _WindowButton(
          icon: FluentIcons.back_to_window,
          isDark: isDark,
          animations: animations,
          tooltip: '悬浮窗',
          onPressed: onFloatingMode,
        ),
        _WindowButton(icon: FluentIcons.chrome_minimize, isDark: isDark, animations: animations, onPressed: () => _platformChannel.invokeMethod('minimizeWindow')),
        _MaximizeButton(isDark: isDark, isMaximized: isMaximized, animations: animations),
        _WindowButton(icon: FluentIcons.chrome_close, isDark: isDark, animations: animations, isClose: true, onPressed: () => windowManager.close()),
      ]),
    );
  }
}


class _TopMostButton extends StatefulWidget {
  final bool isDark;
  final bool isPinned;
  final bool animations;
  final VoidCallback onToggle;
  const _TopMostButton({required this.isDark, required this.isPinned, required this.animations, required this.onToggle});
  @override
  State<_TopMostButton> createState() => _TopMostButtonState();
}

class _TopMostButtonState extends State<_TopMostButton> with SingleTickerProviderStateMixin {
  bool _hovering = false;
  late final AnimationController _scaleCtrl;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _scaleCtrl, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = FluentTheme.of(context).accentColor;
    final bgColor = _hovering
      ? (widget.isDark ? const Color(0xFF404060) : const Color(0xFFE0E0F0))
      : Colors.transparent;
    return Tooltip(
      message: widget.isPinned ? '取消置顶' : '置顶',
      child: GestureDetector(
        onTap: widget.onToggle,
        child: MouseRegion(
          onEnter: (_) => setState(() { _hovering = true; _scaleCtrl.forward(); }),
          onExit: (_) => setState(() { _hovering = false; _scaleCtrl.reverse(); }),
          child: Container(
            width: 36, height: 36, color: bgColor,
            child: Center(child: ScaleTransition(
              scale: widget.animations ? _scaleAnim : const AlwaysStoppedAnimation(1.0),
              child: AnimatedSwitcher(
                duration: widget.animations ? const Duration(milliseconds: 200) : Duration.zero,
                transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                child: Icon(
                  widget.isPinned ? FluentIcons.pinned_fill : FluentIcons.pinned,
                  key: ValueKey(widget.isPinned),
                  size: 10,
                  color: widget.isPinned ? accent : (widget.isDark ? const Color(0xFF9090B0) : const Color(0xFF6A6A80)),
                ),
              ),
            )),
          ),
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  final IconData icon;
  final bool isDark;
  final bool isClose;
  final bool animations;
  final String? tooltip;
  final VoidCallback onPressed;
  const _WindowButton({required this.icon, required this.isDark, this.isClose = false, required this.animations, this.tooltip, required this.onPressed});
  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> with SingleTickerProviderStateMixin {
  bool _hovering = false;
  late final AnimationController _scaleCtrl;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _scaleCtrl, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = widget.isClose
      ? (_hovering ? FluentTheme.of(context).resources.systemFillColorCritical : Colors.transparent)
      : (_hovering ? (widget.isDark ? const Color(0xFF404060) : const Color(0xFFE0E0F0)) : Colors.transparent);
    return Tooltip(
      message: widget.tooltip ?? '',
      child: GestureDetector(
        onTap: widget.onPressed,
        child: MouseRegion(
          onEnter: (_) => setState(() { _hovering = true; _scaleCtrl.forward(); }),
          onExit: (_) => setState(() { _hovering = false; _scaleCtrl.reverse(); }),
          child: Container(
              width: 46, height: 36, color: bgColor,
              child: Center(child: ScaleTransition(
                scale: widget.animations ? _scaleAnim : const AlwaysStoppedAnimation(1.0),
                child: Icon(widget.icon, size: 10,
                  color: _hovering && widget.isClose ? Colors.white : (widget.isDark ? const Color(0xFF9090B0) : const Color(0xFF6A6A80)),
                ),
              )),
            ),
        ),
      ),
    );
  }
}

class _MaximizeButton extends StatefulWidget {
  final bool isDark;
  final bool isMaximized;
  final bool animations;
  const _MaximizeButton({required this.isDark, required this.isMaximized, required this.animations});
  @override
  State<_MaximizeButton> createState() => _MaximizeButtonState();
}

class _MaximizeButtonState extends State<_MaximizeButton> with SingleTickerProviderStateMixin {
  bool _hovering = false;
  late final AnimationController _scaleCtrl;
  late final Animation<double> _scaleAnim;
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
    _scaleAnim = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _scaleCtrl, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.isDark ? const Color(0xFF9090B0) : const Color(0xFF6A6A80);
    return GestureDetector(
      onTap: () {
        if (widget.isMaximized) {
          _platformChannel.invokeMethod('unmaximizeWindow');
        } else {
          _platformChannel.invokeMethod('maximizeWindow');
        }
      },
      child: MouseRegion(
        onEnter: (_) => setState(() { _hovering = true; _scaleCtrl.forward(); }),
        onExit: (_) => setState(() { _hovering = false; _scaleCtrl.reverse(); }),
        child: Container(
            width: 46, height: 36,
            color: _hovering ? (widget.isDark ? const Color(0xFF404060) : const Color(0xFFE0E0F0)) : Colors.transparent,
            child: Center(
              child: ScaleTransition(
                scale: widget.animations ? _scaleAnim : const AlwaysStoppedAnimation(1.0),
                child: AnimatedSwitcher(
                  duration: widget.animations ? const Duration(milliseconds: 200) : Duration.zero,
                  transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                  child: widget.isMaximized
                    ? _RestoreIcon(key: const ValueKey('restore'), color: color)
                    : _MaximizeIcon(key: const ValueKey('maximize'), color: color),
                ),
              ),
            ),
          ),
      ),
    );
  }
}


class _MaximizeIcon extends StatelessWidget {
  final Color color;
  const _MaximizeIcon({super.key, required this.color});
  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(10, 10), painter: _RectPainter(color: color));
}

class _RestoreIcon extends StatelessWidget {
  final Color color;
  const _RestoreIcon({super.key, required this.color});
  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(10, 10), painter: _RestorePainter(color: color));
}

class _RectPainter extends CustomPainter {
  final Color color;
  _RectPainter({required this.color});
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1), p);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RestorePainter extends CustomPainter {
  final Color color;
  _RestorePainter({required this.color});
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1;
    canvas.drawRect(Rect.fromLTWH(0, 2.5, size.width - 3, size.height - 3), p);
    canvas.drawRect(Rect.fromLTWH(2.5, 0, size.width - 3, size.height - 3), p);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
