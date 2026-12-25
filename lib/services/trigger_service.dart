import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/script_condition.dart';
import 'app_logger.dart';
import 'condition_evaluator.dart';
import 'hotkey_service.dart';
import 'local_storage.dart';
import 'platform/platform_input.dart';
import 'platform/windows_input.dart';
import 'vision_service.dart';
import 'window_detect_service.dart';

class TriggerRule {
  String id;
  String name;
  bool enabled;
  String triggerType;
  Map<String, dynamic> trigger;
  String actionType;
  Map<String, dynamic> action;

  TriggerRule({
    required this.id,
    required this.name,
    this.enabled = true,
    this.triggerType = 'interval',
    Map<String, dynamic>? trigger,
    this.actionType = 'run_automation',
    Map<String, dynamic>? action,
  })  : trigger = trigger ?? <String, dynamic>{},
        action = action ?? <String, dynamic>{};

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'enabled': enabled,
        'triggerType': triggerType,
        'trigger': trigger,
        'actionType': actionType,
        'action': action,
      };

  factory TriggerRule.fromJson(Map<String, dynamic> json) => TriggerRule(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        enabled: json['enabled'] as bool? ?? true,
        triggerType: json['triggerType'] as String? ?? 'interval',
        trigger: (json['trigger'] as Map?)?.cast<String, dynamic>() ?? {},
        actionType: json['actionType'] as String? ?? 'run_automation',
        action: (json['action'] as Map?)?.cast<String, dynamic>() ?? {},
      );

  String get triggerLabel => switch (triggerType) {
        'interval' => '定时 ${trigger['seconds'] ?? 5}s',
        'image' => '出现图像 ${trigger['name'] ?? ''}',
        'color' => '颜色匹配 ${trigger['hex'] ?? ''}',
        'ocr' => '识别到文字 ${trigger['target'] ?? ''}',
        'window' => '窗口 ${trigger['title'] ?? ''}',
        'file' => '文件存在 ${trigger['path'] ?? ''}',
        'hotkey' => '热键 ${trigger['hotkey'] ?? ''}',
        'group' => '组合条件',
        _ => triggerType,
      };

  String get actionLabel => switch (actionType) {
        'run_automation' => '运行自动化 ${action['name'] ?? ''}',
        'click' => '点击 ${action['x'] ?? 0},${action['y'] ?? 0}',
        'key' => '按键 ${action['key'] ?? ''}',
        'http' => '请求 ${action['url'] ?? ''}',
        'log' => '日志 ${action['message'] ?? ''}',
        _ => actionType,
      };
}

class TriggerService extends ChangeNotifier {
  TriggerService({
    required this.input,
    this.hotkeyService,
    required this.onRunAutomation,
    this.getBackgroundHwnd,
    this.isBackgroundEnabled,
  });

  final PlatformInput input;
  final HotkeyService? hotkeyService;
  final Future<void> Function(String name) onRunAutomation;
  final int Function()? getBackgroundHwnd;
  final bool Function()? isBackgroundEnabled;

  final List<TriggerRule> rules = [];
  final ConditionEvaluator _evaluator = ConditionEvaluator();
  final Map<String, bool> _lastState = {};
  final Map<String, DateTime> _lastFired = {};
  final Map<String, String> _registeredHotkeys = {};
  Timer? _timer;
  bool _busy = false;
  bool _active = false;

