import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/click_settings.dart';
import '../models/script_condition.dart';
import '../models/script_model.dart';
import 'app_logger.dart';
import 'click_service.dart';
import 'condition_evaluator.dart';
import 'exclusion_region_service.dart';
import 'hotkey_service.dart';
import 'key_alias_service.dart';
import 'local_storage.dart';
import 'platform/platform_input.dart';
import 'platform/windows_input.dart';
import 'screen_overlay_service.dart';
import 'vision_plugin.dart';
import 'vision_overlay_service.dart';
import 'vision_plugin_manager.dart';
import 'vision_service.dart';
import 'window_detect_service.dart';

/// 图像识别页专用的条件类型，通用触发器编辑器不能改写这些规则。
const Set<String> visionTriggerTypes = {
  'colorMatch',
  'colorChange',
  'colorDisappear',
  'imageMatch',
  'textMatch',
  'objectDetect',
  'elementMatch',
};

bool isVisionTrigger(String triggerType) =>
    visionTriggerTypes.contains(triggerType);

/// 一条触发规则。trigger/action 用 Map 存参数，triggerType/actionType 用字符串区分，
/// 这样外部接口、桌面界面、移动端界面写的是同一份数据。
class TriggerRule {
  String id;
  String name;
  bool enabled;
  String triggerType;
  Map<String, dynamic> trigger;
  String actionType;
  Map<String, dynamic> action;
  int intervalMs;

  TriggerRule({
    required this.id,
    required this.name,
    this.enabled = true,
    this.triggerType = 'interval',
    Map<String, dynamic>? trigger,
    this.actionType = 'run_automation',
    Map<String, dynamic>? action,
    this.intervalMs = 500,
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
        'intervalMs': intervalMs,
      };

  factory TriggerRule.fromJson(Map<String, dynamic> json) => TriggerRule(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        enabled: json['enabled'] as bool? ?? true,
        triggerType: json['triggerType'] as String? ?? 'interval',
        trigger: (json['trigger'] as Map?)?.cast<String, dynamic>() ?? {},
        actionType: json['actionType'] as String? ?? 'run_automation',
        action: (json['action'] as Map?)?.cast<String, dynamic>() ?? {},
        intervalMs: (json['intervalMs'] as num?)?.toInt() ?? 500,
      );

  String get triggerLabel => switch (triggerType) {
        'interval' => '每 ${trigger['seconds'] ?? 5}s',
        'image' || 'imageMatch' => '出现图像 ${trigger['name'] ?? ''}',
        'color' || 'colorMatch' => '颜色匹配 ${_hexLabel()}',
        'colorChange' => '颜色变化',
        'colorDisappear' => '颜色消失',
        'ocr' || 'textMatch' => '识别到文字 ${trigger['target'] ?? trigger['text'] ?? ''}',
        'objectDetect' => '出现目标 ${trigger['objectClass'] ?? '全部'}',
        'elementMatch' => '出现控件 ${trigger['elementName'] ?? trigger['elementId'] ?? ''}',
        'window' => '窗口 ${trigger['title'] ?? ''}',
        'file' => '文件存在 ${trigger['path'] ?? ''}',
        'hotkey' => '热键 ${trigger['hotkey'] ?? ''}',
        'group' => '组合条件',
        _ => triggerType,
      };

  String get actionLabel => switch (actionType) {
        'run_automation' || 'runMacro' => '运行自动化 ${action['name'] ?? action['macroId'] ?? ''}',
        'click' => '点击 ${action['x'] ?? 0},${action['y'] ?? 0}',
        'clickTargetCenter' => '点击目标中心',
        'key' || 'keyPress' => '按键 ${action['key'] ?? ''}',
        'startClicker' => '启动连点',
        'stopClicker' => '停止连点',
        'followClicker' => '目标连点',
        'http' => '请求 ${action['url'] ?? ''}',
        'log' => '日志 ${action['message'] ?? ''}',
        _ => actionType,
      };

  String _hexLabel() {
    final hex = trigger['hex'] as String?;
    if (hex != null && hex.isNotEmpty) return hex;
    final argb = (trigger['targetColor'] as num?)?.toInt();
    if (argb == null) return '';
    final rgb = argb & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }
}

/// 全应用唯一的触发引擎：定时、窗口、文件、热键、组合条件，
/// 以及图像识别页的视觉条件都走这里。
class TriggerService extends ChangeNotifier {
  TriggerService({
    required this.input,
    this.hotkeyService,
    required this.onRunAutomation,
    this.getBackgroundHwnd,
    this.isBackgroundEnabled,
    this.getClickService,
    this.getAutomations,
    this.runAutomation,
    this.isAutoClickEnabled,
  });

