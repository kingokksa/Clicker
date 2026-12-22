import 'package:flutter_test/flutter_test.dart';

import 'package:clicker/models/automation_action.dart';
import 'package:clicker/models/execution_config.dart';
import 'package:clicker/models/script_condition.dart';
import 'package:clicker/services/action_executor.dart';
import 'package:clicker/services/automation_compiler.dart';
import 'package:clicker/services/platform/platform_input.dart';
import 'package:clicker/services/script_engine.dart';

AutomationProgram _program(List<AutomationAction> actions) => AutomationProgram(
      label: 't',
      actions: actions,
      config: const ExecutionConfig(soundEnabled: false),
    );

String _roundTrip(String text) =>
    ScriptEngine.formatScript(ScriptEngine.parseScript(text));

void main() {
  group('ScriptCondition', () {
    test('图像条件往返', () {
      const condition = ScriptCondition(type: ScriptCondition.image, target: '按钮');
      expect(condition.format(), '找到图像 按钮');
      final parsed = ScriptCondition.parse(['if', '找到图像', '按钮'], 1)!;
      expect(parsed.$1.type, ScriptCondition.image);
      expect(parsed.$1.target, '按钮');
      expect(parsed.$1.negate, isFalse);
      expect(parsed.$2, 3);
    });

    test('找不到图像带阈值', () {
      const condition = ScriptCondition(
        type: ScriptCondition.image,
        negate: true,
        target: '弹窗',
        threshold: 0.9,
      );
      expect(condition.format(), '找不到图像 弹窗 threshold 0.9');
      final parsed = ScriptCondition.parse(['if', '找不到图像', '弹窗', 'threshold', '0.9'], 1)!;
      expect(parsed.$1.negate, isTrue);
      expect(parsed.$1.target, '弹窗');
      expect(parsed.$1.threshold, 0.9);
      expect(parsed.$2, 5);
    });

    test('颜色条件往返', () {
      const condition = ScriptCondition(
        type: ScriptCondition.colorType,
        x: 10,
        y: 20,
        color: 0xFF102030,
        tolerance: 30,
      );
      expect(condition.format(), '颜色匹配 10 20 #102030 tolerance 30');
      final parsed = ScriptCondition.parse(['if', '颜色匹配', '10', '20', '#102030', 'tolerance', '30'], 1)!;
      expect(parsed.$1.type, ScriptCondition.colorType);
      expect(parsed.$1.x, 10);
      expect(parsed.$1.y, 20);
      expect(parsed.$1.color, 0xFF102030);
      expect(parsed.$1.tolerance, 30);
    });

    test('OCR 条件往返并支持带空格文本', () {
      const condition = ScriptCondition(
        type: ScriptCondition.ocr,
        negate: true,
        x: 1,
        y: 2,
        w: 3,
        h: 4,
        target: '登录 成功',
      );
      expect(condition.format(), 'OCR 1 2 3 4 不等于 "登录 成功"');
      final parsed = ScriptCondition.parse(['if', 'OCR', '1', '2', '3', '4', '不等于', '"登录', '成功"'], 1)!;
      expect(parsed.$1.negate, isTrue);
      expect(parsed.$1.target, '登录 成功');
      expect(parsed.$1.w, 3);
    });

    test('变量比较条件往返', () {
      const condition =
          ScriptCondition(type: ScriptCondition.variable, target: '计数', op: '>=', value: '3');
      expect(condition.format(), '计数 >= 3');
      final parsed = ScriptCondition.parse(['if', '计数', '>=', '3'], 1)!;
      expect(parsed.$1.type, ScriptCondition.variable);
      expect(parsed.$1.op, '>=');
      expect(parsed.$1.value, '3');
    });

    test('stopAt 阻止条件吃掉后续参数', () {
      final parsed = ScriptCondition.parse(
        ['wait_until', '找到图像', '弹窗', 'timeout', '500'],
        1,
        stopAt: {'timeout', 'interval'},
      )!;
      expect(parsed.$1.target, '弹窗');
      expect(parsed.$2, 3);
    });

    test('颜色文本互转', () {
      expect(ScriptCondition.formatColor(0xFFA1B2C3), '#A1B2C3');
      expect(ScriptCondition.parseColor('#A1B2C3'), 0xFFA1B2C3);
      expect(ScriptCondition.parseColor('A1B2C3'), 0xFFA1B2C3);
      expect(ScriptCondition.parseColor('#FFA1B2C3'), 0xFFA1B2C3);
      expect(ScriptCondition.parseColor('xyz'), isNull);
      expect(ScriptCondition.parseColor('#12345'), isNull);
    });

    test('JSON 只写非默认字段且能回落', () {
      const condition = ScriptCondition(type: ScriptCondition.image, target: 'a');
      final json = condition.toJson();
      expect(json['type'], ScriptCondition.image);
      expect(json.containsKey('threshold'), isFalse);
      expect(json.containsKey('negate'), isFalse);

      const color = ScriptCondition(type: ScriptCondition.colorType, color: 0xFF0000);
      final colorJson = color.toJson();
      expect(colorJson['x'], 0);
      expect(colorJson['y'], 0);
      expect(colorJson.containsKey('tolerance'), isFalse);
      expect(colorJson.containsKey('w'), isFalse);

      final restored = ScriptCondition.fromJson({'type': ScriptCondition.colorType});
      expect(restored.threshold, 0.8);
      expect(restored.tolerance, 40);
      expect(restored.op, '==');
    });

    test('describe 输出中文摘要', () {
      expect(
        const ScriptCondition(type: ScriptCondition.image, target: '按钮').describe(),
        '找到图像「按钮」',
      );
      expect(
        const ScriptCondition(type: ScriptCondition.colorType, x: 1, y: 2, color: 0xFF00FF00)
            .describe(),
        '颜色匹配 (1, 2) #00FF00',
      );
      expect(
        const ScriptCondition(
          type: ScriptCondition.ocr,
          x: 1,
          y: 2,
          w: 3,
          h: 4,
          target: '你好',
        ).describe(),
        'OCR (1, 2, 3, 4) 包含「你好」',
      );
      expect(
        const ScriptCondition(type: ScriptCondition.variable, target: 'a', op: '==', value: '1')
            .describe(),
        'a == 1',
      );
    });
  });

  group('ScriptEngine 流程块往返', () {
    test('if / else', () {
      const text = 'if 找到图像 按钮\n  click 1 2 left\nelse\n  click 3 4 left\nend';
      expect(_roundTrip(text), text);
    });

    test('if / elseif / else', () {
      const text = 'if 找到图像 a\n  click 1 1 left\n'
          'elseif 找到图像 b\n  click 2 2 left\n'
          'else\n  click 3 3 left\nend';
      expect(_roundTrip(text), text);
    });

    test('while 带变量条件', () {
      const text = 'while 计数 < 3\n  add 计数 1\nend';
      expect(_roundTrip(text), text);
    });

    test('wait_until 保留非默认 timeout 与 interval', () {
      expect(
        _roundTrip('wait_until 找到图像 弹窗'),
        'wait_until 找到图像 弹窗',
      );
      expect(
        _roundTrip('wait_until 找到图像 弹窗 timeout 500 interval 50'),
        'wait_until 找到图像 弹窗 timeout 500 interval 50',
      );
    });

    test('break / continue / set / add / log 往返', () {
      const text = 'set 名字 你好\nadd 计数 1\nlog 开始\nbreak\ncontinue';
      expect(_roundTrip(text), text);
    });

    test('嵌套 if 在 while 内', () {
      const text = 'while 找到图像 循环\n  if 颜色匹配 1 2 #FF0000\n    break\n  else\n    continue\n  end\nend';
      expect(_roundTrip(text), text);
    });

    test('if 结构编译成带 altBody 的 if_block', () {
      final commands = ScriptEngine.parseScript(
        'if 找到图像 a\n  click 1 1 left\nelse\n  click 2 2 left\nend',
      );
      expect(commands.length, 1);
      expect(commands.first.action, 'if_block');
      final body = commands.first.params['body'] as List;
      expect(body.length, 1);
      expect(body.first['action'], 'click');
      final alt = commands.first.params['altBody'] as List;
      expect(alt.length, 1);
      expect(alt.first['action'], 'click');
    });

    test('elseif 折叠成嵌套的 altBody if_block', () {
      final commands = ScriptEngine.parseScript(
        'if 找到图像 a\n  click 1 1 left\nelseif 找到图像 b\n  click 2 2 left\nend',
      );
      final alt = commands.first.params['altBody'] as List;
      expect(alt.length, 1);
      expect(alt.first['action'], 'if_block');
      final nested = alt.first['condition'] as Map;
      expect(nested['target'], 'b');
    });

    test('未闭合 while 仍产出块', () {
      final commands = ScriptEngine.parseScript('while 计数 < 3\nclick 1 1');
      expect(commands.first.action, 'while_block');
      expect((commands.first.params['body'] as List).length, 1);
    });

    test('未闭合 if 仍产出块', () {
      final commands = ScriptEngine.parseScript('if 找到图像 a\nclick 1 1');
      expect(commands.first.action, 'if_block');
      expect((commands.first.params['body'] as List).length, 1);
    });

    test('缺条件的 if 被忽略', () {
      final commands = ScriptEngine.parseScript('if\nclick 1 1\nend');
      expect(commands.single.action, 'click');
    });
  });

  group('AutomationCompiler 流程动作', () {
    test('if_block 编译成 ifCond 并保留 altBody', () {
      final actions = AutomationCompiler.fromScriptCommands(
        ScriptEngine.parseScript('if 找到图像 a\nclick 1 1 left\nelse\nclick 2 2 left\nend'),
      );
      final action = actions.single;
      expect(action.kind, ActionKind.ifCond);
      expect(action.body.length, 1);
      expect(action.altBody.length, 1);
      expect(action.body.first.kind, ActionKind.click);
      expect(action.altBody.first.kind, ActionKind.click);
    });

    test('while_block / wait_until / break / continue / set / add / log', () {
      final actions = AutomationCompiler.fromScriptCommands(ScriptEngine.parseScript(
        'while 计数 < 3\nend\n'
        'wait_until 找到图像 a timeout 500 interval 50\n'
        'break\ncontinue\nset 名字 你好\nadd 计数 2\nlog 开始',
      ));
      expect(actions[0].kind, ActionKind.whileCond);
      expect(actions[0].params['condition'], isA<Map>());
      expect(actions[1].kind, ActionKind.waitUntil);
      expect(actions[1].intParam('timeoutMs'), 500);
      expect(actions[1].intParam('intervalMs'), 50);
      expect(actions[2].kind, ActionKind.breakLoop);
      expect(actions[3].kind, ActionKind.continueLoop);
      expect(actions[4].kind, ActionKind.setVar);
      expect(actions[4].stringParam('name'), '名字');
      expect(actions[4].stringParam('value'), '你好');
      expect(actions[5].kind, ActionKind.addVar);
      expect(actions[5].params['delta'], 2);
      expect(actions[6].kind, ActionKind.log);
      expect(actions[6].stringParam('message'), '开始');
    });

    test('wait_until 缺省超时与间隔', () {
      final actions = AutomationCompiler.fromScriptCommands(
        ScriptEngine.parseScript('wait_until 找到图像 a'),
      );
      expect(actions.single.intParam('timeoutMs'), 10000);
      expect(actions.single.intParam('intervalMs'), 200);
    });
  });

  group('ActionExecutor 流程执行', () {
    test('if 条件成立执行 body', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      executor.evaluateCondition = (condition, vars) async => true;
      await executor.run(_program([
        AutomationAction(
          ActionKind.ifCond,
          params: {
            'condition':
                const ScriptCondition(type: ScriptCondition.image, target: 'a').toJson(),
          },
          body: const [AutomationAction(ActionKind.click, params: {'x': 1, 'y': 1})],
          altBody: const [AutomationAction(ActionKind.click, params: {'x': 2, 'y': 2})],
        ),
      ]));
      expect(input.clicks, ['1,1']);
    });

    test('if 条件不成立执行 altBody', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      executor.evaluateCondition = (condition, vars) async => false;
      await executor.run(_program([
        AutomationAction(
          ActionKind.ifCond,
          params: {
            'condition':
                const ScriptCondition(type: ScriptCondition.image, target: 'a').toJson(),
          },
          body: const [AutomationAction(ActionKind.click, params: {'x': 1, 'y': 1})],
          altBody: const [AutomationAction(ActionKind.click, params: {'x': 2, 'y': 2})],
        ),
      ]));
      expect(input.clicks, ['2,2']);
    });

    test('if 缺条件时报错并跳过', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final errors = <String>[];
      executor.onError = errors.add;
      await executor.run(_program([
        const AutomationAction(
          ActionKind.ifCond,
          body: [AutomationAction(ActionKind.click, params: {'x': 1, 'y': 1})],
        ),
      ]));
      expect(errors, contains('条件缺失，已跳过'));
      expect(input.clicks, isEmpty);
    });

    test('没有条件求值器时报错', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final errors = <String>[];
      executor.onError = errors.add;
      await executor.run(_program([
        AutomationAction(
          ActionKind.ifCond,
          params: {
            'condition':
                const ScriptCondition(type: ScriptCondition.image, target: 'a').toJson(),
          },
          body: const [AutomationAction(ActionKind.click, params: {'x': 1, 'y': 1})],
        ),
      ]));
      expect(errors, contains('当前环境不支持条件判断'));
      expect(input.clicks, isEmpty);
    });

    test('while 按变量条件循环', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      executor.evaluateCondition = (condition, vars) async =>
          (int.tryParse(vars['i'] ?? '0') ?? 0) < 3;
      await executor.run(_program([
        AutomationAction(
          ActionKind.whileCond,
          params: {
            'condition': const ScriptCondition(
              type: ScriptCondition.variable,
              target: 'i',
              op: '<',
              value: '3',
            ).toJson(),
          },
          body: const [
            AutomationAction(ActionKind.addVar, params: {'name': 'i', 'delta': 1}),
            AutomationAction(ActionKind.click, params: {'x': 9, 'y': 9}),
          ],
        ),
      ]));
      expect(input.clicks, ['9,9', '9,9', '9,9']);
    });

    test('break 跳出重复块', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      await executor.run(_program([
        const AutomationAction(
          ActionKind.repeat,
          params: {'count': 3},
          body: [
            AutomationAction(ActionKind.click, params: {'x': 1, 'y': 1}),
            AutomationAction(ActionKind.breakLoop),
          ],
        ),
      ]));
      expect(input.clicks, ['1,1']);
    });

    test('continue 跳过本次循环剩余动作', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      await executor.run(_program([
        const AutomationAction(
          ActionKind.repeat,
          params: {'count': 3},
          body: [
            AutomationAction(ActionKind.continueLoop),
            AutomationAction(ActionKind.click, params: {'x': 1, 'y': 1}),
          ],
        ),
      ]));
      expect(input.clicks, isEmpty);
    });

    test('while 内 break 立即退出', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      executor.evaluateCondition = (condition, vars) async => true;
      await executor.run(_program([
        AutomationAction(
          ActionKind.whileCond,
          params: {
            'condition':
                const ScriptCondition(type: ScriptCondition.image, target: 'a').toJson(),
          },
          body: const [
            AutomationAction(ActionKind.click, params: {'x': 5, 'y': 5}),
            AutomationAction(ActionKind.breakLoop),
          ],
        ),
      ]));
      expect(input.clicks, ['5,5']);
    });

    test('wait_until 超时上报错误', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final errors = <String>[];
      executor.onError = errors.add;
      executor.evaluateCondition = (condition, vars) async => false;
      await executor.run(_program([
        AutomationAction(
          ActionKind.waitUntil,
          params: {
            'condition': const ScriptCondition(
              type: ScriptCondition.variable,
              target: 'a',
              op: '==',
              value: '1',
            ).toJson(),
            'timeoutMs': 40,
            'intervalMs': 5,
          },
        ),
      ]));
      expect(errors.any((e) => e.startsWith('等待条件超时')), isTrue);
    });

    test('wait_until 条件成立时立即返回', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final errors = <String>[];
      executor.onError = errors.add;
      executor.evaluateCondition = (condition, vars) async => true;
      await executor.run(_program([
        AutomationAction(
          ActionKind.waitUntil,
          params: {
            'condition': const ScriptCondition(
              type: ScriptCondition.variable,
              target: 'a',
              op: '==',
              value: '1',
            ).toJson(),
            'timeoutMs': 5000,
            'intervalMs': 5,
          },
        ),
      ]));
      expect(errors, isEmpty);
    });

    test('set / add 维护变量并供条件读取', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final seen = <String, String>{};
      executor.evaluateCondition = (condition, vars) async {
        seen.addAll(vars);
        return false;
      };
      await executor.run(_program([
        const AutomationAction(ActionKind.setVar, params: {'name': 'a', 'value': '5'}),
        const AutomationAction(ActionKind.addVar, params: {'name': 'a', 'delta': 2}),
        AutomationAction(
          ActionKind.ifCond,
          params: {
            'condition': const ScriptCondition(
              type: ScriptCondition.variable,
              target: 'a',
              op: '==',
              value: '7',
            ).toJson(),
          },
        ),
      ]));
      expect(seen['a'], '7');
    });

    test('add 对非数字做字符串拼接', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final seen = <String, String>{};
      executor.evaluateCondition = (condition, vars) async {
        seen.addAll(vars);
        return false;
      };
      await executor.run(_program([
        const AutomationAction(ActionKind.setVar, params: {'name': 'a', 'value': 'ab'}),
        const AutomationAction(ActionKind.addVar, params: {'name': 'a', 'delta': 'cd'}),
        AutomationAction(
          ActionKind.ifCond,
          params: {
            'condition': const ScriptCondition(
              type: ScriptCondition.variable,
              target: 'a',
              op: '==',
              value: 'abcd',
            ).toJson(),
          },
        ),
      ]));
      expect(seen['a'], 'abcd');
    });

    test('log 输出到 onLog', () async {
      final input = _FakeInput();
      final executor = ActionExecutor(input);
      final logs = <String>[];
      executor.onLog = logs.add;
      await executor.run(_program([
        const AutomationAction(ActionKind.log, params: {'message': '你好'}),
      ]));
      expect(logs, contains('你好'));
    });
  });
}

class _FakeInput implements PlatformInput {
  final List<String> clicks = [];

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  bool get isSupported => true;

  @override
  Stream<String> get globalKeyEvents => const Stream<String>.empty();

  @override
  Future<void> mouseClick({
    required int x,
    required int y,
    String button = 'left',
    bool doubleClick = false,
    int holdMs = 0,
  }) async {
    clicks.add('$x,$y');
  }

  @override
  Future<void> keyRelease(String key) async {}
}
