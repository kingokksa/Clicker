import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../models/automation_action.dart';
import '../models/clicker_config.dart';
import '../models/execution_config.dart';
import '../models/script_condition.dart';
import 'platform/platform_input.dart';
import 'platform/windows_input.dart';
import 'plugin/plugin_manager.dart';
import 'sound_service.dart';

enum ExecutionStatus { idle, running, paused }

class AutomationProgram {
  final String label;
  final String kind;
  final List<AutomationAction> actions;
  final ExecutionConfig config;

  const AutomationProgram({
    required this.label,
    this.kind = 'automation',
    required this.actions,
    required this.config,
  });
}

class ActionExecutor {
  ActionExecutor(this._input);

  final PlatformInput _input;
  final Random _random = Random();

  ExecutionStatus _status = ExecutionStatus.idle;
  Completer<void>? _pauseCompleter;
  final Set<String> _activeLabels = {};

  int _steps = 0;
  final int _maxSteps = 200000;
  final int _maxRepeatDepth = 8;
  final int _maxNesting = 4;
  final int _maxRepeatCount = 100000;
  final int _maxLoopIterations = 100000;

  ExecutionConfig _config = ExecutionConfig.defaults;

  final Set<String> _heldKeys = {};
  final Set<String> _heldMouseButtons = {};

  void Function(ExecutionStatus status)? onStatusChanged;
  void Function(int index, int total)? onProgress;
  void Function(String message)? onLog;
  void Function(String message)? onError;

  ClickerConfig? Function()? getConfig;
  Future<void> Function()? doStartClicker;
  Future<void> Function()? doStopClicker;
  Future<void> Function()? doStopAll;
  AutomationProgram? Function(String target)? resolveMacro;
  AutomationProgram? Function(String target)? resolveScript;
  Future<bool> Function(ScriptCondition condition, Map<String, String> vars)?
      evaluateCondition;

  ExecutionStatus get status => _status;
  bool get isRunning => _status != ExecutionStatus.idle;
  bool get isPaused => _status == ExecutionStatus.paused;
  String get activeKind => _activeKind;
  String get activeLabel => _activeLabel;

  String _activeKind = '';
  String _activeLabel = '';

  Future<void> run(
    AutomationProgram program, {
    bool resetStatus = true,
  }) async {
    if (resetStatus && _status != ExecutionStatus.idle) return;
    if (resetStatus) {
      _steps = 0;
      _activeLabels.clear();
      _heldKeys.clear();
      _heldMouseButtons.clear();
      _setStatus(ExecutionStatus.running);
    }

    _config = program.config;
    if (resetStatus) {
      _activeKind = program.kind;
      _activeLabel = program.label;
    }
    _applyBackgroundMode(program.config);
    if (resetStatus) {
      await SoundService.playFor(getConfig?.call(),
          isStart: true, enabled: program.config.soundEnabled);
    }
    onLog?.call('${program.label} 开始执行（${program.actions.length} 条动作）');

    try {
      await _runProgram(program, 0);
    } catch (e) {
      onError?.call('执行出错: $e');
    }

    if (resetStatus) {
      _finish();
    }
  }

  Future<void> _runProgram(AutomationProgram program, int depth) async {
    if (depth > _maxNesting) {
      onError?.call('嵌套执行层级过深，已停止');
      return;
    }
    if (!_activeLabels.add(program.label)) {
      onError?.call('检测到循环调用：${program.label}');
      return;
    }

    final speedMultiplier = 1.0 / program.config.safeSpeed;
    final totalRepeats =
        program.config.repeatCount <= 0 ? null : program.config.repeatCount;
    final state = _RunState();

    for (int repeat = 0;
        (totalRepeats == null || repeat < totalRepeats) && _status != ExecutionStatus.idle;
        repeat++) {
      await _runActions(program.actions, state, speedMultiplier, depth);
    }

    _activeLabels.remove(program.label);
  }

  Future<void> _runActions(
    List<AutomationAction> actions,
    _RunState state,
    double speedMultiplier,
    int depth,
  ) async {
    for (int i = 0; i < actions.length; i++) {
      if (_status == ExecutionStatus.idle) return;
      if (_status == ExecutionStatus.paused) {
        await _waitResume();
        if (_status == ExecutionStatus.idle) return;
      }

      onProgress?.call(i + 1, actions.length);
      final action = actions[i];

      await _syncTo(action.atMs, state, speedMultiplier);
      if (_status == ExecutionStatus.idle) return;

      if (_input is WindowsInput && _input.isBackgroundMode) {
        if (!_input.isBackgroundWindowValid()) {
          onError?.call('目标窗口已关闭，已停止');
          stop();
          return;
        }
      }

      await _execute(action, state, speedMultiplier, depth);
      if (state.loopSignal != _LoopSignal.none) return;
    }
  }

