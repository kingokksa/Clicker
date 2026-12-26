import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../models/clicker_config.dart';
import '../services/app_state.dart';
import '../services/plugin/plugin_manager.dart';
import '../services/screen_overlay_service.dart';

const double _kEdgeHideThreshold = 6;
const double _kEdgePeekSize = 4;

const Map<ClickType, String> _clickTypeLabels = {
  ClickType.single: '单击',
  ClickType.double: '双击',
  ClickType.drag: '拖拽',
  ClickType.swipe: '扫过',
  ClickType.sequence: '序列',
};

const Map<MouseButton, String> _mouseButtonLabels = {
  MouseButton.left: '左键',
  MouseButton.right: '右键',
  MouseButton.middle: '中键',
  MouseButton.scrollUp: '滚上',
  MouseButton.scrollDown: '滚下',
  MouseButton.x1: '侧1',
  MouseButton.x2: '侧2',
};

const Map<KeyActionMode, String> _keyActionLabels = {
  KeyActionMode.repeat: '重复',
  KeyActionMode.hold: '按住',
  KeyActionMode.sequence: '序列',
  KeyActionMode.combo: '组合键',
  KeyActionMode.text: '打字',
};

const Map<String, String> _keyDisplayNames = {
  'space': 'Space',
  'enter': 'Enter',
  'tab': 'Tab',
  'escape': 'Esc',
  'backspace': 'Back',
  'delete': 'Del',
  'insert': 'Ins',
  'home': 'Home',
  'end': 'End',
  'pageup': 'PgUp',
  'pagedown': 'PgDn',
  'up': '↑',
  'down': '↓',
  'left': '←',
  'right': '→',
  'capslock': 'Caps',
  'shift': 'Shift',
  'ctrl': 'Ctrl',
  'alt': 'Alt',
  'num0': 'Num0',
  'num1': 'Num1',
  'num2': 'Num2',
  'num3': 'Num3',
  'num4': 'Num4',
  'num5': 'Num5',
  'num6': 'Num6',
  'num7': 'Num7',
  'num8': 'Num8',
  'num9': 'Num9',
};

String _keyLabel(String key) {
  final lower = key.toLowerCase();
  final mapped = _keyDisplayNames[lower];
  if (mapped != null) return mapped;
  if (lower.length == 1) return lower.toUpperCase();
  return key.toUpperCase();
}

ScrollbarThemeData _thinScrollbarStyle(BuildContext context) {
  final resources = FluentTheme.of(context).resources;
  return ScrollbarThemeData(
    thickness: 6,
    hoveringThickness: 8,
    scrollbarColor: resources.textFillColorTertiary.withValues(alpha: 0.4),
    scrollbarPressingColor: resources.textFillColorSecondary.withValues(alpha: 0.7),
    backgroundColor: resources.controlFillColorTransparent,
    radius: const Radius.circular(4),
    hoveringRadius: const Radius.circular(4),
    crossAxisMargin: 1,
    mainAxisMargin: 2,
  );
}

class FloatingWindow extends StatefulWidget {
  static const double panelWidth = 320;
  static const double collapsedHeight = 120;
  static const double expandedHeight = 500;

  final VoidCallback onSwitchToMain;

  const FloatingWindow({super.key, required this.onSwitchToMain});

  @override
  State<FloatingWindow> createState() => _FloatingWindowState();
}

class _FloatingWindowState extends State<FloatingWindow> {
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');

