import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/clicker_config.dart';
import '../services/app_state.dart';

class BackgroundWindowSelector extends StatefulWidget {
  const BackgroundWindowSelector({
    super.key,
    this.label = '后台窗口',
    this.showWarning = false,
  });

  final String label;
  final bool showWarning;

  @override
  State<BackgroundWindowSelector> createState() =>
      _BackgroundWindowSelectorState();
}

class _BackgroundWindowSelectorState extends State<BackgroundWindowSelector> {
  static const _channel = MethodChannel('com.clicker.pro/platform');
  List<WindowInfo> _windows = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!Platform.isWindows) return;
    setState(() => _loading = true);
    try {
      final result = await _channel.invokeMethod('enumerateWindows');
      final list = <WindowInfo>[];
      if (result is List) {
        for (final item in result) {
          if (item is Map) {
            list.add(WindowInfo(
              hwnd: item['hwnd'] as int,
              title: (item['title'] as String?) ?? '',
              className: (item['className'] as String?) ?? '',
            ));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _windows = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows) return const SizedBox.shrink();
    final state = context.watch<AppState>();
    final hwnd = state.backgroundHwnd;
    final windows = _windows;
    final hasSelected = hwnd == 0 || windows.any((w) => w.hwnd == hwnd);
    final missing = hwnd != 0 && !_loading && windows.isNotEmpty && !hasSelected;
    final row = Row(children: [
      if (widget.label.isNotEmpty) ...[
        Text(
          widget.label,
          style: TextStyle(
            fontSize: 12,
            color: FluentTheme.of(context).resources.textFillColorSecondary,
          ),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: ComboBox<int>(
          isExpanded: true,
          value: hasSelected ? hwnd : null,
          placeholder: Text(
            state.backgroundTitle.isEmpty ? '选择后台窗口' : state.backgroundTitle,
            style: const TextStyle(fontSize: 12),
          ),
          items: [
            const ComboBoxItem<int>(
              value: 0,
              child: Text('当前屏幕', style: TextStyle(fontSize: 12)),
            ),
            ...windows.map((w) => ComboBoxItem<int>(
                  value: w.hwnd,
                  child: Text(
                    w.title.length > 40
                        ? '${w.title.substring(0, 40)}...'
                        : (w.title.isEmpty ? '窗口 ${w.hwnd}' : w.title),
                    style: const TextStyle(fontSize: 12),
                  ),
                )),
          ],
          onChanged: (v) {
            if (v == null) return;
            if (v == 0) {
              state.setBackgroundTarget(0, '');
              return;
            }
            final win = windows.firstWhere((w) => w.hwnd == v);
            state.setBackgroundTarget(v, win.title);
          },
        ),
      ),
      const SizedBox(width: 6),
      Tooltip(
        message: '刷新窗口',
        child: IconButton(
          icon: _loading
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: ProgressRing(strokeWidth: 2),
                )
              : const Icon(FluentIcons.refresh, size: 14),
          onPressed: _loading ? null : _refresh,
        ),
      ),
    ]);
    if (widget.showWarning && missing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          const SizedBox(height: 4),
          Text(
            '目标窗口已关闭',
            style: TextStyle(
              fontSize: 12,
              color: FluentTheme.of(context).resources.systemFillColorCritical,
            ),
          ),
        ],
      );
    }
    return row;
  }
}