  ScriptCondition? _conditionOf(AutomationAction action) {
    final raw = action.params['condition'];
    if (raw is! Map) return null;
    return ScriptCondition.fromJson(raw.cast<String, dynamic>());
  }

  Future<bool> _evaluate(ScriptCondition condition, _RunState state) async {
    final evaluator = evaluateCondition;
    if (evaluator == null) {
      onError?.call('当前环境不支持条件判断');
      return false;
    }
    try {
      return await evaluator(condition, state.variables);
    } catch (e) {
      onError?.call('条件判断出错: $e');
      return false;
    }
  }

  Future<void> _syncTo(int? atMs, _RunState state, double speedMultiplier) async {
    if (atMs == null) return;
    final target = (atMs * speedMultiplier).round();
    if (target > state.deadlineMs) {
      state.deadlineMs = target;
    }
    final remainMs = state.deadlineMs - state.clock.elapsedMilliseconds;
    if (remainMs > 0) {
      await _interruptibleDelay(_jitter(remainMs));
    } else {
      state.deadlineMs = state.clock.elapsedMilliseconds;
    }
  }

  Future<void> _execute(
    AutomationAction action,
    _RunState state,
    double speedMultiplier,
    int depth,
  ) async {
    _steps++;
    if (_steps > _maxSteps) {
      throw StateError('执行步数超过上限');
    }

    final isMobile = Platform.isAndroid || Platform.isIOS;

    switch (action.kind) {
      case ActionKind.click:
        final point = _offset(action.x, action.y);
        if (isMobile && action.button == 'longPress') {
          await _input.touchLongPress(
            x: point.$1,
            y: point.$2,
            durationMs: action.intParam('holdMs', 1000),
          );
        } else {
          await _input.mouseClick(
            x: point.$1,
            y: point.$2,
            button: action.button,
            doubleClick: action.params['doubleClick'] == true,
            holdMs: action.intParam('holdMs'),
          );
        }
        break;

      case ActionKind.mouseDown:
        if (isMobile && action.button == 'longPress') {
          await _input.touchLongPress(
            x: action.x,
            y: action.y,
            durationMs: action.intParam('holdMs', 1000),
          );
        } else {
          _heldMouseButtons.add(action.button);
          await _input.mouseDown(x: action.x, y: action.y, button: action.button);
        }
        break;

      case ActionKind.mouseUp:
        if (!(isMobile && action.button == 'longPress')) {
          _heldMouseButtons.remove(action.button);
          await _input.mouseUp(x: action.x, y: action.y, button: action.button);
        }
        break;

      case ActionKind.move:
        final point = _offset(action.x, action.y);
        await _input.mouseMove(point.$1, point.$2);
        break;

      case ActionKind.moveBy:
        await _input.mouseMoveBy(action.x, action.y);
        break;

      case ActionKind.drag:
        await _input.mouseDrag(
          startX: action.x,
          startY: action.y,
          endX: action.intParam('endX'),
          endY: action.intParam('endY'),
          durationMs: action.intParam('durationMs', 300),
        );
        break;

      case ActionKind.swipe:
        await _input.mouseSwipe(
          startX: action.x,
          startY: action.y,
          endX: action.intParam('endX'),
          endY: action.intParam('endY'),
          durationMs: action.intParam('durationMs', 200),
        );
        break;

      case ActionKind.longPress:
        final point = _offset(action.x, action.y);
        await _input.touchLongPress(
          x: point.$1,
          y: point.$2,
          durationMs: action.intParam('durationMs', 1000),
        );
        break;

      case ActionKind.scroll:
        await _input.mouseScroll(
          dx: action.doubleParam('dx'),
          dy: action.doubleParam('dy'),
        );
        break;

      case ActionKind.keyPress:
        if (action.key.isNotEmpty) {
          _heldKeys.add(action.key);
          await _input.keyPress(action.key);
        }
        break;

      case ActionKind.keyRelease:
        if (action.key.isNotEmpty) {
          _heldKeys.remove(action.key);
          await _input.keyRelease(action.key);
        }
        break;

      case ActionKind.keyTap:
        final key = action.key;
        if (key.isNotEmpty) {
          await _input.keyPress(key);
          await _interruptibleDelay(
              _jitter((action.intParam('holdMs', 30) * speedMultiplier).round()));
          await _input.keyRelease(key);
        }
        break;

      case ActionKind.type:
        await _input.keyType(
          action.stringParam('text'),
          delayMs: action.intParam('delayMs', 30),
        );
        break;

      case ActionKind.delay:
        await _interruptibleDelay(
            _jitter((action.ms * speedMultiplier).round()));
        break;

      case ActionKind.repeat:
        final count = action.intParam('count', 1).clamp(1, _maxRepeatCount);
        if (action.body.isEmpty) {
          for (int r = 0;
              r < count && _status != ExecutionStatus.idle;
              r++) {
            await _interruptibleDelay(_jitter((50 * speedMultiplier).round()));
          }
          break;
        }
        if (depth >= _maxRepeatDepth) {
          onError?.call('重复嵌套超过上限，已按单次执行');
          await _runActions(action.body, state, speedMultiplier, depth + 1);
          break;
        }
        for (int r = 0;
            r < count && _status != ExecutionStatus.idle;
            r++) {
          state.loopSignal = _LoopSignal.none;
          await _runActions(action.body, state, speedMultiplier, depth + 1);
          if (state.loopSignal == _LoopSignal.breakLoop) {
            state.loopSignal = _LoopSignal.none;
            break;
          }
          if (state.loopSignal == _LoopSignal.continueLoop) {
            state.loopSignal = _LoopSignal.none;
          }
        }
        break;

      case ActionKind.ifCond:
        final condition = _conditionOf(action);
        if (condition == null) {
          onError?.call('条件缺失，已跳过');
          break;
        }
        final matched = await _evaluate(condition, state);
        if (matched) {
          await _runActions(action.body, state, speedMultiplier, depth + 1);
        } else if (action.altBody.isNotEmpty) {
          await _runActions(action.altBody, state, speedMultiplier, depth + 1);
        }
        break;

      case ActionKind.whileCond:
        final condition = _conditionOf(action);
        if (condition == null) {
          onError?.call('条件缺失，已跳过');
          break;
        }
        var iterations = 0;
        while (_status != ExecutionStatus.idle &&
            iterations < _maxLoopIterations) {
          if (!await _evaluate(condition, state)) break;
          iterations++;
          state.loopSignal = _LoopSignal.none;
          await _runActions(action.body, state, speedMultiplier, depth + 1);
          if (state.loopSignal == _LoopSignal.breakLoop) {
            state.loopSignal = _LoopSignal.none;
            break;
          }
          state.loopSignal = _LoopSignal.none;
        }
        if (iterations >= _maxLoopIterations) {
          onError?.call('循环次数超过上限，已强制结束');
        }
        break;

      case ActionKind.waitUntil:
        final condition = _conditionOf(action);
        if (condition == null) {
          onError?.call('条件缺失，已跳过');
          break;
        }
        final timeoutMs = action.intParam('timeoutMs', 10000);
        final intervalMs = action.intParam('intervalMs', 200);
        final watch = Stopwatch()..start();
        while (_status != ExecutionStatus.idle) {
          if (await _evaluate(condition, state)) break;
          if (timeoutMs > 0 && watch.elapsedMilliseconds >= timeoutMs) {
            onError?.call('等待条件超时：${condition.describe()}');
            break;
          }
          await _interruptibleDelay(_jitter(intervalMs));
        }
        break;

      case ActionKind.breakLoop:
        state.loopSignal = _LoopSignal.breakLoop;
        break;

      case ActionKind.continueLoop:
        state.loopSignal = _LoopSignal.continueLoop;
        break;

      case ActionKind.setVar:
        state.variables[action.stringParam('name')] =
            action.stringParam('value');
        break;

      case ActionKind.addVar:
        final name = action.stringParam('name');
        final delta = action.params['delta'] ?? 1;
        final current = state.variables[name];
        final currentNum = double.tryParse(current ?? '0');
        final deltaNum = delta is num
            ? delta.toDouble()
            : double.tryParse('$delta');
        if (currentNum != null && deltaNum != null) {
          final sum = currentNum + deltaNum;
          state.variables[name] = sum == sum.roundToDouble()
              ? sum.toInt().toString()
              : sum.toString();
        } else {
          state.variables[name] = '${current ?? ''}$delta';
        }
        break;

      case ActionKind.log:
        onLog?.call(action.stringParam('message'));
        break;

      case ActionKind.startClicker:
        await doStartClicker?.call();
        break;

      case ActionKind.stopClicker:
        await doStopClicker?.call();
        break;

      case ActionKind.playMacro:
        final program = resolveMacro?.call(action.stringParam('target'));
        if (program == null) {
          onError?.call('未找到自动化：${action.stringParam('target')}');
          break;
        }
        await _runProgram(program, depth + 1);
        break;

      case ActionKind.playScript:
        final program = resolveScript?.call(action.stringParam('target'));
        if (program == null) {
          onError?.call('未找到脚本：${action.stringParam('target')}');
          break;
        }
        await _runProgram(program, depth + 1);
        break;

      case ActionKind.stopAll:
        await doStopAll?.call();
        break;
    }
  }

