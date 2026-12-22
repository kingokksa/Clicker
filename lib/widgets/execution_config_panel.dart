import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

import '../models/clicker_config.dart';
import '../models/execution_config.dart';
import '../models/hotkey_config.dart';
import '../services/plugin/plugin_manager.dart';
import 'debounced_double_box.dart';

class ExecutionConfigPanel extends StatefulWidget {
  final ExecutionConfig value;
  final ValueChanged<ExecutionConfig> onChanged;

  const ExecutionConfigPanel({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  State<ExecutionConfigPanel> createState() => _ExecutionConfigPanelState();
}

class _ExecutionConfigPanelState extends State<ExecutionConfigPanel> {
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');

  List<WindowInfo> _windows = [];
  bool _loadingWindows = false;
  final Set<String> _pendingMods = {};

  bool get _bgPluginAvailable =>
      PluginManager.instance.isEnabled('background_execution');

  @override
  void initState() {
    super.initState();
    if (_bgPluginAvailable) _refreshWindows();
  }

  Future<void> _refreshWindows() async {
    setState(() => _loadingWindows = true);
    try {
      final list = await _platformChannel.invokeMethod<List>('enumerateWindows');
      final windows = <WindowInfo>[];
      if (list != null) {
        for (final w in list) {
          final map = w as Map;
          windows.add(WindowInfo(
            hwnd: map['hwnd'] as int,
            title: map['title'] as String? ?? '',
            className: map['className'] as String? ?? '',
          ));
        }
      }
      if (!mounted) return;
      setState(() {
        _windows = windows;
        _loadingWindows = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingWindows = false);
    }
  }

  void _update(ExecutionConfig next) => widget.onChanged(next);

  void _toggleMod(String mod, bool selected) {
    if (selected) {
      _pendingMods.remove(mod);
    } else {
      _pendingMods.add(mod);
    }
    final parts = _parseHotkey();
    final mergedMods = {...parts.mods, ..._pendingMods}.toList();
    _pendingMods.clear();
    _update(widget.value.copyWith(hotkey: _buildHotkey(mergedMods, parts.key)));
  }

  ({List<String> mods, String key}) _parseHotkey() {
    final hotkey = widget.value.hotkey;
    if (hotkey == null) return (mods: <String>[], key: '');
    return HotkeyConfig.splitHotkey(hotkey);
  }

  String? _buildHotkey(List<String> mods, String key) {
    if (key.isEmpty) return null;
    return HotkeyConfig.buildHotkey(mods, key);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;
    final accent = FluentTheme.of(context).accentColor;
    final config = widget.value;
    final parts = _parseHotkey();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Text('快捷键:', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 8),
          ...HotkeyConfig.modifiers.map((mod) {
            final selected = parts.mods.contains(mod) || _pendingMods.contains(mod);
            return Padding(
              padding: const EdgeInsets.only(right: 4),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => setState(() => _toggleMod(mod, selected)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: selected ? accent.withValues(alpha: 0.2) : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: selected ? accent : accent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      mod,
                      style: TextStyle(
                        fontSize: 11,
                        color: selected ? accent : null,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(width: 4),
          DropDownButton(
            title: Text(
              parts.key.isEmpty ? '未设置' : parts.key,
              style: TextStyle(
                fontSize: 11,
                color: config.hotkey != null ? accent : null,
              ),
            ),
            items: HotkeyConfig.keys
                .map((key) => MenuFlyoutItem(
                      text: Text(key, style: const TextStyle(fontSize: 11)),
                      onPressed: () => setState(() {
                        final mergedMods = {...parts.mods, ..._pendingMods}.toList();
                        _pendingMods.clear();
                        _update(config.copyWith(
                          hotkey: _buildHotkey(mergedMods, key),
                        ));
                      }),
                    ))
                .toList(),
          ),
          if (config.hotkey != null) ...[
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => setState(() {
                _pendingMods.clear();
                _update(config.copyWith(hotkey: null));
              }),
              child: Icon(FluentIcons.clear, size: 12, color: FluentTheme.of(context).resources.systemFillColorCritical.withValues(alpha: 0.7)),
            ),
          ],
        ]),
        const SizedBox(height: 10),
        Row(children: [
          const Text('重复:', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 6),
          SizedBox(
            width: 70,
            child: TextBox(
              controller: TextEditingController(
                text: config.repeatCount == 0 ? '∞' : config.repeatCount.toString(),
              ),
              onChanged: (v) {
                final p = int.tryParse(v);
                if (p != null) _update(config.copyWith(repeatCount: p));
              },
            ),
          ),
          const Spacer(),
          const Text('速度:', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 6),
          DebouncedDoubleBox(
            value: config.safeSpeed,
            min: 0.1,
            max: 5.0,
            width: 70,
            suffix: 'x',
            onChanged: (v) => _update(config.copyWith(speed: v)),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Checkbox(
            checked: config.soundEnabled,
            onChanged: (v) => _update(config.copyWith(soundEnabled: v ?? false)),
          ),
          const SizedBox(width: 8),
          const Text('声音反馈', style: TextStyle(fontSize: 13)),
        ]),
        if (_bgPluginAvailable) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1E1E38).withValues(alpha: 0.6)
                  : const Color(0xFFE8E8F4).withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: FluentTheme.of(context).resources.cardStrokeColorDefault,
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Checkbox(
                  checked: config.backgroundMode,
                  onChanged: (v) => _update(config.copyWith(backgroundMode: v ?? false)),
                ),
                const SizedBox(width: 8),
                const Text('后台执行',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const Spacer(),
                Icon(FluentIcons.remote, size: 14, color: accent.withValues(alpha: 0.6)),
              ]),
              if (config.backgroundMode) ...[
                const SizedBox(height: 8),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: ComboBox<int>(
                      isExpanded: true,
                      placeholder: Text(
                        config.backgroundTargetWindowTitle.isEmpty
                            ? '选择目标窗口'
                            : config.backgroundTargetWindowTitle,
                        style: const TextStyle(fontSize: 12),
                      ),
                      items: _windows
                          .map((w) => ComboBoxItem<int>(
                                value: w.hwnd,
                                child: Text(
                                  w.title.length > 40
                                      ? '${w.title.substring(0, 40)}...'
                                      : w.title,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ))
                          .toList(),
                      value: _windows.any((w) => w.hwnd == config.backgroundTargetHwnd)
                          ? config.backgroundTargetHwnd
                          : null,
                      onChanged: (hwnd) {
                        if (hwnd == null) return;
                        final win = _windows.firstWhere((w) => w.hwnd == hwnd);
                        _update(config.copyWith(
                          backgroundTargetHwnd: hwnd,
                          backgroundTargetWindowTitle: win.title,
                        ));
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Button(
                    onPressed: _loadingWindows ? null : _refreshWindows,
                    child: _loadingWindows
                        ? const SizedBox(width: 14, height: 14, child: ProgressRing(strokeWidth: 2))
                        : const Icon(FluentIcons.refresh, size: 14),
                  ),
                ]),
              ],
            ]),
          ),
        ],
      ],
    );
  }
}