  void start() {
    _active = true;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void stop() {
    _active = false;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> clearHotkeys() async {
    final hotkeys = hotkeyService;
    if (hotkeys == null || !Platform.isWindows) return;
    for (final slot in _registeredHotkeys.keys.toList()) {
      await hotkeys.unregisterDynamicHotkey(slot);
    }
    _registeredHotkeys.clear();
  }

  Future<void> load() async {
    final raw = LocalStorage.instance.getString('trigger_rules');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          rules
            ..clear()
            ..addAll(decoded
                .whereType<Map>()
                .map((e) => TriggerRule.fromJson(e.cast<String, dynamic>())));
        }
      } catch (_) {}
    }
    await syncHotkeys();
    notifyListeners();
  }

  Future<void> save() async {
    await LocalStorage.instance.setString(
        'trigger_rules', jsonEncode(rules.map((r) => r.toJson()).toList()));
    await syncHotkeys();
    notifyListeners();
  }

  Future<void> add(TriggerRule rule) async {
    rules.add(rule);
    await save();
  }

  Future<void> remove(String id) async {
    rules.removeWhere((r) => r.id == id);
    _lastState.remove(id);
    _lastFired.remove(id);
    await save();
  }

  Future<void> syncHotkeys() async {
    final hotkeys = hotkeyService;
    if (hotkeys == null || !Platform.isWindows) return;
    if (!_active) {
      await clearHotkeys();
      return;
    }
    final wanted = <String, String>{};
    for (final r in rules) {
      if (!r.enabled || r.triggerType != 'hotkey') continue;
      final key = (r.trigger['hotkey'] as String? ?? '').trim();
      if (key.isEmpty) continue;
      wanted['trigger:${r.id}'] = key;
    }
    for (final slot in _registeredHotkeys.keys.toList()) {
      if (!wanted.containsKey(slot)) {
        await hotkeys.unregisterDynamicHotkey(slot);
        _registeredHotkeys.remove(slot);
      }
    }
    for (final entry in wanted.entries) {
      if (_registeredHotkeys[entry.key] == entry.value) continue;
      final id = entry.key.substring('trigger:'.length);
      await hotkeys.registerDynamicHotkey(entry.key, entry.value, () {
        for (final r in rules) {
          if (r.id == id) _fire(r);
        }
      });
      _registeredHotkeys[entry.key] = entry.value;
    }
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      final now = DateTime.now();
      for (final rule in List.of(rules)) {
        if (!rule.enabled || rule.triggerType == 'hotkey') continue;
        if (rule.triggerType == 'interval') {
          final seconds = (rule.trigger['seconds'] as num?)?.toInt() ?? 5;
          final last = _lastFired[rule.id];
          if (last == null) {
            _lastFired[rule.id] = now;
            continue;
          }
          if (now.difference(last).inSeconds >= seconds) {
            _lastFired[rule.id] = now;
            await _fire(rule);
          }
          continue;
        }
        final state = await _evaluate(rule);
        final prev = _lastState[rule.id] ?? false;
        _lastState[rule.id] = state;
        if (state && !prev) {
          await _fire(rule);
        }
      }
    } finally {
      _busy = false;
    }
  }

  Future<bool> _evaluate(TriggerRule rule) async {
    try {
      if (rule.triggerType == 'group') {
        final raw = rule.trigger['conditions'];
        if (raw is! List || raw.isEmpty) return false;
        final logic = (rule.trigger['logic'] as String? ?? 'and').toLowerCase();
        final results = <bool>[];
        for (final item in raw) {
          if (item is! Map) continue;
          final map = item.cast<String, dynamic>();
          final type = map['type'] as String? ?? '';
          final negate = map['negate'] == true;
          final value = await _evalCondition(type, map);
          results.add(negate ? !value : value);
        }
        if (results.isEmpty) return false;
        return logic == 'or' ? results.any((e) => e) : results.every((e) => e);
      }
      return await _evalCondition(rule.triggerType, rule.trigger);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _evalCondition(String type, Map<String, dynamic> t) async {
    try {
      switch (type) {
        case 'image':
          final name = (t['name'] as String? ?? '').trim();
          if (name.isEmpty) return false;
          return await _evaluator.evaluate(
            ScriptCondition(
              type: ScriptCondition.image,
              target: name,
              threshold: (t['threshold'] as num?)?.toDouble() ?? 0.8,
            ),
            const {},
          );
        case 'color':
          final color = _parseColor(t['hex'] as String? ?? '');
          if (color == null) return false;
          return await _evaluator.evaluate(
            ScriptCondition(
              type: ScriptCondition.colorType,
              x: (t['x'] as num?)?.toInt() ?? 0,
              y: (t['y'] as num?)?.toInt() ?? 0,
              color: color,
              tolerance: (t['tolerance'] as num?)?.toInt() ?? 40,
            ),
            const {},
          );
        case 'ocr':
          final target = (t['target'] as String? ?? '').trim();
          if (target.isEmpty) return false;
          return await _evaluator.evaluate(
            ScriptCondition(
              type: ScriptCondition.ocr,
              x: (t['x'] as num?)?.toInt() ?? 0,
              y: (t['y'] as num?)?.toInt() ?? 0,
              w: (t['w'] as num?)?.toInt() ?? 0,
              h: (t['h'] as num?)?.toInt() ?? 0,
              target: target,
            ),
            const {},
          );
        case 'window':
          if (!Platform.isWindows) return false;
          final title = (t['title'] as String? ?? '').trim();
          if (title.isEmpty) return false;
          final current = await WindowDetectService().getForegroundWindowTitle();
          return current.toLowerCase().contains(title.toLowerCase());
        case 'file':
          final path = (t['path'] as String? ?? '').trim();
          if (path.isEmpty) return false;
          return File(path).existsSync();
        default:
          return false;
      }
    } catch (_) {
      return false;
    }
  }

  int? _parseColor(String hex) {
    var value = hex.trim();
    if (value.startsWith('#')) value = value.substring(1);
    if (value.length == 6) value = 'FF$value';
    return int.tryParse(value, radix: 16);
  }

  Future<void> _fire(TriggerRule rule) async {
    final a = rule.action;
    AppLogger.instance.log('TriggerService', '触发 ${rule.name}');
    try {
      switch (rule.actionType) {
        case 'run_automation':
          final name = (a['name'] as String? ?? '').trim();
          if (name.isNotEmpty) await onRunAutomation(name);
          break;
        case 'click':
          final cx = (a['x'] as num?)?.toInt() ?? 0;
          final cy = (a['y'] as num?)?.toInt() ?? 0;
          final button = a['button'] as String? ?? 'left';
          final hwnd = getBackgroundHwnd?.call() ?? 0;
          final useBg = Platform.isWindows &&
              hwnd != 0 &&
              (isBackgroundEnabled?.call() ?? true);
          if (useBg) {
            final btn = button == 'right' ? 1 : (button == 'middle' ? 2 : 0);
            await input.invokeMethod(
                'backgroundClick', [hwnd, cx, cy, btn, 0]);
          } else {
            final p = await VisionService.instance
                .captureToScreenPoint(cx, cy);
            await input.mouseClick(x: p.$1, y: p.$2, button: button);
          }
          break;
        case 'key':
          final key = (a['key'] as String? ?? '').trim();
          if (key.isNotEmpty) {
            final hwnd = getBackgroundHwnd?.call() ?? 0;
            final useBg = Platform.isWindows &&
                hwnd != 0 &&
                (isBackgroundEnabled?.call() ?? true);
            var sent = false;
            final win = input;
            if (useBg && win is WindowsInput) {
              sent = await win.backgroundKeyAt(hwnd, key, true);
              await win.backgroundKeyAt(hwnd, key, false);
            }
            if (!sent) {
              await input.keyPress(key);
              await input.keyRelease(key);
            }
          }
          break;
        case 'http':
          final url = (a['url'] as String? ?? '').trim();
          if (url.isNotEmpty) {
            final method = (a['method'] as String? ?? 'GET').toUpperCase();
            if (method == 'POST') {
              await http.post(Uri.parse(url)).timeout(const Duration(seconds: 10));
            } else {
              await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
            }
          }
          break;
        case 'log':
          AppLogger.instance.log(
              'TriggerService', (a['message'] as String? ?? '').trim());
          break;
      }
    } catch (e) {
      AppLogger.instance.log('TriggerService', '执行失败: $e');
    }
  }
}