  (int, int) _offset(int x, int y) {
    final config = getConfig?.call();
    if (config == null || !config.randomOffsetEnabled || x < 0 || y < 0) {
      return (x, y);
    }
    final minPx = config.randomOffsetMinPx;
    final maxPx = config.randomOffsetMaxPx;
    final range = (maxPx - minPx + 1) > 0 ? maxPx - minPx + 1 : 1;
    final nx = x + (minPx + _random.nextInt(range)) * (_random.nextBool() ? 1 : -1);
    final ny = y + (minPx + _random.nextInt(range)) * (_random.nextBool() ? 1 : -1);
    return (nx, ny);
  }

  int _jitter(int ms) {
    if (ms <= 0) return ms;
    final config = getConfig?.call();
    if (config == null || !config.humanLikeEnabled) return ms;
    final variation = (ms * 0.4).round();
    var result = ms;
    if (variation > 0) {
      result += _random.nextInt(variation * 2 + 1) - variation;
    }
    if (config.humanLikeRandomPause &&
        _random.nextInt(100) < config.humanLikePauseChance) {
      final lo = config.humanLikePauseMinMs;
      final hi = config.humanLikePauseMaxMs;
      result += hi > lo ? lo + _random.nextInt(hi - lo + 1) : lo;
    }
    if (config.randomDelayMaxMs > 0) {
      final lo = min(config.randomDelayMinMs, config.randomDelayMaxMs);
      final hi = max(config.randomDelayMinMs, config.randomDelayMaxMs);
      result += lo + _random.nextInt(hi - lo + 1);
    }
    return result < 1 ? 1 : result;
  }

