import '../models/script_condition.dart';
import '../models/script_model.dart';
import 'action_executor.dart';
import 'automation_compiler.dart';
import 'run_history_service.dart';
import 'vision_service.dart';

export '../models/script_model.dart';

enum ScriptStatus { idle, running, paused }

class ScriptEngine {
  ScriptEngine(this._executor);

  final ActionExecutor _executor;

  void Function(ScriptStatus status)? onStatusChanged;
  void Function(int line, int total)? onProgress;
  void Function(String message)? onLog;
  void Function(String message)? onError;
  void Function()? onDebugUpdate;

  int _debugIndex = 0;
  Map<String, String> _debugVariables = {};
  final List<String> _debugLogs = [];

  bool get isDebugging => _executor.debugMode;
  int get debugIndex => _debugIndex;
  Map<String, String> get debugVariables => Map.unmodifiable(_debugVariables);
  List<String> get debugLogs => List.unmodifiable(_debugLogs);
  Set<int> get debugBreakpoints => _executor.debugBreakpoints;

  void toggleBreakpoint(int index) {
    if (!_executor.debugBreakpoints.add(index)) {
      _executor.debugBreakpoints.remove(index);
    }
    onDebugUpdate?.call();
  }

  void debugStep() => _executor.debugStep();

  void debugContinue() => _executor.debugContinue();

  static const int maxRepeatCount = 10000;
  static const int _maxRepeatDepth = 8;

  ScriptStatus get status {
    if (!_executor.isRunning || _executor.activeKind != 'script') {
      return ScriptStatus.idle;
    }
    return _executor.isPaused ? ScriptStatus.paused : ScriptStatus.running;
  }

  bool get isRunning => status != ScriptStatus.idle;

  static String formatScript(List<ScriptCommand> commands) {
    final lines = <String>[];
    _formatCommands(commands, 0, lines);
    return lines.join('\n');
  }

