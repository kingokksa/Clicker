import 'dart:convert';

import '../models/macro_model.dart';
import 'automation_compiler.dart';
import 'script_engine.dart';

const _ahkKeys = {
  'enter': 'Enter',
  'tab': 'Tab',
  'escape': 'Escape',
  'backspace': 'Backspace',
  'space': 'Space',
  'delete': 'Delete',
  'insert': 'Insert',
  'home': 'Home',
  'end': 'End',
  'pageup': 'PgUp',
  'pagedown': 'PgDn',
  'up': 'Up',
  'down': 'Down',
  'left': 'Left',
  'right': 'Right',
  'shift': 'Shift',
  'ctrl': 'Ctrl',
  'alt': 'Alt',
  'win': 'LWin',
  'f1': 'F1',
  'f2': 'F2',
  'f3': 'F3',
  'f4': 'F4',
  'f5': 'F5',
  'f6': 'F6',
  'f7': 'F7',
  'f8': 'F8',
  'f9': 'F9',
  'f10': 'F10',
  'f11': 'F11',
  'f12': 'F12',
};

String _ahkButton(String button) {
  switch (button) {
    case 'right':
      return 'Right';
    case 'middle':
      return 'Middle';
    default:
      return 'Left';
  }
}

String toAhk(ScriptModel automation) {
  final buffer = StringBuffer();
  buffer.writeln('#NoEnv');
  buffer.writeln('#SingleInstance Force');
  buffer.writeln('SetWorkingDir %A_ScriptDir%');
  buffer.writeln();
  buffer.writeln('; ${automation.name}');
  buffer.writeln('; Exported from Clicker');
  buffer.writeln();
  _writeAhk(automation.commands, buffer, 0);
  buffer.writeln();
  buffer.writeln('ExitApp');
  return buffer.toString();
}

void _writeAhk(List<ScriptCommand> commands, StringBuffer buffer, int depth) {
  final pad = '  ' * depth;
  for (final command in commands) {
    final params = command.params;
    switch (command.action) {
      case 'click':
        final button = _ahkButton('${params['button'] ?? 'left'}');
        final hold = params['holdMs'] ?? 0;
        final x = params['x'] ?? 0;
        final y = params['y'] ?? 0;
        buffer.writeln('${pad}Click, $button, $x, $y');
        if (params['doubleClick'] == true) {
          buffer.writeln('${pad}Click, $button, $x, $y');
        }
        if (hold is int && hold > 0) buffer.writeln('${pad}Sleep, $hold');
        break;
      case 'mousedown':
        final button = _ahkButton('${params['button'] ?? 'left'}');
        buffer.writeln(
            '${pad}Click, $button D, ${params['x'] ?? 0}, ${params['y'] ?? 0}');
        break;
      case 'mouseup':
        final button = _ahkButton('${params['button'] ?? 'left'}');
        buffer.writeln(
            '${pad}Click, $button U, ${params['x'] ?? 0}, ${params['y'] ?? 0}');
        break;
      case 'move':
        buffer.writeln(
            '${pad}MouseMove, ${params['x'] ?? 0}, ${params['y'] ?? 0}, 0');
        break;
      case 'moveby':
        buffer.writeln(
            '${pad}MouseMove, ${params['dx'] ?? 0}, ${params['dy'] ?? 0}, 0, R');
        break;
      case 'drag':
      case 'swipe':
        buffer.writeln(
            '${pad}Click, Left D, ${params['x'] ?? 0}, ${params['y'] ?? 0}');
        buffer.writeln('${pad}Sleep, ${params['durationMs'] ?? 300}');
        buffer.writeln(
            '${pad}Click, Left U, ${params['endX'] ?? 0}, ${params['endY'] ?? 0}');
        break;
      case 'longpress':
        buffer.writeln(
            '${pad}Click, Left D, ${params['x'] ?? 0}, ${params['y'] ?? 0}');
        buffer.writeln('${pad}Sleep, ${params['durationMs'] ?? 1000}');
        buffer.writeln(
            '${pad}Click, Left U, ${params['x'] ?? 0}, ${params['y'] ?? 0}');
        break;
      case 'scroll':
        final dx = params['dx'] ?? 0;
        final dy = params['dy'] ?? 0;
        if (dy is num && dy > 0) {
          buffer.writeln('${pad}Click, WheelDown, ${dy.abs().round()}');
        } else if (dy is num && dy < 0) {
          buffer.writeln('${pad}Click, WheelUp, ${dy.abs().round()}');
        }
        if (dx is num && dx > 0) {
          buffer.writeln('${pad}Click, WheelRight, ${dx.abs().round()}');
        } else if (dx is num && dx < 0) {
          buffer.writeln('${pad}Click, WheelLeft, ${dx.abs().round()}');
        }
        break;
      case 'key':
        final key = '${params['key'] ?? ''}';
        if (key.isNotEmpty) {
          buffer.writeln('${pad}Send, {${_ahkKeys[key.toLowerCase()] ?? key}}');
        }
        break;
      case 'keydown':
        final key = '${params['key'] ?? ''}';
        if (key.isNotEmpty) {
          buffer.writeln('${pad}Send, {${_ahkKeys[key.toLowerCase()] ?? key} down}');
        }
        break;
      case 'keyup':
        final key = '${params['key'] ?? ''}';
        if (key.isNotEmpty) {
          buffer.writeln('${pad}Send, {${_ahkKeys[key.toLowerCase()] ?? key} up}');
        }
        break;
      case 'type':
        final text = '${params['text'] ?? ''}';
        if (text.isNotEmpty) {
          buffer.writeln('${pad}Send, {Raw}${text.replaceAll(',', '{,}')}');
        }
        break;
      case 'delay':
        buffer.writeln('${pad}Sleep, ${params['ms'] ?? 0}');
        break;
      case 'repeat_block':
        buffer.writeln('${pad}Loop, ${params['count'] ?? 1} {');
        _writeAhk(_commandsOf(params['body']), buffer, depth + 1);
        buffer.writeln('$pad}');
        break;
      case 'if_block':
        buffer.writeln('$pad; if ${_conditionText(params)}');
        _writeAhk(_commandsOf(params['body']), buffer, depth + 1);
        if (params['altBody'] != null) {
          buffer.writeln('$pad; else');
          _writeAhk(_commandsOf(params['altBody']), buffer, depth + 1);
        }
        break;
      case 'while_block':
        buffer.writeln('$pad; while ${_conditionText(params)}');
        _writeAhk(_commandsOf(params['body']), buffer, depth + 1);
        break;
      case 'wait_until':
        buffer.writeln('$pad; wait_until ${_conditionText(params)}');
        break;
      case 'set':
        buffer.writeln('$pad; set ${params['name'] ?? ''} ${params['value'] ?? ''}');
        break;
      case 'add':
        buffer.writeln('$pad; add ${params['name'] ?? ''} ${params['delta'] ?? ''}');
        break;
      case 'log':
        buffer.writeln('$pad; log ${params['message'] ?? ''}');
        break;
      case 'break':
        buffer.writeln('$pad; break');
        break;
      case 'continue':
        buffer.writeln('$pad; continue');
        break;
      case 'play_macro':
        buffer.writeln('$pad; play_macro ${params['target'] ?? ''}');
        break;
      case 'play_script':
        buffer.writeln('$pad; play_script ${params['target'] ?? ''}');
        break;
      case 'start_clicker':
        buffer.writeln('$pad; start_clicker');
        break;
      case 'stop_clicker':
        buffer.writeln('$pad; stop_clicker');
        break;
      case 'stop_all':
        buffer.writeln('$pad; stop_all');
        break;
      default:
        buffer.writeln('$pad; ${command.action}');
        break;
    }
  }
}