  bool _expanded = false;
  bool _edgeHidden = false;
  Edge? _hiddenEdge;
  Offset _lastPosition = Offset.zero;
  Timer? _edgeHideTimer;
  bool _dragging = false;
  DateTime _hiddenAt = DateTime.fromMillisecondsSinceEpoch(0);
  OverlayEntry? _overlayEntry;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _edgeHideTimer?.cancel();
    _overlayEntry?.remove();
    _scrollController.dispose();
    super.dispose();
  }

  ui.Display? get _primaryDisplay {
    final displays = ui.PlatformDispatcher.instance.displays;
    return displays.isEmpty ? null : displays.first;
  }

  double get _screenWidth {
    final display = _primaryDisplay;
    if (display == null) return 1920;
    return display.size.width / display.devicePixelRatio;
  }

  double get _screenHeight {
    final display = _primaryDisplay;
    if (display == null) return 1080;
    return display.size.height / display.devicePixelRatio;
  }

  double _targetExpandedHeight() {
    return math.min(
      FloatingWindow.expandedHeight,
      math.max(320.0, _screenHeight - 120.0),
    );
  }

  Future<void> _resizeHeight(double height) async {
    try {
      await _platformChannel.invokeMethod('resizeFloatingWindow', [
        FloatingWindow.panelWidth.round(),
        height.round(),
      ]);
    } catch (_) {}
  }

  void _toggleExpanded() {
    final next = !_expanded;
    if (_edgeHidden) {
      unawaited(_showFromEdge());
    }
    if (!next && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() => _expanded = next);
    unawaited(_resizeHeight(
      next ? _targetExpandedHeight() : FloatingWindow.collapsedHeight,
    ));
  }

  Future<void> _rememberPosition() async {
    try {
      _lastPosition = await windowManager.getPosition();
    } catch (_) {}
  }

  Future<void> _startDrag() async {
    if (_dragging) return;
    _dragging = true;
    _edgeHideTimer?.cancel();
    if (_edgeHidden) {
      await _showFromEdge();
    }
    await _rememberPosition();
    try {
      await windowManager.startDragging();
    } catch (_) {}
    _dragging = false;
    if (!mounted) return;
    await _rememberPosition();
    _scheduleEdgeHideCheck();
  }

  void _scheduleEdgeHideCheck() {
    _edgeHideTimer?.cancel();
    if (_edgeHidden) return;
    _edgeHideTimer = Timer(const Duration(milliseconds: 900), _maybeHideToEdge);
  }

  Future<void> _maybeHideToEdge() async {
    if (!mounted || _edgeHidden || _dragging) return;
    final Offset pos;
    try {
      pos = await windowManager.getPosition();
    } catch (_) {
      return;
    }
    if (!mounted || _edgeHidden || _dragging) return;
    _lastPosition = pos;
    final screenWidth = _screenWidth;
    const winWidth = FloatingWindow.panelWidth;

    Edge? nearEdge;
    if (pos.dx <= _kEdgeHideThreshold) {
      nearEdge = Edge.left;
    } else if (pos.dx + winWidth >= screenWidth - _kEdgeHideThreshold) {
      nearEdge = Edge.right;
    } else if (pos.dy <= _kEdgeHideThreshold) {
      nearEdge = Edge.top;
    }
    if (nearEdge == null) return;

    final winHeight =
        _expanded ? _targetExpandedHeight() : FloatingWindow.collapsedHeight;
    final Offset target;
    switch (nearEdge) {
      case Edge.left:
        target = Offset(-winWidth + _kEdgePeekSize, pos.dy);
      case Edge.right:
        target = Offset(screenWidth - _kEdgePeekSize, pos.dy);
      case Edge.top:
        target = Offset(pos.dx, -winHeight + _kEdgePeekSize);
    }
    _hiddenEdge = nearEdge;
    _edgeHidden = true;
    _hiddenAt = DateTime.now();
    try {
      await windowManager.setPosition(target);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _showFromEdge() async {
    if (!_edgeHidden || _hiddenEdge == null) return;
    final edge = _hiddenEdge!;
    final screenWidth = _screenWidth;
    const winWidth = FloatingWindow.panelWidth;
    final Offset target;
    switch (edge) {
      case Edge.left:
        target = Offset(0, _lastPosition.dy);
      case Edge.right:
        target = Offset(screenWidth - winWidth, _lastPosition.dy);
      case Edge.top:
        target = Offset(_lastPosition.dx, 0);
    }
    _edgeHidden = false;
    _hiddenEdge = null;
    try {
      await windowManager.setPosition(target);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<String?> _pickKey(String currentKey) {
    final completer = Completer<String?>();
    late OverlayEntry entry;
    void close() {
      if (_overlayEntry == entry) _overlayEntry = null;
      if (entry.mounted) entry.remove();
      if (!completer.isCompleted) completer.complete(null);
    }

    entry = OverlayEntry(
      builder: (ctx) => _KeyPickerOverlay(
        currentKey: currentKey,
        onSelected: (key) {
          if (_overlayEntry == entry) _overlayEntry = null;
          if (entry.mounted) entry.remove();
          if (!completer.isCompleted) completer.complete(key);
        },
        onDismiss: close,
      ),
    );
    _overlayEntry = entry;
    Overlay.of(context).insert(entry);
    return completer.future;
  }

  Future<void> _pickPosition({
    required ClickerConfig Function(
      AppState state,
      ClickerConfig config,
      int x,
      int y,
    ) buildConfig,
  }) async {
    final result = await ScreenOverlayService.instance.startPick();
    if (!mounted || result == null) return;
    final state = context.read<AppState>();
    state.setClickerConfig(
      buildConfig(state, state.clickerConfig, result.$1, result.$2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final config = context.select<AppState, ClickerConfig>(
      (s) => s.clickerConfig,
    );
    final isRunning = context.select<AppState, bool>(
      (s) => s.isClickerRunning,
    );
    final isPaused = context.select<AppState, bool>(
      (s) => s.clickService.isUserPaused,
    );
    final pinned = context.select<AppState, bool>(
      (s) => s.floatingAlwaysOnTop,
    );
    final backgroundTitle = context.select<AppState, String>(
      (s) => s.backgroundTitle,
    );

    final theme = FluentTheme.of(context);
    final resources = theme.resources;

    return MouseRegion(
      onEnter: (_) {
        if (_edgeHidden &&
            DateTime.now().difference(_hiddenAt).inMilliseconds > 320) {
          unawaited(_showFromEdge());
        }
      },
      onExit: (_) => _scheduleEdgeHideCheck(),
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            color: theme.scaffoldBackgroundColor,
            border: Border.all(color: resources.cardStrokeColorDefault),
          ),
          child: ClipRect(
            child: Column(
              children: [
                _buildHeader(
                  context,
                  state,
                  config,
                  isRunning,
                  isPaused,
                  pinned,
                ),
                Container(height: 1, color: resources.dividerStrokeColorDefault),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    children: [
                      _buildMainRow(context, state, config, isRunning),
                      const SizedBox(height: 6),
                      _buildIntervalRow(context, state, config),
                    ],
                  ),
                ),
                if (_expanded) ...[
                  Container(
                    height: 1,
                    color: resources.dividerStrokeColorDefault,
                  ),
                  Expanded(
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: Scrollbar(
                        controller: _scrollController,
                        thumbVisibility: true,
                        style: _thinScrollbarStyle(context),
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: _buildExpandedContent(
                              context,
                              state,
                              config,
                              backgroundTitle,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    AppState state,
    ClickerConfig config,
    bool isRunning,
    bool isPaused,
    bool pinned,
  ) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final accent = theme.accentColor;
    final statusColor = isRunning
        ? resources.systemFillColorSuccess
        : isPaused
            ? resources.systemFillColorCaution
            : resources.textFillColorTertiary;

    return SizedBox(
      height: 36,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => unawaited(_startDrag()),
              onDoubleTap: _toggleExpanded,
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'Clicker',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: resources.textFillColorPrimary,
                        ),
                      ),
                      if (isPaused) ...[
                        const SizedBox(width: 7),
                        Text(
                          '已暂停',
                          style: TextStyle(
                            fontSize: 11,
                            color: resources.systemFillColorCaution,
                          ),
                        ),
                      ] else if (isRunning) ...[
                        const SizedBox(width: 7),
                        ValueListenableBuilder<int>(
                          valueListenable: state.clickCountNotifier,
                          builder: (_, count, __) => Text(
                            '$count 次',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          _IconButton(
            icon: _expanded ? FluentIcons.chevron_up : FluentIcons.chevron_down,
            tooltip: _expanded ? '收起' : '展开',
            size: 26,
            iconSize: 12,
            onPressed: _toggleExpanded,
          ),
          const SizedBox(width: 2),
          _IconButton(
            icon: pinned ? FluentIcons.pinned_fill : FluentIcons.pinned,
            tooltip: pinned ? '取消置顶' : '置顶',
            size: 26,
            iconSize: 12,
            active: pinned,
            onPressed: () {
              final next = !pinned;
              state.setFloatingAlwaysOnTop(next);
              unawaited(windowManager.setAlwaysOnTop(next));
            },
          ),
          const SizedBox(width: 2),
          _IconButton(
            icon: FluentIcons.back_to_window,
            tooltip: '主窗口',
            size: 26,
            iconSize: 12,
            onPressed: widget.onSwitchToMain,
          ),
          const SizedBox(width: 2),
          _IconButton(
            icon: FluentIcons.chrome_close,
            tooltip: '隐藏',
            size: 26,
            iconSize: 12,
            onPressed: () => unawaited(windowManager.hide()),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildMainRow(
    BuildContext context,
    AppState state,
    ClickerConfig config,
    bool isRunning,
  ) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;

    return SizedBox(
      height: 30,
      child: Row(
        children: [
          _PrimaryButton(
            running: isRunning,
            enabled: config.autoClickEnabled,
            onPressed: state.toggleClicker,
          ),
          const SizedBox(width: 6),
          _IconButton(
            icon: FluentIcons.warning,
            tooltip: '紧急停止',
            size: 28,
            iconSize: 14,
            color: resources.systemFillColorCaution,
            onPressed: () {
              state.stopClicker();
              AppState.broadcastEmergencyStop();
            },
          ),
          const Spacer(),
          _IconButton(
            icon: FluentIcons.touch_pointer,
            tooltip: '鼠标',
            size: 28,
            iconSize: 14,
            active: config.clickMode == ClickMode.mouse,
            onPressed: () {
              if (config.clickMode != ClickMode.mouse) {
                state.setClickerConfig(config.copyWith(clickMode: ClickMode.mouse));
              }
            },
          ),
          const SizedBox(width: 4),
          _IconButton(
            icon: FluentIcons.keyboard_classic,
            tooltip: '键盘',
            size: 28,
            iconSize: 14,
            active: config.clickMode == ClickMode.keyboard,
            onPressed: () {
              if (config.clickMode != ClickMode.keyboard) {
                state.setClickerConfig(
                  config.copyWith(clickMode: ClickMode.keyboard),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildIntervalRow(
    BuildContext context,
    AppState state,
    ClickerConfig config,
  ) {
    final resources = FluentTheme.of(context).resources;
    final interval = config.intervalMs.round();
    const presets = [50, 100, 200, 500];

    return SizedBox(
      height: 28,
      child: Row(
        children: [
          Text(
            '间隔',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: resources.textFillColorSecondary,
            ),
          ),
          const SizedBox(width: 6),
          _IntField(
            value: interval,
            min: 1,
            max: 600000,
            width: 64,
            height: 28,
            onChanged: (v) => state.setClickerConfig(
              config.copyWith(intervalMs: v.toDouble()),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'ms',
            style: TextStyle(
              fontSize: 11,
              color: resources.textFillColorTertiary,
            ),
          ),
          const Spacer(),
          for (final preset in presets) ...[
            const SizedBox(width: 4),
            _Chip(
              label: '$preset',
              selected: interval == preset,
              height: 24,
              onTap: () {
                FocusManager.instance.primaryFocus?.unfocus();
                state.setClickerConfig(
                  state.clickerConfig.copyWith(intervalMs: preset.toDouble()),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: FluentTheme.of(context).resources.textFillColorSecondary,
        ),
      ),
    );
  }

  List<Widget> _buildExpandedContent(
    BuildContext context,
    AppState state,
    ClickerConfig config,
    String backgroundTitle,
  ) {
    final isKeyboard = config.clickMode == ClickMode.keyboard;
    final children = <Widget>[];

    if (isKeyboard) {
      children.addAll(_keyboardContent(state, config, backgroundTitle));
    } else {
      children.addAll(_mouseContent(state, config));
    }

    children.add(const SizedBox(height: 12));
    children.add(_sectionLabel(context, '重复模式'));
    children.add(Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _Chip(
          label: '无限',
          selected: config.repeatMode == ClickRepeatMode.infinite,
          onTap: () => state.setClickerConfig(
            config.copyWith(repeatMode: ClickRepeatMode.infinite),
          ),
        ),
        _Chip(
          label: '次数',
          selected: config.repeatMode == ClickRepeatMode.count,
          onTap: () => state.setClickerConfig(
            config.copyWith(repeatMode: ClickRepeatMode.count),
          ),
        ),
        _Chip(
          label: '时长',
          selected: config.repeatMode == ClickRepeatMode.duration,
          onTap: () => state.setClickerConfig(
            config.copyWith(repeatMode: ClickRepeatMode.duration),
          ),
        ),
        if (config.repeatMode == ClickRepeatMode.count) ...[
          _IntField(
            value: config.repeatCount,
            min: 1,
            max: 99999999,
            width: 72,
            onChanged: (v) => state.setClickerConfig(
              config.copyWith(repeatCount: v),
            ),
          ),
          Text(
            '次',
            style: TextStyle(
              fontSize: 11,
              color: FluentTheme.of(context).resources.textFillColorTertiary,
            ),
          ),
        ] else if (config.repeatMode == ClickRepeatMode.duration) ...[
          _IntField(
            value: config.durationSeconds,
            min: 1,
            max: 86400,
            width: 64,
            onChanged: (v) => state.setClickerConfig(
              config.copyWith(durationSeconds: v),
            ),
          ),
          Text(
            '秒',
            style: TextStyle(
              fontSize: 11,
              color: FluentTheme.of(context).resources.textFillColorTertiary,
            ),
          ),
        ],
      ],
    ));

    if (!isKeyboard) {
      children.add(const SizedBox(height: 12));
      children.add(_sectionLabel(context, '按下保持'));
      children.add(Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final ms in const [0, 10, 20, 50, 100])
            _Chip(
              label: ms == 0 ? '不保持' : '${ms}ms',
              selected: config.clickHoldMs == ms,
              onTap: () => state.setClickerConfig(
                config.copyWith(clickHoldMs: ms),
              ),
            ),
          _IntField(
            value: config.clickHoldMs,
            min: 0,
            max: 60000,
            width: 56,
            onChanged: (v) => state.setClickerConfig(
              config.copyWith(clickHoldMs: v),
            ),
          ),
          Text(
            'ms',
            style: TextStyle(
              fontSize: 11,
              color: FluentTheme.of(context).resources.textFillColorTertiary,
            ),
          ),
        ],
      ));
    }

    children.add(const SizedBox(height: 12));
    children.add(_sectionLabel(context, '用户介入'));
    children.add(_ToggleRow(
      label: '用户输入时',
      value: config.userInterventionEnabled,
      onChanged: (v) => state.setClickerConfig(
        config.copyWith(userInterventionEnabled: v),
      ),
    ));
    if (config.userInterventionEnabled) {
      children.add(const SizedBox(height: 6));
      children.add(Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          _Chip(
            label: '暂停后恢复',
            selected: !config.userInterventionStop,
            onTap: () => state.setClickerConfig(
              config.copyWith(userInterventionStop: false),
            ),
          ),
          _Chip(
            label: '直接停止',
            selected: config.userInterventionStop,
            onTap: () => state.setClickerConfig(
              config.copyWith(userInterventionStop: true),
            ),
          ),
        ],
      ));
      if (!config.userInterventionStop) {
        children.add(const SizedBox(height: 6));
        children.add(Row(
          children: [
            Text(
              '恢复延迟',
              style: TextStyle(
                fontSize: 12,
                color:
                    FluentTheme.of(context).resources.textFillColorSecondary,
              ),
            ),
            const SizedBox(width: 6),
            _IntField(
              value: config.userInterventionResumeMs,
              min: 100,
              max: 60000,
              width: 64,
              onChanged: (v) => state.setClickerConfig(
                config.copyWith(userInterventionResumeMs: v),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              'ms',
              style: TextStyle(
                fontSize: 11,
                color: FluentTheme.of(context).resources.textFillColorTertiary,
              ),
            ),
          ],
        ));
      }
    }

    return children;
  }

  List<Widget> _mouseContent(AppState state, ClickerConfig config) {
    final children = <Widget>[];
    children.add(_sectionLabel(context, '操作类型'));
    children.add(Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final type in ClickType.values)
          _Chip(
            label: _clickTypeLabels[type]!,
            selected: config.clickType == type,
            onTap: () => state.setClickerConfig(
              config.copyWith(clickType: type),
            ),
          ),
      ],
    ));

    final isSimple = config.clickType == ClickType.single ||
        config.clickType == ClickType.double;
    if (isSimple) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '鼠标按键'));
      children.add(Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final button in MouseButton.values)
            _Chip(
              label: _mouseButtonLabels[button]!,
              selected: config.mouseButton == button,
              onTap: () => state.setClickerConfig(
                config.copyWith(mouseButton: button),
              ),
            ),
        ],
      ));
    }

    if (isSimple || config.clickType == ClickType.sequence) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '点击位置'));
      children.add(_positionSelector(state, config));
    }

    if (config.clickType == ClickType.drag) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '拖拽路径'));
      children.add(_coordRow(
        '起点',
        config.dragStartX,
        config.dragStartY,
        (x) => state.setClickerConfig(
          state.clickerConfig.copyWith(dragStartX: x),
        ),
        (y) => state.setClickerConfig(
          state.clickerConfig.copyWith(dragStartY: y),
        ),
        () => _pickPosition(
          buildConfig: (s, c, x, y) => c.copyWith(dragStartX: x, dragStartY: y),
        ),
      ));
      children.add(const SizedBox(height: 6));
      children.add(_coordRow(
        '终点',
        config.dragEndX,
        config.dragEndY,
        (x) => state.setClickerConfig(
          state.clickerConfig.copyWith(dragEndX: x),
        ),
        (y) => state.setClickerConfig(
          state.clickerConfig.copyWith(dragEndY: y),
        ),
        () => _pickPosition(
          buildConfig: (s, c, x, y) => c.copyWith(dragEndX: x, dragEndY: y),
        ),
      ));
    }

    if (config.clickType == ClickType.swipe) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '扫过路径'));
      children.add(_coordRow(
        '起点',
        config.swipeStartX,
        config.swipeStartY,
        (x) => state.setClickerConfig(
          state.clickerConfig.copyWith(swipeStartX: x),
        ),
        (y) => state.setClickerConfig(
          state.clickerConfig.copyWith(swipeStartY: y),
        ),
        () => _pickPosition(
          buildConfig: (s, c, x, y) => c.copyWith(
            swipeStartX: x,
            swipeStartY: y,
          ),
        ),
      ));
      children.add(const SizedBox(height: 6));
      children.add(_coordRow(
        '终点',
        config.swipeEndX,
        config.swipeEndY,
        (x) => state.setClickerConfig(
          state.clickerConfig.copyWith(swipeEndX: x),
        ),
        (y) => state.setClickerConfig(
          state.clickerConfig.copyWith(swipeEndY: y),
        ),
        () => _pickPosition(
          buildConfig: (s, c, x, y) => c.copyWith(swipeEndX: x, swipeEndY: y),
        ),
      ));
    }

    if (config.clickType == ClickType.sequence) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '动作序列'));
      children.add(Row(
        children: [
          Expanded(
            child: Text(
              '${config.mouseSequence.length} 个动作',
              style: TextStyle(
                fontSize: 12,
                color:
                    FluentTheme.of(context).resources.textFillColorSecondary,
              ),
            ),
          ),
          _SmallButton(
            label: '在主窗口编辑',
            icon: FluentIcons.edit,
            onPressed: widget.onSwitchToMain,
          ),
        ],
      ));
    }

    return children;
  }

  Widget _positionSelector(AppState state, ClickerConfig config) {
    final isFixed = config.positionMode == PositionMode.fixed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _Chip(
              label: '跟随鼠标',
              selected: !isFixed,
              onTap: () => state.setClickerConfig(
                config.copyWith(positionMode: PositionMode.current),
              ),
            ),
            _Chip(
              label: '固定位置',
              selected: isFixed,
              onTap: () => state.setClickerConfig(
                config.copyWith(positionMode: PositionMode.fixed),
              ),
            ),
          ],
        ),
        if (isFixed) ...[
          const SizedBox(height: 6),
          _coordRow(
            '坐标',
            config.fixedX,
            config.fixedY,
            (x) => state.setClickerConfig(
              state.clickerConfig.copyWith(fixedX: x),
            ),
            (y) => state.setClickerConfig(
              state.clickerConfig.copyWith(fixedY: y),
            ),
            () => _pickPosition(
              buildConfig: (s, c, x, y) => c.copyWith(fixedX: x, fixedY: y),
            ),
          ),
          const SizedBox(height: 4),
          _ToggleRow(
            label: '不移动光标',
            value: config.clickWithoutMovingCursor,
            onChanged: (v) => state.setClickerConfig(
              config.copyWith(clickWithoutMovingCursor: v),
            ),
          ),
        ],
      ],
    );
  }

  Widget _coordRow(
    String label,
    int x,
    int y,
    ValueChanged<int> onXChanged,
    ValueChanged<int> onYChanged,
    VoidCallback onPick,
  ) {
    final resources = FluentTheme.of(context).resources;
    final textStyle = TextStyle(
      fontSize: 11,
      color: resources.textFillColorSecondary,
    );
    return Row(
      children: [
        SizedBox(
          width: 30,
          child: Text(label, style: textStyle),
        ),
        Text('X', style: textStyle),
        const SizedBox(width: 3),
        SizedBox(
          width: 62,
          child: _IntField(
            value: x,
            min: -100000,
            max: 100000,
            allowNegative: true,
            onChanged: onXChanged,
          ),
        ),
        const SizedBox(width: 6),
        Text('Y', style: textStyle),
        const SizedBox(width: 3),
        SizedBox(
          width: 62,
          child: _IntField(
            value: y,
            min: -100000,
            max: 100000,
            allowNegative: true,
            onChanged: onYChanged,
          ),
        ),
        const Spacer(),
        _IconButton(
          icon: FluentIcons.location,
          tooltip: '选取坐标',
          size: 28,
          iconSize: 13,
          onPressed: onPick,
        ),
      ],
    );
  }

  List<Widget> _keyboardContent(
    AppState state,
    ClickerConfig config,
    String backgroundTitle,
  ) {
    final children = <Widget>[];
    children.add(_sectionLabel(context, '按键动作'));
    children.add(Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final mode in KeyActionMode.values)
          _Chip(
            label: _keyActionLabels[mode]!,
            selected: config.keyActionMode == mode,
            onTap: () => state.setClickerConfig(
              config.copyWith(keyActionMode: mode),
            ),
          ),
      ],
    ));

    if (config.keyActionMode == KeyActionMode.sequence) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '按键序列'));
      children.addAll(_keySequenceEditor(state, config));
    } else if (config.keyActionMode == KeyActionMode.combo) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '组合键'));
      children.addAll(_comboEditor(state, config));
    } else if (config.keyActionMode == KeyActionMode.text) {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '自动打字'));
      children.add(_EditableTextBox(
        value: config.textToType,
        onChanged: (v) => state.setClickerConfig(
          state.clickerConfig.copyWith(textToType: v),
        ),
      ));
      children.add(const SizedBox(height: 6));
      children.add(Row(
        children: [
          Text(
            '打字间隔',
            style: TextStyle(
              fontSize: 12,
              color: FluentTheme.of(context).resources.textFillColorSecondary,
            ),
          ),
          const SizedBox(width: 6),
          _IntField(
            value: config.textTypeDelayMs,
            min: 1,
            max: 5000,
            width: 60,
            onChanged: (v) => state.setClickerConfig(
              state.clickerConfig.copyWith(textTypeDelayMs: v),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'ms',
            style: TextStyle(
              fontSize: 11,
              color: FluentTheme.of(context).resources.textFillColorTertiary,
            ),
          ),
        ],
      ));
    } else {
      children.add(const SizedBox(height: 10));
      children.add(_sectionLabel(context, '按键'));
      children.add(_SelectorButton(
        label: _keyLabel(config.keyToRepeat),
        onPressed: () async {
          final picked = await _pickKey(config.keyToRepeat);
          if (!mounted || picked == null) return;
          final current = state.clickerConfig;
          state.setClickerConfig(current.copyWith(keyToRepeat: picked));
        },
      ));
      children.add(const SizedBox(height: 6));
      children.add(Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final key in const [
            'space',
            'enter',
            'tab',
            'escape',
            'delete',
            'up',
            'down',
            'left',
            'right',
          ])
            _Chip(
              label: _keyLabel(key),
              selected: config.keyToRepeat.toLowerCase() == key,
              onTap: () => state.setClickerConfig(
                config.copyWith(keyToRepeat: key),
              ),
            ),
        ],
      ));
    }

    if (PluginManager.instance.isEnabled('background_execution')) {
      children.add(const SizedBox(height: 12));
      children.add(_ToggleRow(
        label: '后台按键',
        value: config.backgroundExecutionEnabled,
        onChanged: (v) => state.setClickerConfig(
          config.copyWith(backgroundExecutionEnabled: v),
        ),
      ));
      if (config.backgroundExecutionEnabled) {
        children.add(const SizedBox(height: 4));
        children.add(Row(
          children: [
            Expanded(
              child: Text(
                backgroundTitle.isEmpty ? '当前屏幕' : backgroundTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color:
                      FluentTheme.of(context).resources.textFillColorSecondary,
                ),
              ),
            ),
            const SizedBox(width: 4),
            _IconButton(
              icon: FluentIcons.edit,
              tooltip: '选择目标窗口',
              size: 26,
              iconSize: 12,
              onPressed: widget.onSwitchToMain,
            ),
          ],
        ));
      }
    }

    return children;
  }

  List<Widget> _keySequenceEditor(AppState state, ClickerConfig config) {
    final sequence = config.keySequence;
    return [
      if (sequence.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '暂无按键',
            style: TextStyle(
              fontSize: 12,
              color: FluentTheme.of(context).resources.textFillColorTertiary,
            ),
          ),
        )
      else ...[
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (var i = 0; i < sequence.length; i++)
              _RemovableToken(
                label: _keyLabel(sequence[i].key),
                onRemove: () {
                  final next = List<KeySequenceItem>.from(sequence)
                    ..removeAt(i);
                  state.setClickerConfig(
                    state.clickerConfig.copyWith(keySequence: next),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              '共 ${sequence.length} 个按键',
              style: TextStyle(
                fontSize: 11,
                color: FluentTheme.of(context).resources.textFillColorTertiary,
              ),
            ),
            const Spacer(),
            _TextLinkButton(
              label: '清空',
              onPressed: () => state.setClickerConfig(
                state.clickerConfig.copyWith(
                  keySequence: <KeySequenceItem>[],
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 6),
      _SmallButton(
        label: '添加按键',
        icon: FluentIcons.add,
        onPressed: () async {
          final picked = await _pickKey('space');
          if (!mounted || picked == null) return;
          final current = state.clickerConfig;
          final next = List<KeySequenceItem>.from(current.keySequence)
            ..add(KeySequenceItem(key: picked, delayMs: 50));
          state.setClickerConfig(current.copyWith(keySequence: next));
        },
      ),
    ];
  }

  List<Widget> _comboEditor(AppState state, ClickerConfig config) {
    final combo = config.comboKeys;
    const templates = <String, List<String>>{
      'Ctrl+C': ['ctrl', 'c'],
      'Ctrl+V': ['ctrl', 'v'],
      'Ctrl+Z': ['ctrl', 'z'],
      'Ctrl+A': ['ctrl', 'a'],
      'Alt+Tab': ['alt', 'tab'],
    };
    String comboKey(List<String> keys) =>
        keys.map((k) => k.toLowerCase()).join('+');

    return [
      if (combo.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '暂无按键',
            style: TextStyle(
              fontSize: 12,
              color: FluentTheme.of(context).resources.textFillColorTertiary,
            ),
          ),
        )
      else ...[
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (var i = 0; i < combo.length; i++)
              _RemovableToken(
                label: _keyLabel(combo[i]),
                onRemove: () {
                  final next = List<String>.from(combo)..removeAt(i);
                  state.setClickerConfig(
                    state.clickerConfig.copyWith(comboKeys: next),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              '共 ${combo.length} 个按键',
              style: TextStyle(
                fontSize: 11,
                color: FluentTheme.of(context).resources.textFillColorTertiary,
              ),
            ),
            const Spacer(),
            _TextLinkButton(
              label: '清空',
              onPressed: () => state.setClickerConfig(
                state.clickerConfig.copyWith(comboKeys: <String>[]),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 6),
      _SmallButton(
        label: '添加按键',
        icon: FluentIcons.add,
        onPressed: () async {
          final picked = await _pickKey('ctrl');
          if (!mounted || picked == null) return;
          final current = state.clickerConfig;
          final next = List<String>.from(current.comboKeys);
          if (!next.any((k) => k.toLowerCase() == picked.toLowerCase())) {
            next.add(picked);
          }
          state.setClickerConfig(current.copyWith(comboKeys: next));
        },
      ),
      const SizedBox(height: 8),
      Text(
        '常用组合',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: FluentTheme.of(context).resources.textFillColorSecondary,
        ),
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final entry in templates.entries)
            _Chip(
              label: entry.key,
              selected: comboKey(combo) == comboKey(entry.value),
              onTap: () => state.setClickerConfig(
                config.copyWith(comboKeys: List<String>.from(entry.value)),
              ),
            ),
        ],
      ),
    ];
  }
}

enum Edge { left, right, top }

class _PrimaryButton extends StatefulWidget {
  final bool running;
  final bool enabled;
  final VoidCallback onPressed;

  const _PrimaryButton({
    required this.running,
    required this.enabled,
    required this.onPressed,
  });

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final base = widget.running
        ? resources.systemFillColorCritical
        : theme.accentColor;
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onPressed : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 100),
          opacity: widget.enabled ? (_hovering ? 0.86 : 1.0) : 0.4,
          child: Container(
            width: 96,
            height: 30,
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(4),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.running ? FluentIcons.stop : FluentIcons.play,
                  size: 13,
                  color: Colors.white,
                ),
                const SizedBox(width: 5),
                Text(
                  widget.running ? '停止' : '开始',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color? color;
  final bool active;

  const _IconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.size,
    required this.iconSize,
    this.color,
    this.active = false,
  });

  @override
  State<_IconButton> createState() => _IconButtonState();
}

class _IconButtonState extends State<_IconButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final enabled = widget.onPressed != null;
    final foreground = !enabled
        ? resources.textFillColorDisabled
        : widget.active
            ? theme.accentColor
            : widget.color ?? resources.textFillColorSecondary;
    final background = !enabled
        ? resources.controlFillColorTransparent
        : widget.active
            ? theme.accentColor.withValues(alpha: 0.16)
            : _hovering
                ? resources.subtleFillColorSecondary
                : resources.controlFillColorTransparent;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: widget.size,
            height: widget.size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double height;

  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.height = 24,
  });

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final accent = theme.accentColor;
    final background = widget.selected
        ? accent.withValues(alpha: 0.16)
        : _hovering
            ? resources.controlFillColorSecondary
            : resources.controlFillColorDefault;
    final borderColor = widget.selected
        ? accent.withValues(alpha: 0.55)
        : resources.controlStrokeColorDefault;
    final foreground =
        widget.selected ? accent : resources.textFillColorSecondary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: borderColor),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 12,
                height: 1.1,
                fontWeight:
                    widget.selected ? FontWeight.w600 : FontWeight.w400,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IntField extends StatefulWidget {
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final double? width;
  final double height;
  final bool allowNegative;

  const _IntField({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.width,
    this.height = 28,
    this.allowNegative = false,
  });

  @override
  State<_IntField> createState() => _IntFieldState();
}

