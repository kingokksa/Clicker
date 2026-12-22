
import 'dart:async';
import 'dart:ui' as ui;
import 'package:fluent_ui/fluent_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import '../services/app_state.dart';
import '../models/clicker_config.dart';

const _kCollapsedW = 280;
const _kCollapsedH = 95;
const _kExpandedW = 280;
const _kExpandedH = 170;
const _kEdgeHideThreshold = 6;
const _kEdgePeekSize = 4;

class FloatingWindow extends StatefulWidget {
  final VoidCallback onSwitchToMain;
  const FloatingWindow({super.key, required this.onSwitchToMain});

  @override
  State<FloatingWindow> createState() => _FloatingWindowState();
}

class _FloatingWindowState extends State<FloatingWindow> with WindowListener, SingleTickerProviderStateMixin {
  late AnimationController _animCtrl;
  bool _expanded = false;

  bool _isEdgeHidden = false;
  Edge? _hiddenEdge;
  Offset _lastPosition = Offset.zero;
  Timer? _edgeHideTimer;
  Timer? _edgeShowTimer;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _animCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
    _animCtrl.addStatusListener(_onAnimStatus);
  }

  @override
  void dispose() {
    _edgeHideTimer?.cancel();
    _edgeShowTimer?.cancel();
    _animCtrl.removeStatusListener(_onAnimStatus);
    windowManager.removeListener(this);
    _animCtrl.dispose();
    super.dispose();
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      windowManager.setSize(Size(_kCollapsedW.toDouble(), _kCollapsedH.toDouble()));
    }
  }

  @override
  void onWindowMove() async {
    final pos = await windowManager.getPosition();
    _lastPosition = pos;
    _checkEdgeHide(pos);
  }

  @override
  void onWindowClose() => windowManager.hide();

  void _toggleExpanded() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) {
        windowManager.setSize(Size(_kExpandedW.toDouble(), _kExpandedH.toDouble())).then((_) {
          _animCtrl.forward();
        });
      } else {
        _animCtrl.reverse();
      }
    });
  }


  Future<void> _checkEdgeHide(Offset pos) async {
    if (_isDragging || _isEdgeHidden) return;
    final screen = await windowManager.getSize();
    final display = ui.PlatformDispatcher.instance.displays.firstOrNull;
    if (display == null) return;
    final screenWidth = display.size.width / display.devicePixelRatio;
    final winW = screen.width;

    Edge? nearEdge;
    if (pos.dx <= _kEdgeHideThreshold) {
      nearEdge = Edge.left;
    } else if (pos.dx + winW >= screenWidth - _kEdgeHideThreshold) nearEdge = Edge.right;
    else if (pos.dy <= _kEdgeHideThreshold) nearEdge = Edge.top;

    if (nearEdge != null) {
      _edgeHideTimer?.cancel();
      _edgeHideTimer = Timer(const Duration(milliseconds: 800), () {
        _hideToEdge(nearEdge!);
      });
    } else {
      _edgeHideTimer?.cancel();
    }
  }

  Future<void> _hideToEdge(Edge edge) async {
    final pos = await windowManager.getPosition();
    final size = await windowManager.getSize();
    _hiddenEdge = edge;
    _isEdgeHidden = true;

    final display = ui.PlatformDispatcher.instance.displays.firstOrNull;
    final sw = display != null ? display.size.width / display.devicePixelRatio : 1920.0;

    Offset newPos;
    switch (edge) {
      case Edge.left:
        newPos = Offset(-size.width + _kEdgePeekSize, pos.dy);
        break;
      case Edge.right:
        newPos = Offset(sw - _kEdgePeekSize, pos.dy);
        break;
      case Edge.top:
        newPos = Offset(pos.dx, -size.height + _kEdgePeekSize);
        break;
    }
    await windowManager.setPosition(newPos);
    if (mounted) setState(() {});
  }

  Future<void> _showFromEdge() async {
    if (!_isEdgeHidden || _hiddenEdge == null) return;
    _edgeShowTimer?.cancel();
    final size = await windowManager.getSize();
    final display = ui.PlatformDispatcher.instance.displays.firstOrNull;
    final sw = display != null ? display.size.width / display.devicePixelRatio : 1920.0;

    Offset newPos;
    switch (_hiddenEdge!) {
      case Edge.left:
        newPos = Offset(0, _lastPosition.dy);
        break;
      case Edge.right:
        newPos = Offset(sw - size.width, _lastPosition.dy);
        break;
      case Edge.top:
        newPos = Offset(_lastPosition.dx, 0);
        break;
    }
    await windowManager.setPosition(newPos);
    _isEdgeHidden = false;
    _hiddenEdge = null;
    if (mounted) setState(() {});
  }

  void _onDragStart() {
    _isDragging = true;
    _edgeHideTimer?.cancel();
    if (_isEdgeHidden) _showFromEdge();
    windowManager.startDragging();
  }

  void _onDragEnd() {
    _isDragging = false;
  }

  void _scheduleEdgeHideCheck() {
    if (_isEdgeHidden) return;
    _edgeHideTimer?.cancel();
    _edgeHideTimer = Timer(const Duration(milliseconds: 600), () async {
      if (_isEdgeHidden || _isDragging || !mounted) return;
      final pos = await windowManager.getPosition();
      final size = await windowManager.getSize();
      final display = ui.PlatformDispatcher.instance.displays.firstOrNull;
      if (display == null) return;
      final sw = display.size.width / display.devicePixelRatio;

      Edge? nearEdge;
      if (pos.dx <= _kEdgeHideThreshold) {
        nearEdge = Edge.left;
      } else if (pos.dx + size.width >= sw - _kEdgeHideThreshold) nearEdge = Edge.right;
      else if (pos.dy <= _kEdgeHideThreshold) nearEdge = Edge.top;

      if (nearEdge != null) {
        _hideToEdge(nearEdge);
      }
    });
  }


  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;
    final config = state.clickerConfig;
    final isRunning = state.isClickerRunning;
    final accent = state.accentColor;

    final bgColor = FluentTheme.of(context).resources.solidBackgroundFillColorBase;
    final surfaceColor = FluentTheme.of(context).resources.cardBackgroundFillColorDefault;
    final borderColor = FluentTheme.of(context).resources.cardStrokeColorDefault;
    final textPrimary = FluentTheme.of(context).resources.textFillColorPrimary;
    final textSecondary = FluentTheme.of(context).resources.textFillColorSecondary;
    final textMuted = FluentTheme.of(context).resources.textFillColorTertiary;

    return MouseRegion(
      onEnter: (_) {
        if (_isEdgeHidden) _showFromEdge();
      },
      onExit: (_) {
        _scheduleEdgeHideCheck();
      },
      child: ExcludeSemantics(
        child: Container(
        width: _kExpandedW.toDouble(),
        decoration: BoxDecoration(
          color: bgColor.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 24, offset: const Offset(0, 6)),
            BoxShadow(color: accent.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 2)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onPanStart: (_) => _onDragStart(),
                onPanEnd: (_) => _onDragEnd(),
                onDoubleTap: _toggleExpanded,
                child: Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: surfaceColor.withValues(alpha: 0.96),
                    border: Border(bottom: BorderSide(color: borderColor, width: 0.5)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 6, height: 6,
                        decoration: BoxDecoration(
                          color: isRunning ? FluentTheme.of(context).resources.systemFillColorSuccess : accent,
                          shape: BoxShape.circle,
                          boxShadow: isRunning ? [
                            BoxShadow(color: FluentTheme.of(context).resources.systemFillColorSuccess.withValues(alpha: 0.5), blurRadius: 4)
                          ] : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('Clicker', style: TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: textPrimary,
                        fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
                      )),
                      if (isRunning) ...[
                        const SizedBox(width: 4),
                        ValueListenableBuilder<int>(
                          valueListenable: state.clickCountNotifier,
                          builder: (_, count, __) => Text('$count', style: TextStyle(
                            fontSize: 9, fontWeight: FontWeight.w600, color: accent,
                            fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
                          )),
                        ),
                      ],
                      const Spacer(),
                      _titleBtn(
                        icon: _expanded ? FluentIcons.chevron_up : FluentIcons.chevron_down,
                        isDark: isDark, textMuted: textMuted,
                        onPressed: _toggleExpanded,
                      ),
                      const SizedBox(width: 2),
                      _titleBtn(
                        icon: state.floatingAlwaysOnTop ? FluentIcons.pinned_fill : FluentIcons.pinned,
                        isDark: isDark, textMuted: textMuted, active: state.floatingAlwaysOnTop,
                        onPressed: () {
                          final v = !state.floatingAlwaysOnTop;
                          state.setFloatingAlwaysOnTop(v);
                          windowManager.setAlwaysOnTop(v);
                        },
                      ),
                      const SizedBox(width: 2),
                      _titleBtn(
                        icon: FluentIcons.back_to_window,
                        isDark: isDark, textMuted: textMuted,
                        onPressed: widget.onSwitchToMain,
                      ),
                      const SizedBox(width: 2),
                      _titleBtn(
                        icon: FluentIcons.chrome_close,
                        isDark: isDark, textMuted: textMuted,
                        onPressed: () => windowManager.hide(),
                      ),
                    ],
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 88, height: 28,
                          child: FilledButton(
                            style: ButtonStyle(
                              backgroundColor: WidgetStateProperty.resolveWith((_) =>
                                isRunning ? FluentTheme.of(context).resources.systemFillColorCritical : accent),
                              shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
                              padding: WidgetStateProperty.all(EdgeInsets.zero),
                            ),
                            onPressed: state.toggleClicker,
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(isRunning ? FluentIcons.stop : FluentIcons.play, size: 11, color: Colors.white),
                              const SizedBox(width: 4),
                              Text(isRunning ? '停止' : '开始', style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white,
                                fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
                              )),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 28, height: 28,
                          child: FilledButton(
                            style: ButtonStyle(
                              backgroundColor: WidgetStateProperty.all(FluentTheme.of(context).resources.systemFillColorCaution.withValues(alpha: 0.15)),
                              shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
                              padding: WidgetStateProperty.all(EdgeInsets.zero),
                            ),
                            onPressed: () {
                              state.stopClicker();
                              AppState.broadcastEmergencyStop();
                            },
                            child: Icon(FluentIcons.warning, size: 12, color: FluentTheme.of(context).resources.systemFillColorCaution),
                          ),
                        ),
                        const Spacer(),
                        _chip('鼠', config.clickMode == ClickMode.mouse, () {
                          state.setClickerConfig(config.copyWith(clickMode: ClickMode.mouse));
                        }, isDark, accent),
                        const SizedBox(width: 3),
                        _chip('键', config.clickMode == ClickMode.keyboard, () {
                          state.setClickerConfig(config.copyWith(clickMode: ClickMode.keyboard));
                        }, isDark, accent),
                      ],
                    ),

                    const SizedBox(height: 4),

                    Row(
                      children: [
                        Text('间隔', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary,
                          fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 56,
                          child: _IntervalBox(
                            value: config.intervalMs.round(),
                            textColor: textPrimary,
                            borderColor: borderColor,
                            fillColor: isDark ? const Color(0xFF1E1E36) : const Color(0xFFFAFAFF),
                            accent: accent,
                            onChanged: (v) => state.setClickerConfig(config.copyWith(intervalMs: v.toDouble())),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text('ms', style: TextStyle(fontSize: 9, color: textSecondary,
                          fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                        const Spacer(),
                      ],
                    ),

                    SizeTransition(
                      sizeFactor: _animCtrl,
                      alignment: Alignment.topCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Container(height: 0.5, color: borderColor),
                          ),

                          if (config.clickMode == ClickMode.mouse) ...[
                            Row(
                              children: [
                                Text('按钮', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary,
                                  fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                                const SizedBox(width: 4),
                                _chip('左', config.mouseButton == MouseButton.left, () {
                                  state.setClickerConfig(config.copyWith(mouseButton: MouseButton.left));
                                }, isDark, accent),
                                const SizedBox(width: 3),
                                _chip('右', config.mouseButton == MouseButton.right, () {
                                  state.setClickerConfig(config.copyWith(mouseButton: MouseButton.right));
                                }, isDark, accent),
                                const SizedBox(width: 3),
                                _chip('中', config.mouseButton == MouseButton.middle, () {
                                  state.setClickerConfig(config.copyWith(mouseButton: MouseButton.middle));
                                }, isDark, accent),
                                const SizedBox(width: 3),
                                _chip('↑', config.mouseButton == MouseButton.scrollUp, () {
                                  state.setClickerConfig(config.copyWith(mouseButton: MouseButton.scrollUp));
                                }, isDark, accent),
                                const SizedBox(width: 3),
                                _chip('↓', config.mouseButton == MouseButton.scrollDown, () {
                                  state.setClickerConfig(config.copyWith(mouseButton: MouseButton.scrollDown));
                                }, isDark, accent),
                                const Spacer(),
                                Text('类型', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary,
                                  fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                                const SizedBox(width: 4),
                                _chip('单', config.clickType == ClickType.single, () {
                                  state.setClickerConfig(config.copyWith(clickType: ClickType.single));
                                }, isDark, accent),
                                const SizedBox(width: 3),
                                _chip('双', config.clickType == ClickType.double, () {
                                  state.setClickerConfig(config.copyWith(clickType: ClickType.double));
                                }, isDark, accent),
                              ],
                            ),
                          ],

                          if (config.clickMode == ClickMode.keyboard) ...[
                            Row(
                              children: [
                                Text('按键', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary,
                                  fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                                const SizedBox(width: 4),
                                _keySelector(config, state, isDark, accent, textPrimary),
                                const Spacer(),
                                Text('模式', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary,
                                  fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                                const SizedBox(width: 4),
                                _chip('重复', config.keyActionMode == KeyActionMode.repeat, () {
                                  state.setClickerConfig(config.copyWith(keyActionMode: KeyActionMode.repeat));
                                }, isDark, accent),
                                const SizedBox(width: 3),
                                _chip('按住', config.keyActionMode == KeyActionMode.hold, () {
                                  state.setClickerConfig(config.copyWith(keyActionMode: KeyActionMode.hold));
                                }, isDark, accent),
                              ],
                            ),
                          ],

                          const SizedBox(height: 4),

                          Row(
                            children: [
                              Text('重复', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary,
                                fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI')),
                              const SizedBox(width: 4),
                              _chip('无限', config.repeatMode == ClickRepeatMode.infinite, () {
                                state.setClickerConfig(config.copyWith(repeatMode: ClickRepeatMode.infinite));
                              }, isDark, accent),
                              const SizedBox(width: 3),
                              _chip('次数', config.repeatMode == ClickRepeatMode.count, () {
                                state.setClickerConfig(config.copyWith(repeatMode: ClickRepeatMode.count));
                              }, isDark, accent),
                              const SizedBox(width: 3),
                              _chip('时长', config.repeatMode == ClickRepeatMode.duration, () {
                                state.setClickerConfig(config.copyWith(repeatMode: ClickRepeatMode.duration));
                              }, isDark, accent),
                              if (config.repeatMode == ClickRepeatMode.count) ...[
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: 48, height: 22,
                                  child: TextBox(
                                    controller: TextEditingController(text: config.repeatCount.toString())
                                      ..selection = TextSelection.collapsed(offset: config.repeatCount.toString().length),
                                    style: TextStyle(fontSize: 10, color: textPrimary),
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                    onChanged: (v) {
                                      final n = int.tryParse(v);
                                      if (n != null && n > 0) state.setClickerConfig(config.copyWith(repeatCount: n));
                                    },
                                  ),
                                ),
                              ],
                              if (config.repeatMode == ClickRepeatMode.duration) ...[
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: 48, height: 22,
                                  child: TextBox(
                                    controller: TextEditingController(text: config.durationSeconds.toString())
                                      ..selection = TextSelection.collapsed(offset: config.durationSeconds.toString().length),
                                    style: TextStyle(fontSize: 10, color: textPrimary),
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                    onChanged: (v) {
                                      final n = int.tryParse(v);
                                      if (n != null && n > 0) state.setClickerConfig(config.copyWith(durationSeconds: n));
                                    },
                                  ),
                                ),
                                Text('s', style: TextStyle(fontSize: 10, color: textMuted)),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

  Widget _titleBtn({required IconData icon, required bool isDark, required Color textMuted, bool active = false, required VoidCallback onPressed}) {
    return GestureDetector(
      onTap: onPressed,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 22, height: 22,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: active ? (FluentTheme.of(context).resources.controlFillColorSecondary) : Colors.transparent,
          ),
          child: Icon(icon, size: 9,
            color: active ? FluentTheme.of(context).accentColor : textMuted),
        ),
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap, bool isDark, Color accent) {
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: active ? accent.withValues(alpha: 0.15) : (FluentTheme.of(context).resources.controlFillColorDefault),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? accent : (FluentTheme.of(context).resources.controlStrokeColorDefault),
              width: active ? 1.2 : 0.8,
            ),
          ),
          child: Text(label, style: TextStyle(
            fontSize: 10, fontWeight: active ? FontWeight.w700 : FontWeight.normal,
            color: active ? accent : (FluentTheme.of(context).resources.textFillColorSecondary),
            fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
          )),
        ),
      ),
    );
  }

  Widget _keySelector(ClickerConfig config, AppState state, bool isDark, Color accent, Color textPrimary) {
    return GestureDetector(
      onTap: () => _showKeyPicker(config, state, isDark, accent),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: FluentTheme.of(context).resources.controlFillColorDefault,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: FluentTheme.of(context).resources.controlStrokeColorDefault),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(config.keyToRepeat.toUpperCase(), style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.w700, color: accent,
              fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI',
            )),
            const SizedBox(width: 2),
            Icon(FluentIcons.chevron_down, size: 8, color: FluentTheme.of(context).resources.textFillColorTertiary),
          ],
        ),
      ),
    );
  }

  void _showKeyPicker(ClickerConfig config, AppState state, bool isDark, Color accent) {
    final overlay = Overlay.of(context);
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _KeyPickerOverlay(
        isDark: isDark,
        accent: accent,
        currentKey: config.keyToRepeat,
        onSelected: (key) {
          state.setClickerConfig(config.copyWith(keyToRepeat: key));
          entry.remove();
        },
        onDismiss: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }
}

