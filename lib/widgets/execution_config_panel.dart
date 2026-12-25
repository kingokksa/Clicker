import 'package:fluent_ui/fluent_ui.dart';

import '../models/execution_config.dart';
import '../models/hotkey_config.dart';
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
  final Set<String> _pendingMods = {};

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
      ],
    );
  }
}