  static void _formatCommands(
      List<ScriptCommand> commands, int indent, List<String> lines) {
    final pad = '  ' * indent;
    for (final cmd in commands) {
      final p = cmd.params;
      switch (cmd.action) {
        case 'click':
          final extras = <String>[
            if (p['holdMs'] != null) '${p['holdMs']}',
            if (p['doubleClick'] == true) 'double',
          ];
          lines.add([
            '${pad}click ${p['x'] ?? 0} ${p['y'] ?? 0} ${p['button'] ?? 'left'}',
            ...extras,
          ].join(' '));
          break;
        case 'mousedown':
          lines.add('${pad}mousedown ${p['x'] ?? 0} ${p['y'] ?? 0} ${p['button'] ?? 'left'}');
          break;
        case 'mouseup':
          lines.add('${pad}mouseup ${p['x'] ?? 0} ${p['y'] ?? 0} ${p['button'] ?? 'left'}');
          break;
        case 'key':
          lines.add('${pad}key ${p['key'] ?? 'enter'}');
          break;
        case 'keydown':
          lines.add('${pad}keydown ${p['key'] ?? 'enter'}');
          break;
        case 'keyup':
          lines.add('${pad}keyup ${p['key'] ?? 'enter'}');
          break;
        case 'delay':
          lines.add('${pad}delay ${p['ms'] ?? 100}');
          break;
        case 'move':
          lines.add('${pad}move ${p['x'] ?? 0} ${p['y'] ?? 0}');
          break;
        case 'moveby':
          lines.add('${pad}moveby ${p['dx'] ?? 0} ${p['dy'] ?? 0}');
          break;
        case 'drag':
          lines.add(
              '${pad}drag ${p['x'] ?? 0} ${p['y'] ?? 0} ${p['endX'] ?? 0} ${p['endY'] ?? 0} ${p['durationMs'] ?? 300}');
          break;
        case 'swipe':
          lines.add(
              '${pad}swipe ${p['x'] ?? 0} ${p['y'] ?? 0} ${p['endX'] ?? 0} ${p['endY'] ?? 0} ${p['durationMs'] ?? 200}');
          break;
        case 'longpress':
          lines.add('${pad}longpress ${p['x'] ?? 0} ${p['y'] ?? 0} ${p['durationMs'] ?? 1000}');
          break;
        case 'scroll':
          lines.add('${pad}scroll ${p['dx'] ?? 0} ${p['dy'] ?? 0}');
          break;
        case 'type':
          lines.add('${pad}type ${p['text'] ?? ''} ${p['delayMs'] ?? 30}');
          break;
        case 'repeat':
          lines.add('${pad}repeat ${p['count'] ?? 1}');
          break;
        case 'repeat_block':
          lines.add('${pad}repeat ${p['count'] ?? 1}');
          _formatCommands(_blockBody(p), indent + 1, lines);
          lines.add('${pad}end');
          break;
        case 'if_block':
          _formatIf(cmd, indent, lines, keyword: 'if');
          break;
        case 'while_block':
          lines.add('${pad}while ${_conditionText(p)}');
          _formatCommands(_blockBody(p), indent + 1, lines);
          lines.add('${pad}end');
          break;
        case 'wait_until':
          final extras = <String>[
            if (p['timeoutMs'] != null && _int(p['timeoutMs'], 10000) != 10000)
              'timeout ${p['timeoutMs']}',
            if (p['intervalMs'] != null && _int(p['intervalMs'], 200) != 200)
              'interval ${p['intervalMs']}',
          ];
          lines.add([
            '${pad}wait_until ${_conditionText(p)}',
            ...extras,
          ].join(' '));
          break;
        case 'break':
          lines.add('${pad}break');
          break;
        case 'continue':
          lines.add('${pad}continue');
          break;
        case 'set':
          lines.add('${pad}set ${p['name'] ?? ''} ${p['value'] ?? ''}');
          break;
        case 'add':
          final delta = p['delta'] ?? 1;
          final text = delta is num && delta == delta.roundToDouble()
              ? '${delta.toInt()}'
              : '$delta';
          lines.add('${pad}add ${p['name'] ?? ''} $text');
          break;
        case 'log':
          lines.add('${pad}log ${p['message'] ?? ''}');
          break;
        case 'start_clicker':
          lines.add('${pad}start_clicker');
          break;
        case 'stop_clicker':
          lines.add('${pad}stop_clicker');
          break;
        case 'play_macro':
          lines.add('${pad}play_macro ${p['target'] ?? ''}');
          break;
        case 'play_script':
          lines.add('${pad}play_script ${p['target'] ?? ''}');
          break;
        case 'stop_all':
          lines.add('${pad}stop_all');
          break;
        case 'assert':
          final message = p['message'] ?? '';
          lines.add('${pad}assert ${_conditionText(p)}${message == '' ? '' : ' message $message'}');
          break;
        case 'click_image':
          final imageExtras = <String>[
            if (p['timeoutMs'] != null && _int(p['timeoutMs'], 5000) != 5000)
              'timeout ${p['timeoutMs']}',
            if ((p['threshold'] as num?) != null && (p['threshold'] as num) > 0)
              'threshold ${p['threshold']}',
            if (_int(p['offsetX']) != 0 || _int(p['offsetY']) != 0)
              'offset ${p['offsetX'] ?? 0} ${p['offsetY'] ?? 0}',
          ];
          lines.add(['${pad}click_image ${p['name'] ?? ''}', ...imageExtras].join(' '));
          break;
        case 'click_text':
          final textExtras = <String>[
            if (p['timeoutMs'] != null && _int(p['timeoutMs'], 5000) != 5000)
              'timeout ${p['timeoutMs']}',
          ];
          lines.add(['${pad}click_text ${p['text'] ?? ''}', ...textExtras].join(' '));
          break;
        case 'click_element':
          final elementExtras = <String>[
            if (p['timeoutMs'] != null && _int(p['timeoutMs'], 5000) != 5000)
              'timeout ${p['timeoutMs']}',
          ];
          lines.add(['${pad}click_element ${p['name'] ?? ''}', ...elementExtras].join(' '));
          break;
        case 'func_block':
          final params = (p['params'] ?? '').toString();
          lines.add('${pad}func ${p['name'] ?? ''}${params.isEmpty ? '' : ' $params'}');
          _formatCommands(_blockBody(p), indent + 1, lines);
          lines.add('${pad}end');
          break;
        case 'call':
          final args = (p['args'] ?? '').toString();
          lines.add('${pad}call ${p['name'] ?? ''}${args.isEmpty ? '' : ' $args'}');
          break;
        case 'return':
          final value = (p['value'] ?? '').toString();
          lines.add('${pad}return${value.isEmpty ? '' : ' $value'}');
          break;
        case 'calc':
          lines.add('${pad}calc ${p['name'] ?? ''} ${p['expr'] ?? ''}');
          break;
      }
    }
  }