class _IntFieldState extends State<_IntField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value.toString());
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _IntField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && widget.value != oldWidget.value) {
      _controller.text = widget.value.toString();
    }
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) _commit();
    if (mounted) setState(() {});
  }

  void _commit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null) {
      _controller.text = widget.value.toString();
      return;
    }
    final clamped = parsed.clamp(widget.min, widget.max);
    final text = clamped.toString();
    if (_controller.text != text) {
      _controller.text = text;
    }
    if (clamped != widget.value) {
      widget.onChanged(clamped);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final accent = theme.accentColor;
    return GestureDetector(
      onTap: () {
        _focusNode.requestFocus();
        _controller.selection = TextSelection.collapsed(
          offset: _controller.text.length,
        );
      },
      child: Container(
        width: widget.width,
        height: widget.height,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: resources.controlFillColorDefault,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: _focusNode.hasFocus
                ? accent
                : resources.controlStrokeColorDefault,
          ),
        ),
        child: EditableText(
          controller: _controller,
          focusNode: _focusNode,
          style: TextStyle(
            fontSize: 12,
            color: resources.textFillColorPrimary,
          ),
          textAlign: TextAlign.center,
          cursorColor: accent,
          backgroundCursorColor: resources.controlStrokeColorDefault,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.allow(
              widget.allowNegative ? RegExp(r'[0-9-]') : RegExp(r'[0-9]'),
            ),
          ],
          maxLines: 1,
          onSubmitted: (_) => _commit(),
        ),
      ),
    );
  }
}