enum Edge { left, right, top }

class _IntervalBox extends StatefulWidget {
  final int value;
  final Color textColor;
  final Color borderColor;
  final Color fillColor;
  final Color accent;
  final ValueChanged<int> onChanged;

  const _IntervalBox({
    required this.value,
    required this.textColor,
    required this.borderColor,
    required this.fillColor,
    required this.accent,
    required this.onChanged,
  });

  @override
  State<_IntervalBox> createState() => _IntervalBoxState();
}

class _IntervalBoxState extends State<_IntervalBox> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value.toString());
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _IntervalBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focusNode.hasFocus && widget.value != oldWidget.value) {
      _controller.text = widget.value.toString();
    }
  }

  void _commit() {
    final parsed = int.tryParse(_controller.text.trim()) ?? widget.value;
    final clamped = parsed.clamp(1, 600000);
    _controller.text = clamped.toString();
    if (clamped != widget.value) widget.onChanged(clamped);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _focusNode.requestFocus(),
      child: Container(
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: widget.fillColor,
          border: Border.all(color: widget.borderColor, width: 0.8),
          borderRadius: BorderRadius.circular(4),
        ),
        child: EditableText(
          controller: _controller,
          focusNode: _focusNode,
          style: TextStyle(fontSize: 10, color: widget.textColor,
            fontFamily: 'Segoe UI Variable, Segoe UI, Microsoft YaHei UI'),
          textAlign: TextAlign.center,
          cursorColor: widget.accent,
          backgroundCursorColor: widget.borderColor,
          onSubmitted: (_) => _commit(),
        ),
      ),
    );
  }
}

