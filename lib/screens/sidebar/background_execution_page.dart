
import 'dart:io';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/hotkey_config.dart';
import '../../services/app_state.dart';
import '../../services/screen_overlay_service.dart';
import '../../widgets/background_window_selector.dart';

class BackgroundExecutionPage extends StatefulWidget {
  const BackgroundExecutionPage({super.key});

  @override
  State<BackgroundExecutionPage> createState() => _BackgroundExecutionPageState();
}

class _BackgroundExecutionPageState extends State<BackgroundExecutionPage> {
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');
  bool _pickingCoords = false;

  @override
  void dispose() {
    ScreenOverlayService.instance.stopOverlay();
    super.dispose();
  }

  Future<void> _pickCoordinates(BuildContext context, AppState state) async {
    final config = state.clickerConfig;
    if (config.targetHwnd == 0) return;
    setState(() => _pickingCoords = true);

    final wasOnTop = state.alwaysOnTop;
    if (Platform.isWindows) {
      try {
        if (wasOnTop) await _platformChannel.invokeMethod('setAlwaysOnTop', [false]);
        await _platformChannel.invokeMethod('minimizeWindow');
      } catch (_) {}
    }
    try { await _platformChannel.invokeMethod('setForegroundWindow', [config.targetHwnd]); } catch (_) {}

    try {
      final result = await ScreenOverlayService.instance.startWindowPick(config.targetHwnd);
      if (result != null && mounted) {
        final (x, y) = result;
        state.setClickerConfig(config.copyWith(targetClientX: x, targetClientY: y));
      }
    } catch (_) {}

    if (Platform.isWindows) {
      try {
        if (wasOnTop) await _platformChannel.invokeMethod('setAlwaysOnTop', [true]);
        await _platformChannel.invokeMethod('bringToFront');
      } catch (_) {}
    }

    if (mounted) setState(() => _pickingCoords = false);
  }


  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final config = state.clickerConfig;
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;
    final accent = FluentTheme.of(context).accentColor;
    final canStart = config.backgroundExecutionEnabled && config.targetHwnd != 0;
    final parsedHotkey = HotkeyConfig.splitHotkey(state.hotkeyConfig.backgroundClick);
    final mods = parsedHotkey.mods;
    final key = parsedHotkey.key;

    return ScaffoldPage.scrollable(
      padding: const EdgeInsets.all(20),
      children: [
        Row(children: [
          Icon(FluentIcons.remote, size: 20, color: accent),
          const SizedBox(width: 10),
          const Text('后台执行', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 20),

        _sectionTitle('后台执行', isDark),
        const SizedBox(height: 8),

        _card(isDark, children: [
          _toggleRow(
            icon: FluentIcons.hide3,
            name: '后台模式',
            desc: '开启后各模块的点击和按键都发送到目标窗口',
            enabled: config.backgroundExecutionEnabled,
            onChanged: (v) => state.setClickerConfig(config.copyWith(backgroundExecutionEnabled: v)),
            isDark: isDark,
            accent: accent,
          ),
          const Divider(style: DividerThemeData(horizontalMargin: EdgeInsets.zero)),

          _labelRow('目标窗口', isDark),
          const SizedBox(height: 6),
          const BackgroundWindowSelector(label: '', showWarning: true),
          const SizedBox(height: 8),

          _labelRow('连点坐标（相对目标窗口客户区）', isDark),
          const SizedBox(height: 6),
          Row(children: [
            SizedBox(
              width: 100,
              child: TextBox(
                placeholder: 'X',
                controller: TextEditingController(text: config.targetClientX.toString()),
                onChanged: (v) {
                  final val = int.tryParse(v);
                  if (val != null) state.setClickerConfig(config.copyWith(targetClientX: val));
                },
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 100,
              child: TextBox(
                placeholder: 'Y',
                controller: TextEditingController(text: config.targetClientY.toString()),
                onChanged: (v) {
                  final val = int.tryParse(v);
                  if (val != null) state.setClickerConfig(config.copyWith(targetClientY: val));
                },
              ),
            ),
            const SizedBox(width: 10),
            Button(
              onPressed: (config.targetHwnd != 0 && !_pickingCoords) ? () => _pickCoordinates(context, state) : null,
              child: _pickingCoords
                ? const SizedBox(width: 14, height: 14, child: ProgressRing(strokeWidth: 2))
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(FluentIcons.map_pin, size: 14),
                    const SizedBox(width: 4),
                    Text('选取', style: TextStyle(fontSize: 12, color: config.targetHwnd != 0 ? null : (FluentTheme.of(context).resources.textFillColorDisabled))),
                  ]),
            ),
          ]),

          const Divider(style: DividerThemeData(horizontalMargin: EdgeInsets.zero)),

          _labelRow('触发/停止快捷键', isDark),
          const SizedBox(height: 6),
          Row(children: [
            ...HotkeyConfig.modifiers.map((mod) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Checkbox(
                checked: mods.contains(mod),
                onChanged: (v) {
                  final next = List<String>.from(mods);
                  if (v == true) {
                    if (!next.contains(mod)) next.add(mod);
                  } else {
                    next.remove(mod);
                  }
                  state.setHotkeyConfig(state.hotkeyConfig.copyWith(
                      backgroundClick: HotkeyConfig.buildHotkey(next, key)));
                },
                content: Text(mod, style: const TextStyle(fontSize: 12)),
              ),
            )),
            const SizedBox(width: 8),
            SizedBox(
              width: 100,
              child: ComboBox<String>(
                isExpanded: true,
                value: HotkeyConfig.keys.contains(key) ? key : null,
                items: HotkeyConfig.keys.map((k) => ComboBoxItem<String>(
                  value: k,
                  child: Text(k, style: const TextStyle(fontSize: 12)),
                )).toList(),
                onChanged: (v) {
                  if (v != null) {
                    state.setHotkeyConfig(state.hotkeyConfig.copyWith(
                        backgroundClick: HotkeyConfig.buildHotkey(mods, v)));
                  }
                },
              ),
            ),
          ]),

          const Divider(style: DividerThemeData(horizontalMargin: EdgeInsets.zero)),

          Row(children: [
            Expanded(
              child: FilledButton(
                onPressed: canStart ? () => state.clickService.toggle() : null,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.disabled)) return null;
                    return state.clickService.isRunning
                      ? FluentTheme.of(context).resources.systemFillColorCritical
                      : accent;
                  }),
                ),
                child: Text(
                  state.clickService.isRunning ? '停止' : '开始',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ]),
        ]),

        const SizedBox(height: 20),
      ],
    );
  }

  Widget _sectionTitle(String title, bool isDark) {
    return Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
      color: FluentTheme.of(context).resources.textFillColorPrimary));
  }

  Widget _labelRow(String label, bool isDark) {
    return Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
      color: isDark ? const Color(0xFF9090B0) : const Color(0xFF6A6A8A)));
  }

  Widget _card(bool isDark, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: FluentTheme.of(context).resources.cardBackgroundFillColorDefault,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: FluentTheme.of(context).resources.cardStrokeColorDefault),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _toggleRow({
    required IconData icon,
    required String name,
    required String desc,
    required bool enabled,
    required ValueChanged<bool> onChanged,
    required bool isDark,
    required Color accent,
  }) {
    final disabledColor = FluentTheme.of(context).resources.textFillColorDisabled;
    return Row(children: [
      Container(
        width: 32, height: 32,
        decoration: BoxDecoration(
          color: (enabled ? accent : disabledColor).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 14, color: enabled ? accent : disabledColor),
      ),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      ])),
      ToggleSwitch(checked: enabled, onChanged: onChanged),
    ]);
  }
}