  Future<void> _interruptibleDelay(int ms) async {
    var remaining = ms;
    while (remaining > 0) {
      if (_status == ExecutionStatus.idle) return;
      if (_status == ExecutionStatus.paused) {
        await _waitResume();
        continue;
      }
      final chunk = remaining > 50 ? 50 : remaining;
      await Future.delayed(Duration(milliseconds: chunk));
      remaining -= chunk;
    }
  }

  Future<void> _waitResume() async {
    if (_status != ExecutionStatus.paused) return;
    _pauseCompleter ??= Completer<void>();
    await _pauseCompleter!.future;
    _pauseCompleter = null;
  }

  void _applyBackgroundMode(ExecutionConfig config) {
    if (_input is! WindowsInput) return;
    if (!config.backgroundMode ||
        !PluginManager.instance.isEnabled('background_execution')) {
      return;
    }
    var hwnd = config.backgroundTargetHwnd;
    if (hwnd == 0) {
      hwnd = getConfig?.call()?.targetHwnd ?? 0;
    }
    if (hwnd != 0) {
      _input.setBackgroundMode(true, hwnd: hwnd);
    }
  }

  void pause() {
    if (_status != ExecutionStatus.running) return;
    _setStatus(ExecutionStatus.paused);
  }

  void resume() {
    if (_status != ExecutionStatus.paused) return;
    _setStatus(ExecutionStatus.running);
    _pauseCompleter?.complete();
    _pauseCompleter = null;
  }

  void stop() {
    if (_status == ExecutionStatus.idle) return;
    _setStatus(ExecutionStatus.idle);
    _pauseCompleter?.complete();
    _pauseCompleter = null;
  }

  void _finish() {
    final wasRunning = _status != ExecutionStatus.idle;
    _setStatus(ExecutionStatus.idle);
    _activeLabels.clear();
    _activeKind = '';
    _activeLabel = '';
    _releaseAllKeys();
    if (wasRunning) {
      SoundService.playFor(getConfig?.call(),
          isStart: false, enabled: _config.soundEnabled);
      onLog?.call('执行完成');
    }
  }

  void _setStatus(ExecutionStatus status) {
    if (_status == status) return;
    _status = status;
    onStatusChanged?.call(status);
  }

  void _releaseAllKeys() {
    if (_input is WindowsInput) {
      _input.setBackgroundMode(false);
    }
    for (final key in _heldKeys.toList()) {
      _input.keyRelease(key);
    }
    _heldKeys.clear();
    const safetyKeys = [
      'Shift', 'Ctrl', 'Alt', 'Win',
      'Enter', 'Space', 'Tab', 'Escape', 'Backspace', 'Delete',
    ];
    for (final key in safetyKeys) {
      _input.keyRelease(key);
    }
    for (final button in _heldMouseButtons.toList()) {
      _input.mouseUp(x: -1, y: -1, button: button);
    }
    _heldMouseButtons.clear();
  }

  void dispose() {
    stop();
  }
}

class _RunState {
  final Stopwatch clock = Stopwatch()..start();
  int deadlineMs = 0;
  int loopSignal = _LoopSignal.none;
  final Map<String, String> variables = {};
}

class _LoopSignal {
  static const int none = 0;
  static const int breakLoop = 1;
  static const int continueLoop = 2;
}