class _KeyPickerOverlay extends StatefulWidget {
  final bool isDark;
  final Color accent;
  final String currentKey;
  final ValueChanged<String> onSelected;
  final VoidCallback onDismiss;

  static const _keys = [
    'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12',
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
    'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm',
    'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z',
    'space', 'enter', 'tab', 'escape', 'backspace', 'delete',
    'insert', 'home', 'end', 'pageup', 'pagedown',
    'up', 'down', 'left', 'right',
    'capslock', 'shift', 'ctrl', 'alt',
    'num0', 'num1', 'num2', 'num3', 'num4', 'num5', 'num6', 'num7', 'num8', 'num9',
  ];

  const _KeyPickerOverlay({
    required this.isDark,
    required this.accent,
    required this.currentKey,
    required this.onSelected,
    required this.onDismiss,
  });

  @override
  State<_KeyPickerOverlay> createState() => _KeyPickerOverlayState();
}

class _KeyPickerOverlayState extends State<_KeyPickerOverlay> {
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _label(String k) {
    const labels = {
      'space': 'SPC', 'enter': 'ENT', 'tab': 'TAB', 'escape': 'ESC',
      'backspace': 'BKS', 'delete': 'DEL', 'insert': 'INS', 'home': 'HM',
      'end': 'END', 'pageup': 'PGU', 'pagedown': 'PGD',
      'up': '↑', 'down': '↓', 'left': '←', 'right': '→',
      'capslock': 'CAP', 'shift': 'SHF', 'ctrl': 'CTR', 'alt': 'ALT',
    };
    return labels[k] ?? k.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = widget.isDark ? const Color(0xFF252544) : const Color(0xFFF5F5FF);
    final borderColor = widget.isDark ? const Color(0xFF3A3A5A) : const Color(0xFFE0E0EE);
    final textPrimary = widget.isDark ? const Color(0xFFD0D0F0) : const Color(0xFF4A4A70);
    final sectionColor = widget.isDark ? const Color(0xFF8080A0) : const Color(0xFF8A8AA0);

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: widget.onDismiss,
            child: Container(color: Colors.black.withValues(alpha: 0.2)),
          ),
        ),
        Center(
          child: Container(
            width: 300,
            constraints: const BoxConstraints(maxHeight: 320),
            padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 16)],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Row(children: [
                    Text('选择按键', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textPrimary)),
                    const Spacer(),
                    GestureDetector(onTap: widget.onDismiss, child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Container(
                        width: 20, height: 20,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: widget.isDark ? const Color(0xFF3A3A5A) : const Color(0xFFE0E0EE),
                        ),
                        child: Icon(FluentIcons.chrome_close, size: 10, color: sectionColor),
                      ),
                    )),
                  ]),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: Scrollbar(
                    controller: _scrollCtrl,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.only(right: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('功能键', style: TextStyle(fontSize: 9, color: sectionColor)),
                          const SizedBox(height: 3),
                          Wrap(spacing: 3, runSpacing: 3, children: _KeyPickerOverlay._keys.sublist(0, 12).map((k) => _keyBtn(k)).toList()),
                          const SizedBox(height: 6),
                          Text('数字', style: TextStyle(fontSize: 9, color: sectionColor)),
                          const SizedBox(height: 3),
                          Wrap(spacing: 3, runSpacing: 3, children: _KeyPickerOverlay._keys.sublist(12, 22).map((k) => _keyBtn(k)).toList()),
                          const SizedBox(height: 6),
                          Text('字母', style: TextStyle(fontSize: 9, color: sectionColor)),
                          const SizedBox(height: 3),
                          Wrap(spacing: 3, runSpacing: 3, children: _KeyPickerOverlay._keys.sublist(22, 48).map((k) => _keyBtn(k)).toList()),
                          const SizedBox(height: 6),
                          Text('特殊', style: TextStyle(fontSize: 9, color: sectionColor)),
                          const SizedBox(height: 3),
                          Wrap(spacing: 3, runSpacing: 3, children: _KeyPickerOverlay._keys.sublist(48).map((k) => _keyBtn(k)).toList()),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _keyBtn(String k) {
    final active = k == widget.currentKey;
    final borderColor = widget.isDark ? const Color(0xFF3A3A5A) : const Color(0xFFE0E0EE);
    return GestureDetector(
      onTap: () => widget.onSelected(k),
      child: Container(
        width: 28, height: 24,
        decoration: BoxDecoration(
          color: active ? widget.accent.withValues(alpha: 0.2) : (widget.isDark ? const Color(0xFF1E1E36) : const Color(0xFFFAFAFF)),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: active ? widget.accent : borderColor, width: active ? 1.2 : 0.8),
        ),
        child: Center(child: Text(_label(k), style: TextStyle(
          fontSize: 8, fontWeight: active ? FontWeight.w700 : FontWeight.normal,
          color: active ? widget.accent : (widget.isDark ? const Color(0xFFD0D0F0) : const Color(0xFF4A4A70)),
        ))),
      ),
    );
  }
}
