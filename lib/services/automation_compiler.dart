import '../models/automation_action.dart';
import '../models/macro_model.dart';
import '../models/script_model.dart';

class AutomationCompiler {
  AutomationCompiler._();

  static List<AutomationAction> fromMacro(MacroModel macro) =>
      fromMacroEvents(macro.events);

  static List<ScriptCommand> macroEventsToCommands(List<MacroEvent> events) {
    final commands = <ScriptCommand>[];
    for (var i = 0; i < events.length; i++) {
      final event = events[i];
      if (i > 0) {
        final previous = events[i - 1];
        final delta = previous.waitMs > 0
            ? previous.waitMs
            : event.timestampMs - previous.timestampMs;
        if (delta > 0) commands.add(ScriptCommand('delay', {'ms': delta}));
      }
      final command = _commandFromMacroEvent(event);
      if (command != null) commands.add(command);
    }
    return commands;
  }

  static ScriptCommand? _commandFromMacroEvent(MacroEvent event) {
    switch (event.type) {
      case MacroEventType.mouseDown:
        return ScriptCommand('mousedown', {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'button': event.button ?? 'left',
        });
      case MacroEventType.mouseUp:
        return ScriptCommand('mouseup', {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'button': event.button ?? 'left',
        });
      case MacroEventType.click:
        return ScriptCommand('click', {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'button': event.button ?? 'left',
          if (event.holdMs > 0) 'holdMs': event.holdMs,
        });
      case MacroEventType.keyPress:
        if (event.key == null) return null;
        return ScriptCommand('keydown', {'key': event.key});
      case MacroEventType.keyRelease:
        if (event.key == null) return null;
        return ScriptCommand('keyup', {'key': event.key});
      case MacroEventType.scroll:
        return ScriptCommand('scroll', {
          'dx': event.scrollDx ?? 0,
          'dy': event.scrollDy ?? 0,
        });
      case MacroEventType.wait:
        return null;
      case MacroEventType.drag:
        return ScriptCommand('drag', {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'endX': event.endX ?? 0,
          'endY': event.endY ?? 0,
          'durationMs': event.durationMs ?? 300,
        });
      case MacroEventType.swipe:
        return ScriptCommand('swipe', {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'endX': event.endX ?? 0,
          'endY': event.endY ?? 0,
          'durationMs': event.durationMs ?? 200,
        });
      case MacroEventType.mouseMove:
        return ScriptCommand('move', {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
        });
      case MacroEventType.mouseMoveBy:
        return ScriptCommand('moveby', {
          'dx': event.x ?? 0,
          'dy': event.y ?? 0,
        });
      case MacroEventType.startClicker:
        return const ScriptCommand('start_clicker', {});
      case MacroEventType.stopClicker:
        return const ScriptCommand('stop_clicker', {});
      case MacroEventType.runScript:
        return ScriptCommand('play_script', {'target': event.targetId ?? ''});
    }
  }

  static List<AutomationAction> fromMacroEvents(List<MacroEvent> events) {
    final actions = <AutomationAction>[];
    var atMs = 0;
    var previousHoldMs = 0;

    for (var i = 0; i < events.length; i++) {
      final event = events[i];
      if (i > 0) {
        final previous = events[i - 1];
        final delta = previous.waitMs > 0
            ? previous.waitMs
            : event.timestampMs - previous.timestampMs;
        atMs += delta;
        atMs += previousHoldMs;
      }
      previousHoldMs = event.holdMs;

      final action = _fromMacroEvent(event);
      if (action != null) actions.add(action.withAt(atMs));
    }

    return actions;
  }