List<ScriptCommand> _commandsOf(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => ScriptCommand.fromJson(e.cast<String, dynamic>()))
      .toList();
}

String _conditionText(Map<String, dynamic> params) {
  final raw = params['condition'];
  if (raw is! Map) return '';
  final condition = raw.cast<String, dynamic>();
  return '${condition['type'] ?? ''} ${condition['target'] ?? ''}'.trim();
}

List<ScriptCommand> parseAhk(String content) {
  final events = <MacroEvent>[];
  var ts = 0;

  for (final line in content.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith(';') ||
        trimmed.startsWith('#') ||
        trimmed.startsWith('SetWorkingDir') ||
        trimmed.startsWith('ExitApp')) {
      continue;
    }
    if (trimmed.startsWith('Click')) {
      final parts = trimmed
          .substring(5)
          .trim()
          .split(RegExp(r'[,\s]+'))
          .where((s) => s.isNotEmpty)
          .toList();
      var button = 'left';
      var isDown = false;
      var isUp = false;
      int? x;
      int? y;
      final remaining = <String>[];
      var handled = false;
      for (final part in parts) {
        if (part == 'L' || part == 'Left') {
          button = 'left';
        } else if (part == 'R' || part == 'Right') {
          button = 'right';
        } else if (part == 'M' || part == 'Middle') {
          button = 'middle';
        } else if (part == 'D') {
          isDown = true;
        } else if (part == 'U') {
          isUp = true;
        } else if (part == 'WheelDown' ||
            part == 'WheelUp' ||
            part == 'WheelLeft' ||
            part == 'WheelRight') {
          final count = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
          final horizontal = part == 'WheelLeft' || part == 'WheelRight';
          final positive = part == 'WheelDown' || part == 'WheelRight';
          events.add(MacroEvent(
            type: MacroEventType.scroll,
            timestampMs: ts,
            scrollDx: horizontal
                ? (positive ? count.toDouble() : -count.toDouble())
                : null,
            scrollDy: horizontal
                ? null
                : (positive ? count.toDouble() : -count.toDouble()),
          ));
          ts += 10;
          handled = true;
          break;
        } else {
          remaining.add(part);
        }
      }
      if (handled) continue;
      if (remaining.length >= 2) {
        x = int.tryParse(remaining[0]);
        y = int.tryParse(remaining[1]);
      }
      var type = MacroEventType.click;
      if (isDown) {
        type = MacroEventType.mouseDown;
      } else if (isUp) {
        type = MacroEventType.mouseUp;
      }
      events.add(MacroEvent(
        type: type,
        timestampMs: ts,
        x: x,
        y: y,
        button: button,
      ));
      ts += 10;
    } else if (trimmed.startsWith('MouseMove')) {
      final parts = trimmed
          .substring(9)
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final relative = parts.length > 3 && parts.last.toUpperCase() == 'R';
      if (parts.length >= 2) {
        final dx = int.tryParse(parts[0]) ?? 0;
        final dy = int.tryParse(parts[1]) ?? 0;
        events.add(MacroEvent(
          type: relative ? MacroEventType.mouseMoveBy : MacroEventType.mouseMove,
          timestampMs: ts,
          x: dx,
          y: dy,
        ));
        ts += 10;
      }
    } else if (trimmed.startsWith('Send')) {
      final arg = trimmed.substring(4).replaceFirst(RegExp(r'^[,\s]+'), '');
      if (arg.startsWith('{Raw}')) {
        final text = arg.substring(5).replaceAll('{,}', ',');
        for (final rune in text.runes) {
          events.add(MacroEvent(
            type: MacroEventType.keyPress,
            timestampMs: ts,
            key: String.fromCharCode(rune),
          ));
          ts += 10;
        }
      } else if (arg.startsWith('{') && arg.endsWith('}')) {
        var key = arg.substring(1, arg.length - 1);
        var type = MacroEventType.keyPress;
        if (key.endsWith(' down')) {
          key = key.substring(0, key.length - 5);
        } else if (key.endsWith(' up')) {
          key = key.substring(0, key.length - 3);
          type = MacroEventType.keyRelease;
        }
        events.add(MacroEvent(
          type: type,
          timestampMs: ts,
          key: key,
        ));
        ts += 10;
      } else if (arg.isNotEmpty) {
        for (final rune in arg.runes) {
          events.add(MacroEvent(
            type: MacroEventType.keyPress,
            timestampMs: ts,
            key: String.fromCharCode(rune),
          ));
          ts += 10;
        }
      }
    } else if (trimmed.startsWith('Sleep')) {
      final ms = int.tryParse(
              trimmed.substring(5).replaceFirst(RegExp(r'^[,\s]+'), '')) ??
          100;
      events.add(MacroEvent(type: MacroEventType.wait, timestampMs: ts));
      ts += ms;
    }
  }
  return AutomationCompiler.macroEventsToCommands(events);
}