  final PlatformInput input;
  final HotkeyService? hotkeyService;
  final Future<void> Function(String name) onRunAutomation;
  final int Function()? getBackgroundHwnd;
  final bool Function()? isBackgroundEnabled;
  final ClickService? Function()? getClickService;
  final List<ScriptModel> Function()? getAutomations;
  final Future<void> Function(ScriptModel)? runAutomation;
  final bool Function()? isAutoClickEnabled;

  static const String storageKey = 'trigger_rules';
  static const String _legacyVisionKey = 'img_rec_triggers';
  static const String _legacyVisionBackupKey = 'img_rec_triggers_backup';

  final List<TriggerRule> rules = [];
  final ConditionEvaluator _evaluator = ConditionEvaluator();
  final VisionService _vision = VisionService.instance;

  final Map<String, VisionMatchResult> lastDetection = {};
  final Map<String, String> status = {};
  final Map<String, DateTime> lastCheck = {};
  final Map<String, int> hitCount = {};
  final Map<String, DateTime> lastHit = {};
  final Map<String, DateTime> lastFired = {};
  final Map<String, DateTime> _followMissSince = {};
  final Map<String, (int, int)> _followTarget = {};
  final Map<String, DateTime> _followStartedAt = {};
  final Set<String> _followDurationDone = {};
  final Map<String, Color> _lastColors = {};
  final Map<String, bool> _lastState = {};
  final Map<String, String> _registeredHotkeys = {};

  String? followTriggerId;

  Timer? _timer;
  bool _busy = false;
  bool _active = false;
  bool _loaded = false;

  bool get running => _active;

  void start() {
    _active = true;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
    notifyListeners();
  }

  void stop() {
    _active = false;
    _timer?.cancel();
    _timer = null;
    stopFollow();
    _followStartedAt.clear();
    _followDurationDone.clear();
    _followMissSince.clear();
    _followTarget.clear();
    ScreenOverlayService.instance.hideDetectionBoxes();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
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
    if (_loaded) return;
    _loaded = true;
    final raw = LocalStorage.instance.getString(storageKey);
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
    await _migrateLegacyVisionRules();
    await syncHotkeys();
    notifyListeners();
  }

  /// 图像识别页旧数据（img_rec_triggers）并入统一规则表。
  Future<void> _migrateLegacyVisionRules() async {
    final legacy = LocalStorage.instance.getString(_legacyVisionKey);
    if (legacy == null || legacy.isEmpty) return;
    try {
      final list = jsonDecode(legacy);
      if (list is! List) return;
      final existing = rules.map((r) => r.id).toSet();
      var added = 0;
      for (final item in list.whereType<Map>()) {
        final map = item.cast<String, dynamic>();
        final id = map['id'] as String? ?? '';
        if (id.isEmpty || existing.contains(id)) continue;
        existing.add(id);
        final tx = (map['x'] as num?)?.toInt() ?? 0;
        final ty = (map['y'] as num?)?.toInt() ?? 0;
        final tw = (map['w'] as num?)?.toInt() ?? 100;
        final th = (map['h'] as num?)?.toInt() ?? 100;
        final rawAx = (map['actionX'] as num?)?.toInt() ?? 0;
        final rawAy = (map['actionY'] as num?)?.toInt() ?? 0;
        final ax = rawAx == 0 && rawAy == 0 ? tx + tw ~/ 2 : rawAx;
        final ay = rawAx == 0 && rawAy == 0 ? ty + th ~/ 2 : rawAy;
        rules.add(TriggerRule(
          id: id,
          name: map['name'] as String? ?? '视觉触发',
          enabled: map['enabled'] as bool? ?? true,
          triggerType: map['conditionType'] as String? ?? 'colorMatch',
          trigger: {
            'x': tx,
            'y': ty,
            'w': tw,
            'h': th,
            if (map['targetColor'] != null) 'targetColor': map['targetColor'],
            'threshold': map['matchThreshold'] ?? 0.8,
            'text': map['targetText'] ?? '',
            'textMode': map['textMatchMode'] ?? 'fuzzy',
            'objectClass': map['targetObjectClass'] ?? '',
            'confidence': map['detectConfidence'] ?? 0.5,
            'elementName': map['targetElementName'] ?? '',
            'elementId': map['targetElementId'] ?? '',
            'elementType': map['targetElementType'] ?? '',
            'showTrackingBox': map['showTrackingBox'] ?? true,
            if (map['templateData'] != null) 'templateData': map['templateData'],
          },
          actionType: map['actionType'] as String? ?? 'click',
          action: {
            'x': ax,
            'y': ay,
            'key': map['actionKey'] ?? '',
            'macroId': map['macroId'] ?? '',
            if (map['clickSettings'] != null) 'clickSettings': map['clickSettings'],
            'deadzonePx': map['followDeadzonePx'] ?? 8,
            'toleranceMs': map['followToleranceMs'] ?? 800,
          },
          intervalMs: (map['intervalMs'] as num?)?.toInt() ?? 500,
        ));
        added++;
      }
      if (added > 0) await persist();
      await LocalStorage.instance.setString(_legacyVisionBackupKey, legacy);
      await LocalStorage.instance.remove(_legacyVisionKey);
      if (added > 0) {
        AppLogger.instance.log('TriggerService', '迁移视觉触发 $added 条');
      }
    } catch (_) {}
  }