  static AutomationAction? _fromMacroEvent(MacroEvent event) {
    switch (event.type) {
      case MacroEventType.mouseDown:
        return AutomationAction(ActionKind.mouseDown, params: {
          'x': event.x ?? -1,
          'y': event.y ?? -1,
          'button': event.button ?? 'left',
          'holdMs': event.holdMs,
        });
      case MacroEventType.mouseUp:
        return AutomationAction(ActionKind.mouseUp, params: {
          'x': event.x ?? -1,
          'y': event.y ?? -1,
          'button': event.button ?? 'left',
        });
      case MacroEventType.click:
        return AutomationAction(ActionKind.click, params: {
          'x': event.x ?? -1,
          'y': event.y ?? -1,
          'button': event.button ?? 'left',
          'holdMs': event.holdMs,
        });
      case MacroEventType.keyPress:
        if (event.key == null) return null;
        return AutomationAction(ActionKind.keyPress, params: {'key': event.key});
      case MacroEventType.keyRelease:
        if (event.key == null) return null;
        return AutomationAction(ActionKind.keyRelease, params: {'key': event.key});
      case MacroEventType.scroll:
        return AutomationAction(ActionKind.scroll, params: {
          'dx': event.scrollDx ?? 0,
          'dy': event.scrollDy ?? 0,
        });
      case MacroEventType.wait:
        return null;
      case MacroEventType.drag:
        return AutomationAction(ActionKind.drag, params: {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'endX': event.endX ?? 0,
          'endY': event.endY ?? 0,
          'durationMs': event.durationMs ?? 300,
        });
      case MacroEventType.swipe:
        return AutomationAction(ActionKind.swipe, params: {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
          'endX': event.endX ?? 0,
          'endY': event.endY ?? 0,
          'durationMs': event.durationMs ?? 200,
        });
      case MacroEventType.mouseMove:
        return AutomationAction(ActionKind.move, params: {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
        });
      case MacroEventType.mouseMoveBy:
        return AutomationAction(ActionKind.moveBy, params: {
          'x': event.x ?? 0,
          'y': event.y ?? 0,
        });
      case MacroEventType.startClicker:
        return const AutomationAction(ActionKind.startClicker);
      case MacroEventType.stopClicker:
        return const AutomationAction(ActionKind.stopClicker);
      case MacroEventType.runScript:
        return AutomationAction(ActionKind.playScript, params: {
          'target': event.targetId ?? '',
        });
    }
  }

  static List<AutomationAction> fromScript(ScriptModel script) =>
      fromScriptCommands(script.commands);

  static List<AutomationAction> fromScriptCommands(
    List<ScriptCommand> commands, {
    int depth = 0,
  }) {
    final actions = <AutomationAction>[];
    for (final command in commands) {
      final action = _fromScriptCommand(command, depth);
      if (action != null) actions.add(action);
    }
    return actions;
  }