List<ScriptModel> parseAutomationImport(
    String content, String extension, String name) {
  if (extension == '.ahk') {
    return [
      ScriptModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        commands: parseAhk(content),
      ),
    ];
  }
  if (extension == '.txt' || extension == '.clicker') {
    return [
      ScriptModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        commands: ScriptEngine.parseScript(content),
      ),
    ];
  }
  final decoded = jsonDecode(content);
  final items = decoded is List ? decoded : [decoded];
  final result = <ScriptModel>[];
  for (final item in items.whereType<Map>()) {
    final map = item.cast<String, dynamic>();
    if (map['commands'] == null && map['events'] != null) {
      final macro = MacroModel.fromJson(map);
      result.add(ScriptModel(
        id: macro.id.isEmpty
            ? DateTime.now().microsecondsSinceEpoch.toString()
            : macro.id,
        name: macro.name,
        commands: AutomationCompiler.macroEventsToCommands(macro.events),
        enabled: macro.enabled,
        createdAt: macro.createdAt,
        config: macro.executionConfig,
      ));
    } else {
      final script = ScriptModel.fromJson(map);
      result.add(script.id.isEmpty
          ? ScriptModel(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              name: script.name,
              commands: script.commands,
              enabled: script.enabled,
              config: script.config,
            )
          : script);
    }
  }
  if (result.isEmpty) throw const FormatException('没有可导入的自动化');
  return result;
}

String scriptTextFromJson(String content) {
  final decoded = jsonDecode(content);
  if (decoded is Map) {
    final map = decoded.cast<String, dynamic>();
    if (map['commands'] == null && map['events'] != null) {
      final macro = MacroModel.fromJson(map);
      return ScriptEngine.formatScript(
        AutomationCompiler.macroEventsToCommands(macro.events),
      );
    }
    return ScriptEngine.formatScript(ScriptModel.fromJson(map).commands);
  }
  if (decoded is List) {
    for (final item in decoded.whereType<Map>()) {
      final map = item.cast<String, dynamic>();
      if (map['commands'] == null && map['events'] != null) {
        final macro = MacroModel.fromJson(map);
        return ScriptEngine.formatScript(
          AutomationCompiler.macroEventsToCommands(macro.events),
        );
      }
      return ScriptEngine.formatScript(ScriptModel.fromJson(map).commands);
    }
    return '';
  }
  throw const FormatException('不是脚本 JSON');
}
