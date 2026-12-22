import 'package:flutter_test/flutter_test.dart';

import 'package:clicker/models/automation_action.dart';
import 'package:clicker/models/execution_config.dart';
import 'package:clicker/models/macro_model.dart';
import 'package:clicker/services/automation_compiler.dart';
import 'package:clicker/services/script_engine.dart';

void main() {
  group('ExecutionConfig', () {
    test('默认值', () {
      const c = ExecutionConfig.defaults;
      expect(c.speed, 1.0);
      expect(c.repeatCount, 1);
      expect(c.hotkey, isNull);
      expect(c.backgroundMode, isFalse);
      expect(c.backgroundTargetHwnd, 0);
      expect(c.soundEnabled, isTrue);
    });

    test('safeSpeed 夹取到 0.1..10 并兜住 NaN', () {
      expect(const ExecutionConfig(speed: 0).safeSpeed, 0.1);
      expect(const ExecutionConfig(speed: 99).safeSpeed, 10.0);
      expect(const ExecutionConfig(speed: double.nan).safeSpeed, 1.0);
      expect(const ExecutionConfig(speed: 2.5).safeSpeed, 2.5);
    });

    test('copyWith 省略 hotkey 时保留，显式传 null 时清空', () {
      const base = ExecutionConfig(hotkey: 'ctrl+a');
      expect(base.copyWith(speed: 2).hotkey, 'ctrl+a');
      expect(base.copyWith(hotkey: null).hotkey, isNull);
    });

    test('JSON 往返，soundEnabled 仅在关闭时落盘', () {
      const c = ExecutionConfig(
        speed: 1.5,
        repeatCount: 0,
        hotkey: 'f6',
        backgroundMode: true,
        backgroundTargetHwnd: 42,
        backgroundTargetWindowTitle: '记事本',
      );
      final json = c.toJson();
      expect(json.containsKey('soundEnabled'), isFalse);
      final back = ExecutionConfig.fromJson(json);
      expect(back.speed, 1.5);
      expect(back.repeatCount, 0);
      expect(back.hotkey, 'f6');
      expect(back.backgroundMode, isTrue);
      expect(back.backgroundTargetHwnd, 42);
      expect(back.backgroundTargetWindowTitle, '记事本');
      expect(back.soundEnabled, isTrue);
    });

    test('JSON 空对象回落默认值', () {
      final c = ExecutionConfig.fromJson({});
      expect(c.speed, 1.0);
      expect(c.repeatCount, 1);
      expect(c.soundEnabled, isTrue);
    });
  });

  group('MacroModel 与 ExecutionConfig 互转', () {
    test('executionConfig 映射既有扁平字段', () {
      final macro = MacroModel(
        id: 'm1',
        name: '宏',
        events: const [],
        repeatCount: 3,
        speed: 2.0,
        hotkey: 'f7',
        backgroundMode: true,
        backgroundTargetHwnd: 11,
        soundEnabled: false,
      );
      final c = macro.executionConfig;
      expect(c.repeatCount, 3);
      expect(c.speed, 2.0);
      expect(c.hotkey, 'f7');
      expect(c.backgroundMode, isTrue);
      expect(c.backgroundTargetHwnd, 11);
      expect(c.soundEnabled, isFalse);
    });

    test('withExecutionConfig 回写后 JSON 仍是扁平键', () {
      final macro = MacroModel(id: 'm1', name: '宏', events: const [])
          .withExecutionConfig(const ExecutionConfig(
        speed: 0.5,
        repeatCount: 5,
        hotkey: 'ctrl+f1',
        soundEnabled: false,
      ));
      final json = macro.toJson();
      expect(json['speed'], 0.5);
      expect(json['repeatCount'], 5);
      expect(json['hotkey'], 'ctrl+f1');
      expect(json['soundEnabled'], isFalse);
      expect(json.containsKey('config'), isFalse);
      expect(json.containsKey('enabled'), isFalse);
    });

    test('withExecutionConfig 可清空 hotkey', () {
      final macro = MacroModel(id: 'm1', name: '宏', events: const [], hotkey: 'f7')
          .withExecutionConfig(const ExecutionConfig());
      expect(macro.hotkey, isNull);
      expect(macro.toJson().containsKey('hotkey'), isFalse);
    });
  });

  group('ScriptModel', () {
    test('JSON 往返带执行配置', () {
      final script = ScriptModel(
        id: 's1',
        name: '脚本',
        commands: const [ScriptCommand('click', {'x': 1, 'y': 2})],
        config: const ExecutionConfig(repeatCount: 0, speed: 3.0, hotkey: 'f8'),
      );
      final back = ScriptModel.fromJson(script.toJson());
      expect(back.id, 's1');
      expect(back.name, '脚本');
      expect(back.commands.length, 1);
      expect(back.config.repeatCount, 0);
      expect(back.config.speed, 3.0);
      expect(back.config.hotkey, 'f8');
      expect(back.speed, 3.0);
      expect(back.repeatCount, 0);
      expect(back.hotkey, 'f8');
    });

    test('缺少 config 键时回落默认配置', () {
      final back = ScriptModel.fromJson({
        'id': 's1',
        'name': '旧脚本',
        'commands': <dynamic>[],
        'enabled': true,
        'createdAt': DateTime(2024).toIso8601String(),
      });
      expect(back.config.repeatCount, 1);
      expect(back.config.speed, 1.0);
      expect(back.config.soundEnabled, isTrue);
    });
  });

  group('AutomationCompiler 宏事件时间轴', () {
    test('相邻事件按时间戳差值累加 atMs', () {
      final actions = AutomationCompiler.fromMacroEvents([
        MacroEvent(type: MacroEventType.click, timestampMs: 0, x: 10, y: 20),
        MacroEvent(type: MacroEventType.click, timestampMs: 100, x: 30, y: 40),
      ]);
      expect(actions.length, 2);
      expect(actions[0].atMs, 0);
      expect(actions[1].atMs, 100);
      expect(actions[1].x, 30);
      expect(actions[1].y, 40);
    });

    test('waitMs 优先于时间戳差值，holdMs 计入后续事件时刻', () {
      final actions = AutomationCompiler.fromMacroEvents([
        MacroEvent(type: MacroEventType.click, timestampMs: 0, x: 1, y: 1, holdMs: 60),
        MacroEvent(type: MacroEventType.click, timestampMs: 100, x: 2, y: 2, waitMs: 200),
        MacroEvent(type: MacroEventType.click, timestampMs: 900, x: 3, y: 3),
      ]);
      expect(actions[0].atMs, 0);
      expect(actions[1].atMs, 160);
      expect(actions[2].atMs, 360);
    });

    test('wait 事件不产生动作但推进时间轴', () {
      final actions = AutomationCompiler.fromMacroEvents([
        MacroEvent(type: MacroEventType.click, timestampMs: 0, x: 1, y: 1),
        MacroEvent(type: MacroEventType.wait, timestampMs: 50, waitMs: 500),
        MacroEvent(type: MacroEventType.click, timestampMs: 50, x: 2, y: 2),
      ]);
      expect(actions.length, 2);
      expect(actions[1].atMs, 550);
    });

    test('缺少键名的 keyPress 被跳过', () {
      final actions = AutomationCompiler.fromMacroEvents([
        MacroEvent(type: MacroEventType.keyPress, timestampMs: 0),
        MacroEvent(type: MacroEventType.keyRelease, timestampMs: 10, key: 'a'),
      ]);
      expect(actions.length, 1);
      expect(actions[0].kind, ActionKind.keyRelease);
      expect(actions[0].key, 'a');
    });

    test('事件类型全覆盖映射', () {
      final actions = AutomationCompiler.fromMacroEvents([
        MacroEvent(type: MacroEventType.mouseDown, timestampMs: 0, x: 1, y: 2, button: 'right'),
        MacroEvent(type: MacroEventType.mouseUp, timestampMs: 0, x: 1, y: 2, button: 'right'),
        MacroEvent(type: MacroEventType.scroll, timestampMs: 0, scrollDx: 0, scrollDy: -3),
        MacroEvent(type: MacroEventType.drag,
            timestampMs: 0, x: 1, y: 1, endX: 9, endY: 9, durationMs: 400),
        MacroEvent(type: MacroEventType.swipe,
            timestampMs: 0, x: 1, y: 1, endX: 9, endY: 9, durationMs: 150),
        MacroEvent(type: MacroEventType.mouseMoveBy, timestampMs: 0, x: 5, y: -5),
        MacroEvent(type: MacroEventType.startClicker, timestampMs: 0),
        MacroEvent(type: MacroEventType.stopClicker, timestampMs: 0),
        MacroEvent(type: MacroEventType.runScript, timestampMs: 0, targetId: 's1'),
      ]);
      expect(actions.map((a) => a.kind).toList(), [
        ActionKind.mouseDown,
        ActionKind.mouseUp,
        ActionKind.scroll,
        ActionKind.drag,
        ActionKind.swipe,
        ActionKind.moveBy,
        ActionKind.startClicker,
        ActionKind.stopClicker,
        ActionKind.playScript,
      ]);
      expect(actions[0].button, 'right');
      expect(actions[2].doubleParam('dy'), -3);
      expect(actions[3].intParam('endX'), 9);
      expect(actions[3].intParam('durationMs'), 400);
      expect(actions[5].x, 5);
      expect(actions[5].y, -5);
      expect(actions[8].stringParam('target'), 's1');
    });
  });

  group('AutomationCompiler 脚本指令', () {
    test('常用指令映射到动作', () {
      final commands = ScriptEngine.parseScript([
        'click 10 20 right',
        'mousedown 1 2',
        'mouseup 1 2',
        'move 3 4',
        'moveby 5 6',
        'drag 1 1 2 2 300',
        'swipe 1 1 2 2 200',
        'longpress 7 8 900',
        'scroll 0 -3',
        'key enter',
        'keydown shift',
        'keyup shift',
        'type hello 5',
        'delay 120',
        'start_clicker',
        'stop_clicker',
        'stop_all',
      ].join('\n'));
      final actions = AutomationCompiler.fromScriptCommands(commands);
      expect(actions.map((a) => a.kind).toList(), [
        ActionKind.click,
        ActionKind.mouseDown,
        ActionKind.mouseUp,
        ActionKind.move,
        ActionKind.moveBy,
        ActionKind.drag,
        ActionKind.swipe,
        ActionKind.longPress,
        ActionKind.scroll,
        ActionKind.keyTap,
        ActionKind.keyPress,
        ActionKind.keyRelease,
        ActionKind.type,
        ActionKind.delay,
        ActionKind.startClicker,
        ActionKind.stopClicker,
        ActionKind.stopAll,
      ]);
      expect(actions[0].button, 'right');
      expect(actions[6].intParam('durationMs'), 200);
      expect(actions[7].intParam('durationMs'), 900);
      expect(actions[12].stringParam('text'), 'hello');
      expect(actions[12].intParam('delayMs'), 5);
      expect(actions[13].ms, 120);
    });

    test('repeat 块编译成带 body 的 repeat 动作，可嵌套', () {
      final commands = ScriptEngine.parseScript(
          'repeat 2\nclick 1 1\nrepeat 3\ndelay 5\nend\nend');
      final actions = AutomationCompiler.fromScriptCommands(commands);
      expect(actions.length, 1);
      expect(actions[0].kind, ActionKind.repeat);
      expect(actions[0].intParam('count'), 2);
      expect(actions[0].body.length, 2);
      expect(actions[0].body[0].kind, ActionKind.click);
      expect(actions[0].body[1].kind, ActionKind.repeat);
      expect(actions[0].body[1].intParam('count'), 3);
      expect(actions[0].body[1].body[0].kind, ActionKind.delay);
    });

    test('未闭合 repeat 保持旧语义：无 body 的 repeat 动作', () {
      final commands = ScriptEngine.parseScript('repeat 2\nclick 1 2');
      final actions = AutomationCompiler.fromScriptCommands(commands);
      expect(actions[0].kind, ActionKind.repeat);
      expect(actions[0].body, isEmpty);
      expect(actions[1].kind, ActionKind.click);
    });

    test('play_macro / play_script 带目标名', () {
      final commands = ScriptEngine.parseScript('play_macro 登录\nplay_script 收尾');
      final actions = AutomationCompiler.fromScriptCommands(commands);
      expect(actions[0].kind, ActionKind.playMacro);
      expect(actions[0].stringParam('target'), '登录');
      expect(actions[1].kind, ActionKind.playScript);
      expect(actions[1].stringParam('target'), '收尾');
    });

    test('fromScript 与 fromScriptCommands 等价', () {
      final script = ScriptModel(
        id: 's1',
        name: '脚本',
        commands: ScriptEngine.parseScript('click 1 2'),
      );
      expect(AutomationCompiler.fromScript(script).length, 1);
    });
  });

  group('AutomationAction', () {
    test('默认值与参数读取', () {
      const a = AutomationAction(ActionKind.click, params: {'x': 5, 'y': 6});
      expect(a.button, 'left');
      expect(a.x, 5);
      expect(a.y, 6);
      expect(a.ms, 0);
      expect(a.key, '');
      expect(a.atMs, isNull);
      expect(a.body, isEmpty);
    });

    test('JSON 往返保留 body', () {
      final action = AutomationAction(
        ActionKind.repeat,
        params: const {'count': 2},
        atMs: 30,
        body: const [AutomationAction(ActionKind.click, params: {'x': 1, 'y': 2})],
      );
      final back = AutomationAction.fromJson(action.toJson());
      expect(back.kind, ActionKind.repeat);
      expect(back.intParam('count'), 2);
      expect(back.atMs, 30);
      expect(back.body.length, 1);
      expect(back.body[0].x, 1);
    });

    test('未知 kind 回落 delay', () {
      final back = AutomationAction.fromJson({'kind': 'nope', 'params': {'ms': 40}});
      expect(back.kind, ActionKind.delay);
      expect(back.ms, 40);
    });

    test('withAt 保留其余字段', () {
      const a = AutomationAction(ActionKind.click, params: {'x': 1, 'y': 2});
      final b = a.withAt(120);
      expect(b.atMs, 120);
      expect(b.x, 1);
      expect(b.kind, ActionKind.click);
    });
  });
}