class _SelectorButton extends StatefulWidget {
  final String label;
  final VoidCallback onPressed;

  const _SelectorButton({
    required this.label,
    required this.onPressed,
  });

  @override
  State<_SelectorButton> createState() => _SelectorButtonState();
}

class _SelectorButtonState extends State<_SelectorButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final accent = theme.accentColor;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _hovering
                ? resources.controlFillColorSecondary
                : resources.controlFillColorDefault,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: resources.controlStrokeColorDefault),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
              Icon(
                FluentIcons.edit,
                size: 12,
                color: resources.textFillColorTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const _SmallButton({
    required this.label,
    this.icon,
    required this.onPressed,
  });

  @override
  State<_SmallButton> createState() => _SmallButtonState();
}

class _SmallButtonState extends State<_SmallButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final enabled = widget.onPressed != null;
    final foreground = enabled
        ? resources.textFillColorPrimary
        : resources.textFillColorDisabled;
    return MouseRegion(
      cursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _hovering
                ? resources.controlFillColorSecondary
                : resources.controlFillColorDefault,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: resources.controlStrokeColorDefault),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 12, color: foreground),
                const SizedBox(width: 4),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextLinkButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _TextLinkButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: theme.accentColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _RemovableToken extends StatelessWidget {
  final String label;
  final VoidCallback onRemove;

  const _RemovableToken({required this.label, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final accent = theme.accentColor;
    return Container(
      height: 24,
      padding: const EdgeInsets.only(left: 8, right: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: accent,
            ),
          ),
          Tooltip(
            message: '删除',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: SizedBox(
                  width: 20,
                  height: 24,
                  child: Icon(
                    FluentIcons.cancel,
                    size: 10,
                    color: accent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSwitch extends StatelessWidget {
  final bool value;

  const _CompactSwitch({required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final accent = theme.accentColor;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 110),
      width: 32,
      height: 18,
      padding: const EdgeInsets.all(2),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? accent : resources.controlFillColorDefault,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: value ? accent : resources.controlStrokeColorDefault,
        ),
      ),
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: value
              ? resources.textOnAccentFillColorPrimary
              : resources.textFillColorSecondary,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final resources = FluentTheme.of(context).resources;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: SizedBox(
          height: 26,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: resources.textFillColorSecondary,
                  ),
                ),
              ),
              _CompactSwitch(value: value),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditableTextBox extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _EditableTextBox({
    required this.value,
    required this.onChanged,
  });

  @override
  State<_EditableTextBox> createState() => _EditableTextBoxState();
}

class _EditableTextBoxState extends State<_EditableTextBox> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _focusNode = FocusNode();
  }

  @override
  void didUpdateWidget(covariant _EditableTextBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus &&
        widget.value != oldWidget.value &&
        _controller.text != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resources = FluentTheme.of(context).resources;
    return TextBox(
      controller: _controller,
      focusNode: _focusNode,
      placeholder: '输入要发送的文本',
      maxLines: 2,
      style: TextStyle(
        fontSize: 12,
        color: resources.textFillColorPrimary,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      onChanged: widget.onChanged,
    );
  }
}

class _KeyPickerOverlay extends StatefulWidget {
  final String currentKey;
  final ValueChanged<String> onSelected;
  final VoidCallback onDismiss;

  const _KeyPickerOverlay({
    required this.currentKey,
    required this.onSelected,
    required this.onDismiss,
  });

  @override
  State<_KeyPickerOverlay> createState() => _KeyPickerOverlayState();
}

class _KeyPickerOverlayState extends State<_KeyPickerOverlay> {
  final ScrollController _scrollController = ScrollController();

  static const List<(String, List<String>)> _categories = [
    ('功能键', [
      'f1', 'f2', 'f3', 'f4', 'f5', 'f6', 'f7', 'f8', 'f9', 'f10', 'f11', 'f12',
    ]),
    ('数字', ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']),
    ('字母', [
      'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm',
      'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z',
    ]),
    ('控制键', [
      'space', 'enter', 'tab', 'escape', 'backspace', 'delete', 'insert',
      'home', 'end', 'pageup', 'pagedown',
    ]),
    ('方向键', ['up', 'down', 'left', 'right']),
    ('修饰键', ['capslock', 'shift', 'ctrl', 'alt']),
    ('小键盘', [
      'num0', 'num1', 'num2', 'num3', 'num4',
      'num5', 'num6', 'num7', 'num8', 'num9',
    ]),
  ];

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    final resources = theme.resources;
    final accent = theme.accentColor;

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
            child: ColoredBox(color: resources.smokeFillColorDefault),
          ),
        ),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = math.min(300.0, constraints.maxWidth - 20);
              final height = math.min(420.0, constraints.maxHeight - 20);
              return Center(
                child: Container(
                  width: width,
                  height: height,
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: resources.surfaceStrokeColorDefault,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: theme.shadowColor.withValues(alpha: 0.35),
                        blurRadius: 20,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 34,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12, right: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '选择按键',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: resources.textFillColorPrimary,
                                    ),
                                  ),
                                ),
                                _IconButton(
                                  icon: FluentIcons.chrome_close,
                                  tooltip: '关闭',
                                  size: 24,
                                  iconSize: 11,
                                  onPressed: widget.onDismiss,
                                ),
                              ],
                            ),
                          ),
                        ),
                        Container(
                          height: 1,
                          color: resources.dividerStrokeColorDefault,
                        ),
                        Expanded(
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context)
                                .copyWith(scrollbars: false),
                            child: Scrollbar(
                              controller: _scrollController,
                              thumbVisibility: true,
                              style: _thinScrollbarStyle(context),
                              child: SingleChildScrollView(
                                controller: _scrollController,
                                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (var c = 0; c < _categories.length; c++) ...[
                                      if (c > 0) const SizedBox(height: 8),
                                      Text(
                                        _categories[c].$1,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: resources
                                              .textFillColorSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 4,
                                        runSpacing: 4,
                                        children: [
                                          for (final key
                                              in _categories[c].$2)
                                            _KeyPickerCell(
                                              label: _keyLabel(key),
                                              selected: widget.currentKey
                                                      .toLowerCase() ==
                                                  key,
                                              accent: accent,
                                              onTap: () =>
                                                  widget.onSelected(key),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _KeyPickerCell extends StatefulWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _KeyPickerCell({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_KeyPickerCell> createState() => _KeyPickerCellState();
}

class _KeyPickerCellState extends State<_KeyPickerCell> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final resources = FluentTheme.of(context).resources;
    final background = widget.selected
        ? widget.accent.withValues(alpha: 0.16)
        : _hovering
            ? resources.controlFillColorSecondary
            : resources.controlFillColorDefault;
    final borderColor = widget.selected
        ? widget.accent.withValues(alpha: 0.55)
        : resources.controlStrokeColorDefault;
    final foreground =
        widget.selected ? widget.accent : resources.textFillColorSecondary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: 36,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: borderColor),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight:
                  widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}
