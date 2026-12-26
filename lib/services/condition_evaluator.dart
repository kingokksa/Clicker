import 'dart:ui' show Color;

import '../models/script_condition.dart';
import 'exclusion_region_service.dart';
import 'screen_monitor_service.dart';
import 'vision_service.dart';
import 'vision_template_store.dart';

class ConditionEvaluator {
  ConditionEvaluator();

  final ScreenMonitorService _monitor = ScreenMonitorService();
  final VisionService _vision = VisionService.instance;

  String ocrLanguage = 'zh';
  List<VisionTemplate>? _templates;

  Future<bool> evaluate(
    ScriptCondition condition,
    Map<String, String> variables,
  ) async {
    final result = await _raw(condition, variables);
    return condition.negate ? !result : result;
  }

  Future<bool> _raw(
    ScriptCondition condition,
    Map<String, String> variables,
  ) async {
    switch (condition.type) {
      case ScriptCondition.image:
        final template = await _findTemplate(condition.target);
        if (template == null) return false;
        final size = await _vision.getScreenSize();
        final result = await _vision.findImage(
          regionX: 0,
          regionY: 0,
          regionW: size?.width ?? 1920,
          regionH: size?.height ?? 1080,
          template: TemplateData(
            pixels: template.pixels,
            width: template.width,
            height: template.height,
          ),
          threshold: condition.threshold,
        );
        return result != null;
      case ScriptCondition.colorType:
        if (ExclusionRegionService.instance.hasEnabled) {
          final origin = await _vision.captureOrigin();
          if (ExclusionRegionService.instance.containsScreenPoint(
              origin.$1 + condition.x, origin.$2 + condition.y)) {
            return false;
          }
        }
        final color = await _monitor.getPixelColor(condition.x, condition.y);
        if (color == null) return false;
        return _colorDiff(color, Color(condition.color)) <= condition.tolerance;
      case ScriptCondition.ocr:
        final result = await _vision.ocrRegion(
          x: condition.x,
          y: condition.y,
          w: condition.w,
          h: condition.h,
          language: ocrLanguage,
        );
        if (result == null || !result.hasText) return false;
        return result.text.contains(condition.target);
      default:
        return _compare(
          variables[condition.target] ?? '',
          condition.op,
          condition.value,
        );
    }
  }

  bool _compare(String left, String op, String right) {
    final a = double.tryParse(left.trim());
    final b = double.tryParse(right.trim());
    if (a != null && b != null) {
      switch (op) {
        case '==':
          return a == b;
        case '!=':
          return a != b;
        case '>=':
          return a >= b;
        case '<=':
          return a <= b;
        case '>':
          return a > b;
        case '<':
          return a < b;
      }
      return false;
    }
    final compare = left.trim().compareTo(right.trim());
    switch (op) {
      case '==':
        return compare == 0;
      case '!=':
        return compare != 0;
      case '>=':
        return compare >= 0;
      case '<=':
        return compare <= 0;
      case '>':
        return compare > 0;
      case '<':
        return compare < 0;
    }
    return false;
  }

  double _colorDiff(Color a, Color b) {
    final dr = ((a.r - b.r) * 255).round().abs();
    final dg = ((a.g - b.g) * 255).round().abs();
    final db = ((a.b - b.b) * 255).round().abs();
    return (dr + dg + db) / 3.0;
  }

  Future<VisionTemplate?> _findTemplate(String name) async {
    if (name.isEmpty) return null;
    _templates ??= await VisionTemplateStore.instance.loadAll();
    var match = _match(_templates!, name);
    if (match == null) {
      _templates = await VisionTemplateStore.instance.loadAll();
      match = _match(_templates!, name);
    }
    return match;
  }

  VisionTemplate? _match(List<VisionTemplate> templates, String name) {
    for (final t in templates) {
      if (t.name == name) return t;
    }
    for (final t in templates) {
      if (t.name.contains(name)) return t;
    }
    return null;
  }

  void invalidateTemplates() {
    _templates = null;
  }
}