  static AutomationAction? _fromScriptCommand(
    ScriptCommand command,
    int depth,
  ) {
    final p = command.params;
    switch (command.action) {
      case 'click':
        return AutomationAction(ActionKind.click, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
          'button': p['button'] ?? 'left',
          if (p['holdMs'] != null) 'holdMs': _int(p['holdMs']),
          if (p['doubleClick'] == true) 'doubleClick': true,
        });
      case 'mousedown':
        return AutomationAction(ActionKind.mouseDown, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
          'button': p['button'] ?? 'left',
        });
      case 'mouseup':
        return AutomationAction(ActionKind.mouseUp, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
          'button': p['button'] ?? 'left',
        });
      case 'move':
        return AutomationAction(ActionKind.move, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
        });
      case 'moveby':
        return AutomationAction(ActionKind.moveBy, params: {
          'x': _int(p['dx']),
          'y': _int(p['dy']),
        });
      case 'drag':
        return AutomationAction(ActionKind.drag, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
          'endX': _int(p['endX']),
          'endY': _int(p['endY']),
          'durationMs': _int(p['durationMs'], 300),
        });
      case 'swipe':
        return AutomationAction(ActionKind.swipe, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
          'endX': _int(p['endX']),
          'endY': _int(p['endY']),
          'durationMs': _int(p['durationMs'], 200),
        });
      case 'longpress':
        return AutomationAction(ActionKind.longPress, params: {
          'x': _int(p['x']),
          'y': _int(p['y']),
          'durationMs': _int(p['durationMs'], 1000),
        });
      case 'scroll':
        return AutomationAction(ActionKind.scroll, params: {
          'dx': _double(p['dx']),
          'dy': _double(p['dy']),
        });
      case 'key':
        return AutomationAction(ActionKind.keyTap, params: {'key': p['key']});
      case 'keydown':
        return AutomationAction(ActionKind.keyPress, params: {'key': p['key']});
      case 'keyup':
        return AutomationAction(ActionKind.keyRelease, params: {'key': p['key']});
      case 'type':
        return AutomationAction(ActionKind.type, params: {
          'text': p['text'] ?? '',
          'delayMs': _int(p['delayMs'], 30),
        });
      case 'delay':
        return AutomationAction(ActionKind.delay, params: {'ms': _int(p['ms'], 100)});
      case 'repeat':
        return AutomationAction(
          ActionKind.repeat,
          params: {'count': _int(p['count'], 1)},
          body: const [],
        );
      case 'repeat_block':
        return AutomationAction(
          ActionKind.repeat,
          params: {'count': _int(p['count'], 1)},
          body: fromScriptCommands(_body(p), depth: depth + 1),
        );
      case 'if_block':
        return AutomationAction(
          ActionKind.ifCond,
          params: {
            if (p['condition'] is Map) 'condition': p['condition'],
          },
          body: fromScriptCommands(_body(p), depth: depth + 1),
          altBody: fromScriptCommands(_altBody(p), depth: depth + 1),
        );
      case 'while_block':
        return AutomationAction(
          ActionKind.whileCond,
          params: {
            if (p['condition'] is Map) 'condition': p['condition'],
          },
          body: fromScriptCommands(_body(p), depth: depth + 1),
        );
      case 'wait_until':
        return AutomationAction(ActionKind.waitUntil, params: {
          if (p['condition'] is Map) 'condition': p['condition'],
          'timeoutMs': _int(p['timeoutMs'], 10000),
          'intervalMs': _int(p['intervalMs'], 200),
        });
      case 'break':
        return const AutomationAction(ActionKind.breakLoop);
      case 'continue':
        return const AutomationAction(ActionKind.continueLoop);
      case 'set':
        return AutomationAction(ActionKind.setVar, params: {
          'name': p['name'] ?? '',
          'value': '${p['value'] ?? ''}',
        });
      case 'add':
        return AutomationAction(ActionKind.addVar, params: {
          'name': p['name'] ?? '',
          'delta': p['delta'] ?? 1,
        });
      case 'log':
        return AutomationAction(ActionKind.log, params: {
          'message': p['message'] ?? '',
        });
      case 'start_clicker':
        return const AutomationAction(ActionKind.startClicker);
      case 'stop_clicker':
        return const AutomationAction(ActionKind.stopClicker);
      case 'assert':
        return AutomationAction(ActionKind.assertCond, params: {
          if (p['condition'] is Map) 'condition': p['condition'],
          'message': p['message'] ?? '',
        });
      case 'click_image':
        return AutomationAction(ActionKind.clickImage, params: {
          'name': p['name'] ?? '',
          'timeoutMs': _int(p['timeoutMs'], 5000),
          'intervalMs': _int(p['intervalMs'], 200),
          'threshold': _double(p['threshold']),
          'offsetX': _int(p['offsetX']),
          'offsetY': _int(p['offsetY']),
        });
      case 'click_text':
        return AutomationAction(ActionKind.clickText, params: {
          'text': p['text'] ?? '',
          'timeoutMs': _int(p['timeoutMs'], 5000),
          'intervalMs': _int(p['intervalMs'], 200),
        });
      case 'click_element':
        return AutomationAction(ActionKind.clickElement, params: {
          'name': p['name'] ?? '',
          'timeoutMs': _int(p['timeoutMs'], 5000),
        });
      case 'func_block':
        return AutomationAction(
          ActionKind.funcDef,
          params: {
            'name': p['name'] ?? '',
            'params': p['params'] ?? '',
          },
          body: fromScriptCommands(_body(p), depth: depth + 1),
        );
      case 'call':
        return AutomationAction(ActionKind.callFunc, params: {
          'name': p['name'] ?? '',
          'args': p['args'] ?? '',
        });
      case 'return':
        return AutomationAction(ActionKind.returnFunc, params: {
          'value': p['value'] ?? '',
        });
      case 'calc':
        return AutomationAction(ActionKind.calcVar, params: {
          'name': p['name'] ?? '',
          'expr': p['expr'] ?? '',
        });
      case 'play_macro':
        return AutomationAction(ActionKind.playMacro, params: {
          'target': p['target'] ?? '',
        });
      case 'play_script':
        return AutomationAction(ActionKind.playScript, params: {
          'target': p['target'] ?? '',
        });
      case 'stop_all':
        return const AutomationAction(ActionKind.stopAll);
      default:
        return null;
    }
  }

  static List<ScriptCommand> _body(Map<String, dynamic> params) {
    final body = params['body'];
    if (body is! List) return const [];
    return body
        .whereType<Map>()
        .map((e) => ScriptCommand.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  static List<ScriptCommand> _altBody(Map<String, dynamic> params) {
    final body = params['altBody'];
    if (body is! List) return const [];
    return body
        .whereType<Map>()
        .map((e) => ScriptCommand.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  static int _int(Object? value, [int fallback = 0]) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static double _double(Object? value, [double fallback = 0]) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }
}