  Future<void> persist() async {
    await LocalStorage.instance.setString(
        storageKey, jsonEncode(rules.map((r) => r.toJson()).toList()));
  }

  Future<void> save() async {
    await persist();
    await syncHotkeys();
    notifyListeners();
  }

  Future<void> add(TriggerRule rule) async {
    rules.add(rule);
    await save();
  }

  Future<void> update(String id, TriggerRule rule) async {
    final index = rules.indexWhere((r) => r.id == id);
    if (index < 0) {
      await add(rule);
      return;
    }
    rules[index] = rule;
    await save();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final rule = rules.where((r) => r.id == id).firstOrNull;
    if (rule == null || rule.enabled == enabled) return;
    rule.enabled = enabled;
    if (!enabled) {
      if (followTriggerId == id) stopFollow(id);
      _followDurationDone.remove(id);
      _followStartedAt.remove(id);
      _followMissSince.remove(id);
      _followTarget.remove(id);
    }
    await save();
  }

  Future<void> setInterval(String id, int ms) async {
    final rule = rules.where((r) => r.id == id).firstOrNull;
    if (rule == null) return;
    rule.intervalMs = ms.clamp(100, 60000);
    await save();
  }

  /// 界面整表保存：用传进来的规则替换现有列表，保留仍在的运行时状态。
  Future<void> replaceAll(List<TriggerRule> next) async {
    rules
      ..clear()
      ..addAll(next);
    final ids = rules.map((r) => r.id).toSet();
    lastDetection.removeWhere((id, _) => !ids.contains(id));
    status.removeWhere((id, _) => !ids.contains(id));
    lastCheck.removeWhere((id, _) => !ids.contains(id));
    hitCount.removeWhere((id, _) => !ids.contains(id));
    lastHit.removeWhere((id, _) => !ids.contains(id));
    lastFired.removeWhere((id, _) => !ids.contains(id));
    _lastColors.removeWhere((id, _) => !ids.contains(id));
    _lastState.removeWhere((id, _) => !ids.contains(id));
    if (followTriggerId != null && !ids.contains(followTriggerId)) {
      stopFollow();
    }
    _followStartedAt.removeWhere((id, _) => !ids.contains(id));
    _followDurationDone.removeWhere((id) => !ids.contains(id));
    _followMissSince.removeWhere((id, _) => !ids.contains(id));
    _followTarget.removeWhere((id, _) => !ids.contains(id));
    await save();
  }

