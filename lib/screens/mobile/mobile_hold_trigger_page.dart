import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/hold_trigger_key.dart';
import '../../services/mobile_app_state.dart';
import 'position_picker_overlay.dart';

class MobileHoldTriggerPage extends StatelessWidget {
  const MobileHoldTriggerPage({super.key});

  static const Map<String, String> keyOptions = {
    'volume_down': '音量下',
    'volume_up': '音量上',
  };

  static String keyLabel(String raw) {
    if (keyOptions.containsKey(raw)) return keyOptions[raw]!;
    return raw.isEmpty ? '未设置' : raw;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<MobileAppState>();
    final keys = state.holdTriggerKeys;
    final isDark = state.themeMode == 'dark';
    final accent = state.accentColor;

    return Scaffold(
      appBar: AppBar(
        title: const Text('按住触发'),
        centerTitle: true,
        backgroundColor:
            isDark ? const Color(0xFF1A1A2E) : accent.withValues(alpha: 0.1),
        foregroundColor: isDark ? Colors.white : accent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          _hintCard(isDark, accent),
          const SizedBox(height: 12),
          if (keys.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(children: [
                Icon(Icons.touch_app_outlined,
                    size: 48, color: isDark ? Colors.white30 : Colors.black26),
                const SizedBox(height: 12),
                Text('暂无触发项',
                    style: TextStyle(
                        fontSize: 15,
                        color: isDark ? Colors.white38 : Colors.black38)),
              ]),
            )
          else
            ...keys.map((k) => _card(context, state, k, isDark, accent)),
          const SizedBox(height: 80),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(context, state, null, isDark, accent),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _hintCard(bool isDark, Color accent) {
    return Card(
      color: isDark ? const Color(0xFF22223A) : accent.withValues(alpha: 0.06),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Icon(Icons.info_outline, size: 18, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '按住音量键时按设定间隔连续点击指定坐标；需要开启无障碍服务。',
              style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white70 : Colors.black87),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _card(BuildContext context, MobileAppState state, HoldTriggerKey key,
      bool isDark, Color accent) {
    final actionLabel = key.action == HoldTriggerAction.touchLongPress ? '长按' : '单击';
    return Card(
      color: isDark ? const Color(0xFF22223A) : Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Switch(
              value: key.enabled,
              activeThumbColor: accent,
              onChanged: (v) => state.updateHoldTriggerKey(
                  key.id, key.copyWith(enabled: v))),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () => _edit(context, state, key, isDark, accent),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '按住${keyLabel(key.triggerKey)} → $actionLabel (${key.targetX}, ${key.targetY})',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : Colors.black87)),
                    const SizedBox(height: 2),
                    Text('间隔 ${key.intervalMs.round()}ms',
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white54 : Colors.black45)),
                  ]),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 18),
            color: Theme.of(context).colorScheme.error,
            onPressed: () => state.removeHoldTriggerKey(key.id),
          ),
        ]),
      ),
    );
  }

  Future<void> _edit(BuildContext context, MobileAppState state,
      HoldTriggerKey? existing, bool isDark, Color accent) async {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final screen = MediaQuery.of(context).size;
    var triggerKey = existing?.triggerKey ?? 'volume_down';
    if (!keyOptions.containsKey(triggerKey)) triggerKey = 'volume_down';
    var action = existing?.action == HoldTriggerAction.touchLongPress
        ? HoldTriggerAction.touchLongPress
        : HoldTriggerAction.touchTap;
    var intervalMs = existing?.intervalMs ?? 50.0;
    var targetX = existing?.targetX ?? (screen.width * dpr / 2).round();
    var targetY = existing?.targetY ?? (screen.height * dpr / 2).round();
    final xCtrl = TextEditingController(text: targetX.toString());
    final yCtrl = TextEditingController(text: targetY.toString());
    final intervalCtrl =
        TextEditingController(text: intervalMs.round().toString());

    if (!Platform.isAndroid) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('按住触发'),
          content: const Text('按住触发目前仅支持 Android。'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('知道了')),
          ],
        ),
      );
      return;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? '添加触发项' : '编辑触发项'),
          content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('触发按键',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: keyOptions.entries.map((e) {
                      final selected = triggerKey == e.key;
                      return ChoiceChip(
                        label: Text(e.value),
                        selected: selected,
                        selectedColor: accent.withValues(alpha: 0.2),
                        side: BorderSide(
                            color: selected
                                ? accent
                                : Theme.of(context).colorScheme.outline),
                        onSelected: (_) =>
                            setDialogState(() => triggerKey = e.key),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text('触发动作',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      (HoldTriggerAction.touchTap, '单击'),
                      (HoldTriggerAction.touchLongPress, '长按'),
                    ].map((opt) {
                      final selected = action == opt.$1;
                      return ChoiceChip(
                        label: Text(opt.$2),
                        selected: selected,
                        selectedColor: accent.withValues(alpha: 0.2),
                        side: BorderSide(
                            color: selected
                                ? accent
                                : Theme.of(context).colorScheme.outline),
                        onSelected: (_) =>
                            setDialogState(() => action = opt.$1),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Text('点击坐标（设备像素）',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: xCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'X', isDense: true),
                        onChanged: (v) => targetX = int.tryParse(v) ?? targetX,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: yCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Y', isDense: true),
                        onChanged: (v) => targetY = int.tryParse(v) ?? targetY,
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () async {
                        final picked = await Navigator.of(ctx).push<(int, int)>(
                          MaterialPageRoute(
                            builder: (_) => const PositionPickerOverlay(
                                title: '选择点击位置'),
                            fullscreenDialog: true,
                          ),
                        );
                        if (picked == null) return;
                        final px = (picked.$1 * dpr).round();
                        final py = (picked.$2 * dpr).round();
                        xCtrl.text = px.toString();
                        yCtrl.text = py.toString();
                        setDialogState(() {
                          targetX = px;
                          targetY = py;
                        });
                      },
                      icon: const Icon(Icons.gps_fixed, size: 16),
                      label: const Text('选点'),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  const Text('重复间隔 (ms)',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: intervalCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(hintText: '10 ~ 600000', isDense: true),
                    onChanged: (v) {
                      final val = int.tryParse(v);
                      if (val != null && val > 0) {
                        intervalMs = val.clamp(10, 600000).toDouble();
                      }
                    },
                  ),
                ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final next = (existing ?? HoldTriggerKey())
      ..triggerKey = triggerKey
      ..triggerType = HoldTriggerType.keyboard
      ..enabled = existing?.enabled ?? true
      ..action = action
      ..intervalMs = intervalMs
      ..targetX = targetX
      ..targetY = targetY;
    if (existing == null) {
      state.addHoldTriggerKey(next);
    } else {
      state.updateHoldTriggerKey(existing.id, next);
    }
  }
}