  static void _formatIf(
    ScriptCommand cmd,
    int indent,
    List<String> lines, {
    required String keyword,
    bool terminalEnd = true,
  }) {
    final pad = '  ' * indent;
    final p = cmd.params;
    lines.add('$pad$keyword ${_conditionText(p)}');
    _formatCommands(_blockBody(p), indent + 1, lines);
    final alt = _altBody(p);
    if (alt.length == 1 && alt.first.action == 'if_block') {
      _formatIf(alt.first, indent, lines,
          keyword: 'elseif', terminalEnd: false);
    } else if (alt.isNotEmpty) {
      lines.add('${pad}else');
      _formatCommands(alt, indent + 1, lines);
    }
    if (terminalEnd) lines.add('${pad}end');
  }

  static String _conditionText(Map<String, dynamic> params) {
    final raw = params['condition'];
    if (raw is! Map) return '';
    return ScriptCondition.fromJson(raw.cast<String, dynamic>()).format();
  }

  static int _int(Object? value, [int fallback = 0]) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static List<ScriptCommand> _altBody(Map<String, dynamic> p) {
    final body = p['altBody'];
    if (body is! List) return const [];
    return body
        .whereType<Map>()
        .map((e) => ScriptCommand.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  static List<ScriptCommand> _blockBody(Map<String, dynamic> p) {
    final body = p['body'];
    if (body is! List) return const [];
    return body
        .whereType<Map>()
        .map((e) => ScriptCommand.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  static List<ScriptCommand> parseScript(String text) {
    final root = <ScriptCommand>[];
    final stack = <_BlockFrame>[];

    void emit(ScriptCommand cmd) {
      if (stack.isEmpty) {
        root.add(cmd);
      } else {
        final frame = stack.last;
        if (frame.kind == 'if') {
          frame.branches.last.body.add(cmd);
        } else {
          frame.body.add(cmd);
        }
      }
    }

    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('//') || trimmed.startsWith('#')) continue;

      final parts = trimmed.split(RegExp(r'\s+'));
      final action = parts[0].toLowerCase();

      if (action == 'end') {
        if (stack.isNotEmpty) {
          final frame = stack.removeLast();
          if (frame.kind == 'repeat') {
            emit(ScriptCommand('repeat_block', {
              'count': frame.count,
              'body': frame.body.map((c) => c.toJson()).toList(),
            }));
          } else if (frame.kind == 'while') {
            emit(ScriptCommand('while_block', {
              if (frame.condition != null) 'condition': frame.condition,
              'body': frame.body.map((c) => c.toJson()).toList(),
            }));
          } else if (frame.kind == 'func') {
            emit(ScriptCommand('func_block', {
              'name': frame.funcName ?? '',
              'params': frame.funcParams ?? '',
              'body': frame.body.map((c) => c.toJson()).toList(),
            }));
          } else {
            final built = _buildIf(frame);
            if (built != null) emit(built);
          }
        }
        continue;
      }

      switch (action) {
        case 'click':
          if (parts.length >= 3) {
            final extras = parts.length > 4 ? parts.sublist(4) : const <String>[];
            int? holdMs;
            for (final extra in extras) {
              final parsed = int.tryParse(extra);
              if (parsed != null && parsed > 0) {
                holdMs = parsed;
                break;
              }
            }
            emit(ScriptCommand('click', {
              'x': int.tryParse(parts[1]) ?? 0,
              'y': int.tryParse(parts[2]) ?? 0,
              'button': parts.length > 3 ? parts[3] : 'left',
              if (holdMs != null) 'holdMs': holdMs,
              if (extras.contains('double')) 'doubleClick': true,
            }));
          }
          break;
        case 'mousedown':
        case 'mouseup':
          if (parts.length >= 3) {
            emit(ScriptCommand(action, {
              'x': int.tryParse(parts[1]) ?? 0,
              'y': int.tryParse(parts[2]) ?? 0,
              'button': parts.length > 3 ? parts[3] : 'left',
            }));
          }
          break;
        case 'key':
        case 'keydown':
        case 'keyup':
          if (parts.length >= 2) {
            emit(ScriptCommand(action, {'key': parts[1]}));
          }
          break;
        case 'delay':
          if (parts.length >= 2) {
            emit(ScriptCommand('delay', {'ms': int.tryParse(parts[1]) ?? 100}));
          }
          break;
        case 'move':
          if (parts.length >= 3) {
            emit(ScriptCommand('move', {
              'x': int.tryParse(parts[1]) ?? 0,
              'y': int.tryParse(parts[2]) ?? 0,
            }));
          }
          break;
        case 'moveby':
          if (parts.length >= 3) {
            emit(ScriptCommand('moveby', {
              'dx': int.tryParse(parts[1]) ?? 0,
              'dy': int.tryParse(parts[2]) ?? 0,
            }));
          }
          break;
        case 'drag':
        case 'swipe':
          if (parts.length >= 5) {
            final fallback = action == 'drag' ? 300 : 200;
            emit(ScriptCommand(action, {
              'x': int.tryParse(parts[1]) ?? 0,
              'y': int.tryParse(parts[2]) ?? 0,
              'endX': int.tryParse(parts[3]) ?? 0,
              'endY': int.tryParse(parts[4]) ?? 0,
              'durationMs': parts.length > 5 ? int.tryParse(parts[5]) ?? fallback : fallback,
            }));
          }
          break;
        case 'longpress':
          if (parts.length >= 3) {
            emit(ScriptCommand('longpress', {
              'x': int.tryParse(parts[1]) ?? 0,
              'y': int.tryParse(parts[2]) ?? 0,
              'durationMs': parts.length > 3 ? int.tryParse(parts[3]) ?? 1000 : 1000,
            }));
          }
          break;
        case 'scroll':
          if (parts.length >= 3) {
            emit(ScriptCommand('scroll', {
              'dx': double.tryParse(parts[1]) ?? 0,
              'dy': double.tryParse(parts[2]) ?? 0,
            }));
          }
          break;
        case 'type':
          if (parts.length >= 2) {
            var delay = 30;
            var end = parts.length;
            if (parts.length >= 3) {
              final parsedDelay = int.tryParse(parts.last);
              if (parsedDelay != null) {
                delay = parsedDelay;
                end = parts.length - 1;
              }
            }
            emit(ScriptCommand('type', {
              'text': parts.sublist(1, end).join(' '),
              'delayMs': delay,
            }));
          }
          break;
        case 'repeat':
          if (parts.length >= 2) {
            final count = (int.tryParse(parts[1]) ?? 1).clamp(1, maxRepeatCount);
            if (stack.length >= _maxRepeatDepth) {
              emit(ScriptCommand('repeat', {'count': count}));
            } else {
              final frame = _BlockFrame('repeat', count: count);
              stack.add(frame);
            }
          }
          break;
        case 'if':
        case 'while':
          final parsed = ScriptCondition.parse(parts, 1);
          if (parsed == null || stack.length >= _maxRepeatDepth) break;
          if (action == 'if') {
            final frame = _BlockFrame('if');
            frame.branches.add(_IfBranch(parsed.$1.toJson()));
            stack.add(frame);
          } else {
            stack.add(_BlockFrame('while', condition: parsed.$1.toJson()));
          }
          break;
        case 'elseif':
          if (stack.isEmpty || stack.last.kind != 'if') break;
          final parsed = ScriptCondition.parse(parts, 1);
          if (parsed == null) break;
          stack.last.branches.add(_IfBranch(parsed.$1.toJson()));
          break;
        case 'else':
          if (stack.isNotEmpty && stack.last.kind == 'if') {
            stack.last.branches.add(_IfBranch(null));
          }
          break;
        case 'wait_until':
          final parsed =
              ScriptCondition.parse(parts, 1, stopAt: {'timeout', 'interval'});
          if (parsed == null) break;
          var timeoutMs = 10000;
          var intervalMs = 200;
          for (var i = parsed.$2; i + 1 < parts.length; i += 2) {
            final key = parts[i].toLowerCase();
            if (key == 'timeout') {
              timeoutMs = int.tryParse(parts[i + 1]) ?? timeoutMs;
            } else if (key == 'interval') {
              intervalMs = int.tryParse(parts[i + 1]) ?? intervalMs;
            }
          }
          emit(ScriptCommand('wait_until', {
            'condition': parsed.$1.toJson(),
            'timeoutMs': timeoutMs,
            'intervalMs': intervalMs,
          }));
          break;
        case 'break':
          emit(const ScriptCommand('break', {}));
          break;
        case 'continue':
          emit(const ScriptCommand('continue', {}));
          break;
        case 'set':
          if (parts.length >= 2) {
            emit(ScriptCommand('set', {
              'name': parts[1],
              'value': parts.length > 2 ? parts.sublist(2).join(' ') : '',
            }));
          }
          break;
        case 'add':
          if (parts.length >= 2) {
            final raw = parts.length > 2 ? parts[2] : '1';
            emit(ScriptCommand('add', {
              'name': parts[1],
              'delta': double.tryParse(raw) ?? raw,
            }));
          }
          break;
        case 'log':
          emit(ScriptCommand('log', {
            'message': parts.length > 1 ? parts.sublist(1).join(' ') : '',
          }));
          break;
        case 'start_clicker':
          emit(const ScriptCommand('start_clicker', {}));
          break;
        case 'stop_clicker':
          emit(const ScriptCommand('stop_clicker', {}));
          break;
        case 'stop_all':
          emit(const ScriptCommand('stop_all', {}));
          break;
        case 'play_macro':
        case 'play_script':
          if (parts.length >= 2) {
            emit(ScriptCommand(action, {'target': parts.sublist(1).join(' ')}));
          }
          break;
        case 'assert':
          final parsed = ScriptCondition.parse(parts, 1, stopAt: {'message'});
          if (parsed == null) break;
          final message = parsed.$2 < parts.length &&
                  parts[parsed.$2].toLowerCase() == 'message'
              ? parts.sublist(parsed.$2 + 1).join(' ')
              : '';
          emit(ScriptCommand('assert', {
            'condition': parsed.$1.toJson(),
            'message': message,
          }));
          break;
        case 'click_image':
          if (parts.length >= 2) {
            final params = <String, dynamic>{'name': parts[1]};
            for (var i = 2; i < parts.length; i++) {
              final key = parts[i].toLowerCase();
              if (key == 'timeout' && i + 1 < parts.length) {
                params['timeoutMs'] = int.tryParse(parts[i + 1]) ?? 5000;
                i++;
              } else if (key == 'threshold' && i + 1 < parts.length) {
                params['threshold'] = double.tryParse(parts[i + 1]) ?? 0;
                i++;
              } else if (key == 'offset' && i + 2 < parts.length) {
                params['offsetX'] = int.tryParse(parts[i + 1]) ?? 0;
                params['offsetY'] = int.tryParse(parts[i + 2]) ?? 0;
                i += 2;
              }
            }
            emit(ScriptCommand('click_image', params));
          }
          break;
        case 'click_text':
          if (parts.length >= 2) {
            var timeoutMs = 5000;
            var end = parts.length;
            for (var i = 1; i + 1 < parts.length; i++) {
              if (parts[i].toLowerCase() == 'timeout') {
                timeoutMs = int.tryParse(parts[i + 1]) ?? timeoutMs;
                end = i;
                break;
              }
            }
            emit(ScriptCommand('click_text', {
              'text': parts.sublist(1, end).join(' '),
              'timeoutMs': timeoutMs,
            }));
          }
          break;
        case 'click_element':
          if (parts.length >= 2) {
            var timeoutMs = 5000;
            final nameParts = <String>[];
            for (var i = 1; i < parts.length; i++) {
              if (parts[i].toLowerCase() == 'timeout' && i + 1 < parts.length) {
                timeoutMs = int.tryParse(parts[i + 1]) ?? timeoutMs;
                i++;
              } else {
                nameParts.add(parts[i]);
              }
            }
            emit(ScriptCommand('click_element', {
              'name': nameParts.join(' '),
              'timeoutMs': timeoutMs,
            }));
          }
          break;
        case 'func':
          if (parts.length >= 2 && stack.length < _maxRepeatDepth) {
            stack.add(_BlockFrame('func'));
            stack.last.funcName = parts[1];
            stack.last.funcParams = parts.sublist(2).join(' ');
          }
          break;
        case 'call':
          if (parts.length >= 2) {
            emit(ScriptCommand('call', {
              'name': parts[1],
              'args': parts.sublist(2).join(' '),
            }));
          }
          break;
        case 'return':
          emit(ScriptCommand('return', {
            'value': parts.sublist(1).join(' '),
          }));
          break;
        case 'calc':
          if (parts.length >= 2) {
            emit(ScriptCommand('calc', {
              'name': parts[1],
              'expr': parts.sublist(2).join(' '),
            }));
          }
          break;
      }
    }

    while (stack.isNotEmpty) {
      final frame = stack.removeLast();
      if (frame.kind == 'repeat') {
        emit(ScriptCommand('repeat', {'count': frame.count}));
        for (final cmd in frame.body) {
          emit(cmd);
        }
      } else if (frame.kind == 'while') {
        emit(ScriptCommand('while_block', {
          if (frame.condition != null) 'condition': frame.condition,
          'body': frame.body.map((c) => c.toJson()).toList(),
        }));
      } else {
        final built = _buildIf(frame);
        if (built != null) emit(built);
      }
    }

    return root;
  }

  static ScriptCommand? _buildIf(_BlockFrame frame) {
    if (frame.branches.isEmpty) return null;
    List<ScriptCommand>? tail;
    for (var i = frame.branches.length - 1; i >= 0; i--) {
      final branch = frame.branches[i];
      if (branch.condition == null) {
        tail = branch.body;
      } else {
        tail = [
          ScriptCommand('if_block', {
            'condition': branch.condition,
            'body': branch.body.map((c) => c.toJson()).toList(),
            if (tail != null && tail.isNotEmpty)
              'altBody': tail.map((c) => c.toJson()).toList(),
          }),
        ];
      }
    }
    return tail != null && tail.isNotEmpty ? tail.first : null;
  }

  Future<void> run(ScriptModel script) async {
    if (_executor.isRunning) return;
    await RunHistoryService.instance.ensureLoaded();
    final startedAt = DateTime.now();
    final errors = <String>[];
    _executor.debugMode = false;

    final program = AutomationProgram(
      label: '脚本 "${script.name}"',
      kind: 'script',
      actions: AutomationCompiler.fromScript(script),
      config: script.config,
    );

    _executor.onStatusChanged = (status) {
      onStatusChanged?.call(switch (status) {
        ExecutionStatus.running => ScriptStatus.running,
        ExecutionStatus.paused => ScriptStatus.paused,
        ExecutionStatus.idle => ScriptStatus.idle,
      });
    };
    _executor.onProgress = (index, total) => onProgress?.call(index, total);
    _executor.onLog = (message) => onLog?.call(message);
    _executor.onError = (message) {
      errors.add(message);
      onError?.call(message);
    };

    onLog?.call('脚本 "${script.name}" 开始执行（${script.commands.length} 条命令）');
    await _executor.run(program);
    final failed = errors.isNotEmpty;
    String? shot;
    if (failed) {
      try {
        final size = await VisionService.instance.getScreenSize();
        shot = await VisionService.instance
            .saveScreenshot(0, 0, size?.width ?? 0, size?.height ?? 0);
      } catch (_) {}
    }
    await RunHistoryService.instance.add(RunRecord(
      name: script.name,
      startedAtMs: startedAt.millisecondsSinceEpoch,
      durationMs: DateTime.now().difference(startedAt).inMilliseconds,
      success: !failed,
      error: errors.join('；'),
      screenshot: shot,
    ));
  }

  Future<void> debugRun(ScriptModel script) async {
    if (_executor.isRunning) return;
    _debugIndex = 0;
    _debugVariables = {};
    _debugLogs.clear();

    final program = AutomationProgram(
      label: '脚本 "${script.name}"',
      kind: 'script',
      actions: AutomationCompiler.fromScript(script),
      config: script.config,
    );

    _executor.debugMode = true;
    _executor.onStatusChanged = (status) {
      onStatusChanged?.call(switch (status) {
        ExecutionStatus.running => ScriptStatus.running,
        ExecutionStatus.paused => ScriptStatus.paused,
        ExecutionStatus.idle => ScriptStatus.idle,
      });
      onDebugUpdate?.call();
    };
    _executor.onProgress = (index, total) => onProgress?.call(index, total);
    _executor.onDebugState = (index, vars) {
      _debugIndex = index;
      _debugVariables = vars;
      onDebugUpdate?.call();
    };
    _executor.onLog = (message) {
      _debugLogs.add(message);
      if (_debugLogs.length > 200) _debugLogs.removeAt(0);
      onLog?.call(message);
      onDebugUpdate?.call();
    };
    _executor.onError = (message) {
      _debugLogs.add('错误：$message');
      if (_debugLogs.length > 200) _debugLogs.removeAt(0);
      onError?.call(message);
      onDebugUpdate?.call();
    };
    _executor.debugStart();
    onLog?.call('调试 "${script.name}" 开始（${script.commands.length} 条命令）');
    await _executor.run(program);
    _executor.debugMode = false;
    onDebugUpdate?.call();
  }

  void pause() => _executor.pause();

  void resume() => _executor.resume();

  void stop() => _executor.stop();

  void dispose() {}
}

class _BlockFrame {
  final String kind;
  final int count;
  final Map<String, dynamic>? condition;
  final List<ScriptCommand> body = [];
  final List<_IfBranch> branches = [];
  String? funcName;
  String? funcParams;

  _BlockFrame(this.kind, {this.count = 1, this.condition});
}

class _IfBranch {
  final Map<String, dynamic>? condition;
  final List<ScriptCommand> body = [];

  _IfBranch(this.condition);
}