  Future<void> remove(String id) async {
    if (followTriggerId == id) stopFollow(id);
    _followStartedAt.remove(id);
    _followDurationDone.remove(id);
    _followMissSince.remove(id);
    _followTarget.remove(id);
    rules.removeWhere((r) => r.id == id);
    lastDetection.remove(id);
    status.remove(id);
    lastCheck.remove(id);
    hitCount.remove(id);
    lastHit.remove(id);
    lastFired.remove(id);
    _lastColors.remove(id);
    _lastState.remove(id);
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

  int _effectiveInterval(TriggerRule rule) {
    final base = rule.intervalMs < 100 ? 100 : rule.intervalMs;
    final expensive = rule.triggerType == 'imageMatch' ||
        rule.triggerType == 'image' ||
        rule.triggerType == 'textMatch' ||
        rule.triggerType == 'ocr' ||
        rule.triggerType == 'objectDetect' ||
        rule.triggerType == 'elementMatch';
    return expensive && base < 1000 ? 1000 : base;
  }

  Future<void> _tick() async {
    if (!_active || _busy) return;
    _busy = true;
    var changed = false;
    try {
      final now = DateTime.now();
      for (final rule in List.of(rules)) {
        if (!rule.enabled) {
          if (followTriggerId == rule.id) {
            stopFollow(rule.id);
            changed = true;
          }
          _followDurationDone.remove(rule.id);
          _followStartedAt.remove(rule.id);
          _followMissSince.remove(rule.id);
          _followTarget.remove(rule.id);
          continue;
        }
        if (rule.triggerType == 'hotkey') continue;
        if (rule.triggerType == 'interval') {
          final seconds = (rule.trigger['seconds'] as num?)?.toInt() ?? 5;
          final last = lastFired[rule.id];
          if (last == null) {
            lastFired[rule.id] = now;
            continue;
          }
          if (now.difference(last).inSeconds >= seconds) {
            lastFired[rule.id] = now;
            await _fire(rule);
            changed = true;
          }
          continue;
        }
        final last = lastCheck[rule.id];
        if (last != null &&
            now.difference(last).inMilliseconds < _effectiveInterval(rule)) {
          continue;
        }
        lastCheck[rule.id] = now;

        final result = await _evaluate(rule);
        if (status[rule.id] != result.$2) {
          status[rule.id] = result.$2;
          changed = true;
        }
        final met = result.$1;
        final prev = _lastState[rule.id] ?? false;
        _lastState[rule.id] = met;
        if (met) {
          lastFired[rule.id] = now;
          hitCount[rule.id] = (hitCount[rule.id] ?? 0) + 1;
          lastHit[rule.id] = now;
          changed = true;
        }
        if (rule.actionType == 'followClicker') {
          if (met) {
            await _runFollow(rule);
          } else {
            _handleFollowMiss(rule);
          }
        } else if (met && !prev) {
          await _fire(rule);
        }
      }
    } finally {
      _busy = false;
      if (changed) notifyListeners();
    }
  }

  Future<(bool, String)> _evaluate(TriggerRule rule) async {
    try {
      if (rule.triggerType == 'group') {
        final raw = rule.trigger['conditions'];
        if (raw is! List || raw.isEmpty) return (false, '没有子条件');
        final logic = (rule.trigger['logic'] as String? ?? 'and').toLowerCase();
        final results = <bool>[];
        for (final item in raw) {
          if (item is! Map) continue;
          final map = item.cast<String, dynamic>();
          final negate = map['negate'] == true;
          final value = await _evalCondition(
              map['type'] as String? ?? '', map, rule.id);
          results.add(negate ? !value.$1 : value.$1);
        }
        if (results.isEmpty) return (false, '没有子条件');
        final met =
            logic == 'or' ? results.any((e) => e) : results.every((e) => e);
        return (met, met ? '组合条件满足' : '组合条件未满足');
      }
      return await _evalCondition(rule.triggerType, rule.trigger, rule.id);
    } catch (e) {
      return (false, '异常: $e');
    }
  }

  Future<bool> _excludedPoint(int x, int y) async {
    if (!ExclusionRegionService.instance.hasEnabled) return false;
    final origin = await _vision.captureOrigin();
    return ExclusionRegionService.instance
        .containsScreenPoint(origin.$1 + x, origin.$2 + y);
  }

  Future<(bool, String)> _evalCondition(
      String type, Map<String, dynamic> t, String ruleId) async {
    try {
      switch (type) {
        case 'image':
          final name = (t['name'] as String? ?? '').trim();
          if (name.isEmpty) return (false, '未设置模板');
          final met = await _evaluator.evaluate(
            ScriptCondition(
              type: ScriptCondition.image,
              target: name,
              threshold: (t['threshold'] as num?)?.toDouble() ?? 0.8,
            ),
            const {},
          );
          return (met, met ? '匹配成功' : '未找到匹配');
        case 'color':
          final color = _parseColor(t['hex'] as String? ?? '');
          if (color == null) return (false, '颜色格式错误');
          final x = (t['x'] as num?)?.toInt() ?? 0;
          final y = (t['y'] as num?)?.toInt() ?? 0;
          if (await _excludedPoint(x, y)) return (false, '已排除');
          final pixel = await _vision.getPixelColor(x, y);
          if (pixel == null) return (false, '取色失败');
          final met = _colorDiff(pixel, Color(color)) <=
              ((t['tolerance'] as num?)?.toInt() ?? 40);
          return (met, met ? '颜色匹配' : '颜色不匹配');
        case 'ocr':
          final target = (t['target'] as String? ?? '').trim();
          if (target.isEmpty) return (false, '未设置目标文字');
          final result = await _vision.ocrRegion(
            x: (t['x'] as num?)?.toInt() ?? 0,
            y: (t['y'] as num?)?.toInt() ?? 0,
            w: (t['w'] as num?)?.toInt() ?? 0,
            h: (t['h'] as num?)?.toInt() ?? 0,
            language: 'zh-Hans-CN',
          );
          if (result == null) return (false, 'OCR 不可用');
          if (!result.hasText) return (false, '未识别到文字');
          final met = result.text.contains(target);
          return (met, met ? '匹配成功: "${result.text}"' : '不匹配: "${result.text}"');
        case 'textMatch':
          final target = (t['text'] as String? ?? t['target'] as String? ?? '').trim();
          if (target.isEmpty) return (false, '未设置目标文字');
          final result = await _vision.ocrRegion(
            x: (t['x'] as num?)?.toInt() ?? 0,
            y: (t['y'] as num?)?.toInt() ?? 0,
            w: (t['w'] as num?)?.toInt() ?? 100,
            h: (t['h'] as num?)?.toInt() ?? 100,
            language: 'zh-Hans-CN',
          );
          if (result == null) return (false, 'OCR 不可用');
          if (result.hasError && !result.hasText) {
            return (false, 'OCR错误: ${result.error}');
          }
          if (!result.hasText) return (false, '未识别到文字');
          final mode = (t['textMode'] as String? ?? 'fuzzy').toLowerCase();
          final met = _matchText(result.text, target, mode);
          if (met) {
            lastDetection[ruleId] = VisionMatchResult(
              x: 0,
              y: 0,
              width: (t['w'] as num?)?.toInt() ?? 100,
              height: (t['h'] as num?)?.toInt() ?? 100,
              score: 1.0,
            );
          }
          return (
            met,
            met ? '匹配成功: "${result.text}"' : '不匹配: "${result.text}"'
          );
        case 'window':
          if (!Platform.isWindows) return (false, '仅 Windows 支持');
          final title = (t['title'] as String? ?? '').trim();
          if (title.isEmpty) return (false, '未设置窗口标题');
          final current =
              await WindowDetectService().getForegroundWindowTitle();
          final met = current.toLowerCase().contains(title.toLowerCase());
          return (met, met ? '窗口匹配: $current' : '当前窗口: $current');
        case 'file':
          final path = (t['path'] as String? ?? '').trim();
          if (path.isEmpty) return (false, '未设置文件路径');
          final met = File(path).existsSync();
          return (met, met ? '文件存在' : '文件不存在');
        case 'colorMatch':
        case 'colorChange':
        case 'colorDisappear':
          final x = (t['x'] as num?)?.toInt() ?? 0;
          final y = (t['y'] as num?)?.toInt() ?? 0;
          final w = (t['w'] as num?)?.toInt() ?? 100;
          final h = (t['h'] as num?)?.toInt() ?? 100;
          if (await _excludedPoint(x + w ~/ 2, y + h ~/ 2)) {
            return (false, '已排除');
          }
          final pixel = await _vision.getPixelColor(x + w ~/ 2, y + h ~/ 2);
          if (pixel == null) return (false, '取色失败');
          final target = _colorOf(t['targetColor']);
          if (type == 'colorMatch') {
            if (target != null) {
              final met = _colorDiff(pixel, target) < 40;
              return (met, met ? '颜色匹配' : '颜色不匹配');
            }
            final last = _lastColors[ruleId];
            if (last == null) {
              _lastColors[ruleId] = pixel;
              return (false, '等待颜色变化');
            }
            final met = _colorDiff(pixel, last) > 30;
            if (met) _lastColors[ruleId] = pixel;
            return (met, met ? '颜色变化' : '颜色未变');
          }
          if (type == 'colorChange') {
            final last = _lastColors[ruleId];
            if (last == null) {
              _lastColors[ruleId] = pixel;
              return (false, '等待颜色变化');
            }
            final met = _colorDiff(pixel, last) > 30;
            if (met) _lastColors[ruleId] = pixel;
            return (met, met ? '颜色变化' : '颜色未变');
          }
          if (target != null) {
            final met = _colorDiff(pixel, target) > 60;
            return (met, met ? '颜色已消失' : '颜色仍在');
          }
          final last = _lastColors[ruleId];
          var met = false;
          if (last != null) {
            final b = pixel.r * 0.299 + pixel.g * 0.587 + pixel.b * 0.114;
            final lb = last.r * 0.299 + last.g * 0.587 + last.b * 0.114;
            met = (b - lb).abs() > 0.3;
          }
          _lastColors[ruleId] = pixel;
          return (met, met ? '亮度变化' : '亮度稳定');
        case 'imageMatch':
          final template = _templateOf(t['templateData']);
          if (template == null) return (false, '未设置模板');
          final x = (t['x'] as num?)?.toInt() ?? 0;
          final y = (t['y'] as num?)?.toInt() ?? 0;
          final w = (t['w'] as num?)?.toInt() ?? 100;
          final h = (t['h'] as num?)?.toInt() ?? 100;
          final result = await _vision.findImage(
            regionX: x,
            regionY: y,
            regionW: w,
            regionH: h,
            template: template,
            threshold: (t['threshold'] as num?)?.toDouble() ?? 0.8,
            showOverlay: t['showTrackingBox'] != false,
          );
          final best = _vision.lastBestScore;
          if (result == null) {
            return (
              false,
              best != null ? '未找到匹配 (最高 ${best.toStringAsFixed(2)})' : '未找到匹配'
            );
          }
          lastDetection[ruleId] = VisionMatchResult(
            x: result.x - x,
            y: result.y - y,
            width: result.width,
            height: result.height,
            score: result.score,
          );
          return (true, '匹配成功 score=${result.score.toStringAsFixed(2)}');
        case 'objectDetect':
          final manager = VisionPluginManager.instance;
          final detector =
              manager.getPluginForCapability(VisionCapability.objectDetect);
          if (detector == null) {
            return (false, '无检测插件(需安装ONNX Runtime+模型)');
          }
          if (!detector.isAvailable) {
            final ok = await manager.ensureInitialized(detector.info.id);
            if (!ok || !detector.isAvailable) {
              return (false, '检测插件不可用: ${detector.info.name}');
            }
          }
          final x = (t['x'] as num?)?.toInt() ?? 0;
          final y = (t['y'] as num?)?.toInt() ?? 0;
          final w = (t['w'] as num?)?.toInt() ?? 100;
          final h = (t['h'] as num?)?.toInt() ?? 100;
          final rawDetections = await detector.detectObjects(
            regionX: x,
            regionY: y,
            regionW: w,
            regionH: h,
            targetLabel: (t['objectClass'] as String? ?? '').isNotEmpty
                ? t['objectClass'] as String
                : null,
            confidence: (t['confidence'] as num?)?.toDouble() ?? 0.5,
          );
          var detections = rawDetections;
          if (ExclusionRegionService.instance.hasEnabled) {
            final origin = await _vision.captureOrigin();
            detections = rawDetections
                .where((d) => !ExclusionRegionService.instance.containsScreenPoint(
                    origin.$1 + x + d.x + d.width ~/ 2,
                    origin.$2 + y + d.y + d.height ~/ 2))
                .toList();
          }
          if (detections.isEmpty) {
            if (t['showTrackingBox'] == true) {
              ScreenOverlayService.instance.hideDetectionBoxes();
            }
            return (false, '未检测到目标');
          }
          lastDetection[ruleId] = detections.first;
          if (t['showTrackingBox'] == true) {
            await _showOverlayBoxes(detections
                .map((d) => {
                      'x': x + d.x,
                      'y': y + d.y,
                      'w': d.width,
                      'h': d.height,
                      'confidence': d.score,
                      'class_name': d.label ?? '',
                    })
                .toList());
          }
          return (true, '检测到${detections.length}个目标');
        case 'elementMatch':
          final name = (t['elementName'] as String? ?? '').trim();
          final id = (t['elementId'] as String? ?? '').trim();
          final controlType = (t['elementType'] as String? ?? '').trim();
          if (name.isEmpty && id.isEmpty && controlType.isEmpty) {
            return (false, '未设置控件条件');
          }
          final element = await _vision.findElement(
            name: name.isEmpty ? null : name,
            automationId: id.isEmpty ? null : id,
            controlType: controlType.isEmpty ? null : controlType,
          );
          if (element == null) {
            if (t['showTrackingBox'] == true) {
              ScreenOverlayService.instance.hideDetectionBoxes();
            }
            return (false, '未找到控件');
          }
          final label =
              element.name.isNotEmpty ? element.name : element.controlType;
          lastDetection[ruleId] = VisionMatchResult(
            x: element.x - ((t['x'] as num?)?.toInt() ?? 0),
            y: element.y - ((t['y'] as num?)?.toInt() ?? 0),
            width: element.width,
            height: element.height,
            score: 1.0,
            label: label,
          );
          if (t['showTrackingBox'] == true) {
            await _showOverlayBoxes([
              {
                'x': element.x,
                'y': element.y,
                'w': element.width,
                'h': element.height,
                'confidence': 1.0,
                'class_name': label,
              }
            ]);
          }
          return (true, '找到控件: $label');
        default:
          return (false, '未知条件类型: $type');
      }
    } catch (e) {
      return (false, '异常: $e');
    }
  }

  TemplateData? _templateOf(dynamic raw) {
    if (raw is! Map) return null;
    try {
      return TemplateData(
        width: (raw['width'] as num).toInt(),
        height: (raw['height'] as num).toInt(),
        pixels: base64Decode(raw['pixels'] as String),
      );
    } catch (_) {
      return null;
    }
  }

  Color? _colorOf(dynamic raw) {
    final argb = (raw as num?)?.toInt();
    if (argb == null) return null;
    return Color(argb);
  }

  double _colorDiff(Color a, Color b) {
    final dr = ((a.r - b.r) * 255).round().abs();
    final dg = ((a.g - b.g) * 255).round().abs();
    final db = ((a.b - b.b) * 255).round().abs();
    return (dr + dg + db) / 3.0;
  }

  static String _normalizeText(String text) {
    return text
        .replaceAll(RegExp(r'[\s\u3000]+'), '')
        .replaceAll(RegExp(r'[^\w\u4e00-\u9fff\u3040-\u309f\u30a0-\u30ff]+'), '')
        .toLowerCase();
  }

  bool _matchText(String ocrText, String target, String mode) {
    switch (mode) {
      case 'contains':
        return ocrText.contains(target);
      case 'notcontains':
        return !ocrText.contains(target);
      case 'equals':
        return ocrText.trim() == target.trim();
      case 'regex':
        try {
          return RegExp(target).hasMatch(ocrText);
        } catch (_) {
          return false;
        }
      default:
        final normOcr = _normalizeText(ocrText);
        final normTarget = _normalizeText(target);
        if (normTarget.isEmpty) return false;
        return normOcr.contains(normTarget);
    }
  }

  Future<void> _showOverlayBoxes(List<Map<String, dynamic>> boxes) async {
    if (!VisionOverlayService.instance.enabled) return;
    final origin = await _vision.captureOrigin();
    if (origin.$1 != 0 || origin.$2 != 0) {
      for (final box in boxes) {
        box['x'] = ((box['x'] as num?)?.toInt() ?? 0) + origin.$1;
        box['y'] = ((box['y'] as num?)?.toInt() ?? 0) + origin.$2;
      }
    }
    await ScreenOverlayService.instance.showDetectionBoxes(boxes);
  }

  int? _parseColor(String hex) {
    var value = hex.trim();
    if (value.startsWith('#')) value = value.substring(1);
    if (value.length == 6) value = 'FF$value';
    return int.tryParse(value, radix: 16);
  }

  bool get _useBackground {
    final hwnd = getBackgroundHwnd?.call() ?? 0;
    return Platform.isWindows &&
        hwnd != 0 &&
        (isBackgroundEnabled?.call() ?? true);
  }

  Future<void> _clickPoint(int x, int y, {String button = 'left'}) async {
    if (_useBackground) {
      final hwnd = getBackgroundHwnd?.call() ?? 0;
      final btn = button == 'right' ? 1 : (button == 'middle' ? 2 : 0);
      await input.invokeMethod('backgroundClick', [hwnd, x, y, btn, 0]);
      return;
    }
    final point = await _vision.captureToScreenPoint(x, y);
    await input.mouseClick(x: point.$1, y: point.$2, button: button);
  }

  Future<void> _pressKey(String spec) async {
    final resolved = KeyAliasService.instance.resolve(spec);
    if (KeyAliasService.isMouseKey(resolved)) {
      final button = KeyAliasService.mouseButtonOf(resolved);
      if (button == 'scrollUp' || button == 'scrollDown') {
        await input.mouseScroll(dy: button == 'scrollUp' ? 1 : -1);
        return;
      }
      await input.mouseClick(x: -1, y: -1, button: button);
      return;
    }
    final win = input;
    if (_useBackground && win is WindowsInput) {
      final hwnd = getBackgroundHwnd?.call() ?? 0;
      final sent = await win.backgroundKeyAt(hwnd, resolved, true);
      await win.backgroundKeyAt(hwnd, resolved, false);
      if (sent) return;
    }
    await input.keyPress(resolved);
    await input.keyRelease(resolved);
  }

  Future<void> _runFollow(TriggerRule rule) async {
    if (_followDurationDone.contains(rule.id)) return;
    _followMissSince.remove(rule.id);
    final durationSeconds = (rule.action['durationSeconds'] as num?)?.toInt() ?? 0;
    final startedAt = _followStartedAt.putIfAbsent(rule.id, DateTime.now);
    if (durationSeconds > 0 &&
        DateTime.now().difference(startedAt) >= Duration(seconds: durationSeconds)) {
      _followDurationDone.add(rule.id);
      stopFollow(rule.id);
      return;
    }
    final det = lastDetection[rule.id];
    final x = (rule.trigger['x'] as num?)?.toInt() ?? 0;
    final y = (rule.trigger['y'] as num?)?.toInt() ?? 0;
    final w = (rule.trigger['w'] as num?)?.toInt() ?? 100;
    final h = (rule.trigger['h'] as num?)?.toInt() ?? 100;
    final cx = det != null ? x + det.centerX : x + w ~/ 2;
    final cy = det != null ? y + det.centerY : y + h ~/ 2;
    final service = getClickService?.call();
    if (service == null) return;
    final deadzone = (rule.action['deadzonePx'] as num?)?.toInt() ?? 8;
    final prev = _followTarget[rule.id];
    if (followTriggerId == rule.id && prev != null) {
      final moved = (cx - prev.$1).abs() + (cy - prev.$2).abs();
      if (moved < deadzone) return;
    }
    _followTarget[rule.id] = (cx, cy);
    followTriggerId = rule.id;
    final settings = rule.action['clickSettings'] is Map
        ? ClickSettings.fromJson(
            Map<String, dynamic>.from(rule.action['clickSettings'] as Map))
        : ClickSettings();
    service.setFollowTarget(cx, cy, settings);
    if (!service.isRunning) await service.start();
    status[rule.id] = service.isRunning
        ? '连点中 ($cx, $cy) ${settings.intervalMs}ms'
        : '连点未启动';
  }

  void _handleFollowMiss(TriggerRule rule) {
    if (followTriggerId != rule.id) {
      _followDurationDone.remove(rule.id);
      return;
    }
    final tolerance = (rule.action['toleranceMs'] as num?)?.toInt() ?? 800;
    final since = _followMissSince.putIfAbsent(rule.id, DateTime.now);
    final missed = DateTime.now().difference(since).inMilliseconds;
    if (missed < tolerance) {
      status[rule.id] = '暂时未找到目标 (${missed}ms)';
      return;
    }
    stopFollow(rule.id);
  }

  void stopFollow([String? id]) {
    final owner = followTriggerId;
    if (owner == null) return;
    if (id != null && owner != id) return;
    followTriggerId = null;
    _followTarget.remove(owner);
    _followMissSince.remove(owner);
    _followStartedAt.remove(owner);
    getClickService?.call()?.stop();
    status[owner] = '已停止连点';
  }

  Future<void> _fire(TriggerRule rule) async {
    final a = rule.action;
    AppLogger.instance.log('TriggerService', '触发 ${rule.name}');
    try {
      switch (rule.actionType) {
        case 'run_automation':
          final name = (a['name'] as String? ?? '').trim();
          if (name.isNotEmpty) {
            await onRunAutomation(name);
            break;
          }
          final id = (a['macroId'] as String? ?? '').trim();
          if (id.isNotEmpty) await _runAutomationById(id);
          break;
        case 'runMacro':
          final id = (a['macroId'] as String? ?? a['id'] as String? ?? '').trim();
          if (id.isNotEmpty) {
            await _runAutomationById(id);
          } else {
            final name = (a['name'] as String? ?? '').trim();
            if (name.isNotEmpty) await onRunAutomation(name);
          }
          break;
        case 'click':
          final x = (a['x'] as num?)?.toInt() ?? 0;
          final y = (a['y'] as num?)?.toInt() ?? 0;
          await _clickPoint(x, y, button: a['button'] as String? ?? 'left');
          break;
        case 'clickTargetCenter':
          final det = lastDetection[rule.id];
          final x = (rule.trigger['x'] as num?)?.toInt() ?? 0;
          final y = (rule.trigger['y'] as num?)?.toInt() ?? 0;
          final w = (rule.trigger['w'] as num?)?.toInt() ?? 100;
          final h = (rule.trigger['h'] as num?)?.toInt() ?? 100;
          final cx = det != null ? x + det.centerX : x + w ~/ 2;
          final cy = det != null ? y + det.centerY : y + h ~/ 2;
          await _clickPoint(cx, cy);
          break;
        case 'key':
        case 'keyPress':
          final key = (a['key'] as String? ?? '').trim();
          if (key.isNotEmpty) await _pressKey(key);
          break;
        case 'startClicker':
          final service = getClickService?.call();
          if (service != null && !service.isRunning) {
            if (!(isAutoClickEnabled?.call() ?? true)) {
              status[rule.id] = '自动连点未启用';
            } else {
              final durationSeconds = (a['durationSeconds'] as num?)?.toInt() ?? 0;
              await service.start(
                durationOverride: durationSeconds > 0
                    ? Duration(seconds: durationSeconds)
                    : null,
              );
              status[rule.id] = service.isRunning ? '连点中' : '连点未启动';
            }
          }
          break;
        case 'stopClicker':
          getClickService?.call()?.stop();
          break;
        case 'followClicker':
          await _runFollow(rule);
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
      notifyListeners();
    } catch (e) {
      AppLogger.instance.log('TriggerService', '执行失败: $e');
    }
  }

  Future<void> _runAutomationById(String id) async {
    final automations = getAutomations?.call() ?? const <ScriptModel>[];
    final automation = automations.where((a) => a.id == id).firstOrNull;
    if (automation != null) await runAutomation?.call(automation);
  }
}
