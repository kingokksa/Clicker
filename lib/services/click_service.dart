
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import '../models/clicker_config.dart';
import '../models/click_settings.dart';
import 'app_logger.dart';
import 'platform/platform_input.dart';
import 'platform/windows_input.dart';
import 'platform/android_input.dart';
import 'key_alias_service.dart';
import 'vision_service.dart';

void _playSystemSound() {
  if (!Platform.isWindows) return;
  final user32 = DynamicLibrary.open('user32.dll');
  final messageBeep = user32.lookupFunction<Int32 Function(Int32), int Function(int)>('MessageBeep');
  messageBeep(0);
}

void _playWavFile(String path) {
  if (!Platform.isWindows) return;
  final winmm = DynamicLibrary.open('winmm.dll');
  final playSound = winmm.lookupFunction<
      Int32 Function(Pointer<Utf16> pszSound, IntPtr hmod, Uint32 fdwSound),
      int Function(Pointer<Utf16> pszSound, int hmod, int fdwSound)
  >('PlaySoundW');
  final pathPtr = path.toNativeUtf16();
  try {
    playSound(pathPtr, 0, 0x00020000 | 0x0001 | 0x0002);
  } finally {
    calloc.free(pathPtr);
  }
}

Future<void> _playSound(SoundConfig config, {required bool isStart}) async {
  final enabled = isStart ? config.startEnabled : config.endEnabled;
  if (!enabled) return;

  final path = isStart ? config.startPath : config.endPath;
  if (path.isEmpty) {
    _playSystemSound();
  } else {
    try {
      final file = File(path);
      if (await file.exists()) {
        _playWavFile(path);
      } else {
        _playSystemSound();
      }
    } catch (_) {
      _playSystemSound();
    }
  }
}

enum ClickerStatus { idle, running, paused }

class ClickService {
  final PlatformInput _input;
  ClickerConfig _config = ClickerConfig();
  ClickerStatus _status = ClickerStatus.idle;

  static bool floatingPanelPaused = false;

  int _clickCount = 0;
  int _targetCount = 0;
  Timer? _timer;
  Timer? _uiUpdateTimer;
  Timer? _userPauseTimer;
  Timer? _durationTimer;
  DateTime? _startTime;
  Duration? _durationLimit;
  final Random _random = Random();
  int _nativeGeneration = 0;

  bool _bgRun = false;
  int _bgRunHwnd = 0;
  int _bgRunClientX = 0;
  int _bgRunClientY = 0;

  int _lastMoveX = -1;
  int _lastMoveY = -1;

  int _anchorX = -1;
  int _anchorY = -1;
  int _lastLandingX = -1;
  int _lastLandingY = -1;
  int _followX = -1;
  int _followY = -1;
  ClickSettings? _followSettings;

  Future<void> _resolveAnchor() async {
    if (!Platform.isWindows) return;
    final pos = await _readCursorPosition();
    if (pos == null) return;
    final (cx, cy) = pos;
    if (_anchorX < 0 || _anchorY < 0) {
      _anchorX = cx;
      _anchorY = cy;
    } else if (cx != _lastLandingX || cy != _lastLandingY) {
      _anchorX = cx;
      _anchorY = cy;
    }
  }

  Future<(int, int)?> _readCursorPosition() async {
    try {
      final pos = await _platformChannel.invokeMethod<Map>('getCursorPosition');
      final x = pos?['x'] as int?;
      final y = pos?['y'] as int?;
      if (x == null || y == null) return null;
      return (x, y);
    } catch (_) {
      return null;
    }
  }

  (int, int) _applyRandomOffset(int x, int y, [ClickSettings? settings]) {
    final offsetMin = settings?.randomOffsetMinPx ?? _config.randomOffsetMinPx;
    final offsetMax = settings?.randomOffsetMaxPx ?? _config.randomOffsetMaxPx;
    final range = (offsetMax - offsetMin + 1) > 0 ? offsetMax - offsetMin + 1 : 1;
    final nx = x +
        (offsetMin + _random.nextInt(range)) * (_random.nextBool() ? 1 : -1);
    final ny = y +
        (offsetMin + _random.nextInt(range)) * (_random.nextBool() ? 1 : -1);
    _lastLandingX = nx;
    _lastLandingY = ny;
    return (nx, ny);
  }

  static const _platformChannel = MethodChannel('com.clicker.pro/platform');
  bool _usingNativeClicker = false;

  static void _log(String msg) {
    AppLogger.instance.log('ClickService', msg);
  }

  void Function(ClickerStatus status, int count)? onStatusChanged;
  void Function(String message)? onError;
  void Function(bool following)? onFollowChanged;
  void Function(ClickerConfig config)? onConfigChanged;
  bool Function()? isHumanizeEnabled;
  bool Function()? isBackgroundEnabled;

  ClickService(this._input);

  bool get _humanizeOn => isHumanizeEnabled?.call() ?? true;
  bool get _backgroundOn => isBackgroundEnabled?.call() ?? true;

  ClickerStatus get status => _status;
  ClickerConfig get config => _config;
  int get clickCount => _clickCount;
  bool get isRunning => _status == ClickerStatus.running;

  bool get hasFollowTarget => _followX >= 0 && _followY >= 0;
  ClickSettings? get followSettings => _followSettings;
  int get followIntervalMs => _followSettings?.intervalMs ?? 200;

  void setFollowTarget(int x, int y, ClickSettings settings) {
    final wasFollowing = hasFollowTarget;
    _followX = x;
    _followY = y;
    _followSettings = settings;
    if (!wasFollowing) onFollowChanged?.call(true);
  }

  void clearFollowTarget() {
    final wasFollowing = hasFollowTarget;
    _followX = -1;
    _followY = -1;
    _followSettings = null;
    if (wasFollowing) onFollowChanged?.call(false);
  }

  void handleNativeClickerStopped(int count, {int? generation}) {
    if (generation != null && generation != _nativeGeneration) {
      _log('ignoring stale onFastClickerStopped (gen=$generation, current=$_nativeGeneration)');
      return;
    }
    _clickCount = count;
    _usingNativeClicker = false;
    _timer?.cancel();
    _timer = null;
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
    if (_status == ClickerStatus.running) {
      _status = ClickerStatus.idle;
      onStatusChanged?.call(_status, _clickCount);
    }
  }

  Future<int> _fetchNativeClickCount() async {
    try {
      final count = await _platformChannel.invokeMethod<int>('getClickCount');
      return count ?? _clickCount;
    } on PlatformException {
      return _clickCount;
    }
  }

  void updateConfig(ClickerConfig config) {
    _config = config;
  }

  Future<void> _resolveBackgroundTarget() async {
    _bgRun = false;
    _bgRunHwnd = 0;
    _bgRunClientX = 0;
    _bgRunClientY = 0;

    if (_backgroundOn &&
        _config.backgroundExecutionEnabled &&
        _config.targetHwnd != 0) {
      if (await _windowAlive(_config.targetHwnd)) {
        _bgRun = true;
        _bgRunHwnd = _config.targetHwnd;
        _bgRunClientX = _config.targetClientX;
        _bgRunClientY = _config.targetClientY;
        VisionService.instance.setCaptureWindow(_bgRunHwnd);
        return;
      }
      final found = await _findWindowByTitle(_config.targetWindowTitle);
      if (found != 0) {
        _bgRun = true;
        _bgRunHwnd = found;
        _bgRunClientX = _config.targetClientX;
        _bgRunClientY = _config.targetClientY;
        VisionService.instance.setCaptureWindow(_bgRunHwnd);
        onConfigChanged?.call(_config.copyWith(targetHwnd: found));
        _log('后台目标窗口已重建: $found');
        return;
      }
      VisionService.instance.setCaptureWindow(0);
      _log('后台目标窗口已关闭，改为前台输入');
      onConfigChanged?.call(_config.copyWith(
        backgroundExecutionEnabled: false,
        targetHwnd: 0,
        targetWindowTitle: '',
      ));
    }

    if (_config.clickWithoutMovingCursor &&
        _config.positionMode == PositionMode.fixed &&
        _config.clickMode != ClickMode.keyboard) {
      final at = await _windowAtPoint(_config.fixedX, _config.fixedY);
      if (at == null) {
        _log('不移动光标：该坐标下没有窗口，本次前台输入');
        return;
      }
      _bgRun = true;
      _bgRunHwnd = at.$1;
      _bgRunClientX = at.$2;
      _bgRunClientY = at.$3;
      _log('不移动光标：点击发给窗口 ${at.$1} (${at.$2}, ${at.$3})');
    }
  }

  Future<bool> _windowAlive(int hwnd) async {
    if (hwnd == 0) return false;
    try {
      return await _platformChannel.invokeMethod<bool>('isWindowAlive', [hwnd]) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<int> _findWindowByTitle(String title) async {
    if (title.isEmpty) return 0;
    try {
      final result = await _platformChannel.invokeMethod('enumerateWindows');
      if (result is List) {
        for (final item in result) {
          if (item is Map && (item['title'] as String?) == title) {
            return item['hwnd'] as int;
          }
        }
      }
    } catch (_) {}
    return 0;
  }

  Future<(int, int, int)?> _windowAtPoint(int x, int y) async {
    if (x < 0 || y < 0) return null;
    try {
      final result =
          await _platformChannel.invokeMethod<Map>('windowAtPoint', [x, y]);
      final hwnd = result?['hwnd'] as int?;
      if (hwnd == null || hwnd == 0) return null;
      return (hwnd, (result?['clientX'] as int?) ?? 0,
          (result?['clientY'] as int?) ?? 0);
    } catch (_) {
      return null;
    }
  }

  Future<void> start({Duration? durationOverride}) async {
    if (_status == ClickerStatus.running) return;
    _userPauseTimer?.cancel();
    _userPauseTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
    _durationLimit = null;
    if (_input is WindowsInput) {
      await _resolveBackgroundTarget();
    }
    final isBackgroundMode = _bgRun;
    if (!_config.autoClickEnabled && !isBackgroundMode) {
      onError?.call('自动连点功能未启用，请在功能管理中开启');
      return;
    }

    if (Platform.isAndroid && _input is AndroidInput) {
      final enabled = await (_input).isAccessibilityServiceEnabled();
      if (!enabled) {
        onError?.call('无障碍服务未开启，请在系统设置中开启');
        await (_input).openAccessibilitySettings();
        return;
      }
    }

    _clickCount = 0;
    _startTime = DateTime.now();
    _lastMoveX = -1;
    _lastMoveY = -1;
    _anchorX = -1;
    _anchorY = -1;
    _lastLandingX = -1;
    _lastLandingY = -1;
    floatingPanelPaused = false;

    switch (hasFollowTarget ? ClickRepeatMode.infinite : _config.repeatMode) {
      case ClickRepeatMode.count:
        _targetCount = _config.repeatCount;
        break;
      case ClickRepeatMode.duration:
        _targetCount = -1;
        _durationLimit = Duration(seconds: _config.durationSeconds);
        break;
      case ClickRepeatMode.infinite:
        _targetCount = -1;
        break;
    }
    if (hasFollowTarget) _durationLimit = null;
    if (durationOverride != null && !hasFollowTarget) {
      _targetCount = -1;
      _durationLimit = durationOverride;
    }

    _status = ClickerStatus.running;
    _startUiUpdateTimer();
    if (_durationLimit != null) {
      _durationTimer = Timer(_durationLimit!, () {
        if (_status == ClickerStatus.running) stop();
      });
    }

    if (_input is WindowsInput && _bgRun) {
      (_input).setBackgroundMode(
        true,
        hwnd: _bgRunHwnd,
        x: _bgRunClientX,
        y: _bgRunClientY,
      );
    }

    onStatusChanged?.call(_status, _clickCount);
    _log('start: interval=${_config.intervalMs}ms, mode=${_config.clickMode.name}, repeat=${_config.repeatMode.name}');

    if (_config.soundFeedbackEnabled) {
      final soundConfig = _config.clickMode == ClickMode.keyboard
          ? _config.soundFeedbackKey
          : _config.soundFeedbackClick;
      _playSound(soundConfig, isStart: true);
    }

    _scheduleClick();
  }

  void _startUiUpdateTimer() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_status == ClickerStatus.running) {
        if (_usingNativeClicker) {
          _fetchNativeClickCount().then((count) {
            _clickCount = count;
          });
        }
        onStatusChanged?.call(_status, _clickCount);
      }
    });
  }

  void _scheduleClick({Stopwatch? prevActionElapsed}) {
    if (_status != ClickerStatus.running) return;

    final baseUs = ((hasFollowTarget ? followIntervalMs : _config.intervalMs) * 1000).round();

    final wantsRandom = !hasFollowTarget &&
        _humanizeOn &&
        (_config.randomDelayMinMs > 0 ||
            _config.randomDelayMaxMs > 0 ||
            _config.randomOffsetEnabled);
    final wantsSequence = !hasFollowTarget && _config.clickType == ClickType.sequence;
    // 原生只实现了重复/按住/组合键三种按键动作，序列与自动打字必须走 Dart
    final nativeKeyboardOk = _config.clickMode != ClickMode.keyboard ||
        _config.keyActionMode == KeyActionMode.repeat ||
        _config.keyActionMode == KeyActionMode.hold ||
        _config.keyActionMode == KeyActionMode.combo;
    final useNative = baseUs <= 50000 &&
        Platform.isWindows &&
        !wantsRandom &&
        !wantsSequence &&
        !hasFollowTarget &&
        !_usesMouseAlias &&
        nativeKeyboardOk;

    if (useNative) {
      _log('using native fast clicker (base=${baseUs}us)');
      _startNativeFastClicker();
      return;
    }

    int delayUs;
    try {
      delayUs = _getDelayUs();
    } catch (_) {
      delayUs = baseUs;
    }

    if (prevActionElapsed != null) {
      final elapsedUs = prevActionElapsed.elapsed.inMicroseconds;
      delayUs = (delayUs - elapsedUs).clamp(0, delayUs);
    }

    _log('using Dart timer mode (delay=${delayUs}us${prevActionElapsed != null ? ', compensated ${prevActionElapsed.elapsed.inMilliseconds}ms' : ''})');

    _timer = Timer(Duration(microseconds: delayUs), () async {
      if (_status != ClickerStatus.running) return;
      if (floatingPanelPaused) {
        _timer = Timer(const Duration(milliseconds: 50), () {
          if (_status == ClickerStatus.running) _scheduleClick();
        });
        return;
      }
      final actionElapsed = Stopwatch()..start();
      try {
        await _performAction();
      } catch (e) {
        _log('action error: $e');
      }
      actionElapsed.stop();
      if (_status != ClickerStatus.running) return;
      _clickCount++;
      if (_shouldStop()) { stop(); return; }
      _scheduleClick(prevActionElapsed: actionElapsed);
    });
  }

  void _startNativeFastClicker() {
    _usingNativeClicker = true;
    _nativeGeneration++;
    final myGen = _nativeGeneration;
    _log('starting native clicker, dart gen=$myGen');
    int x = _config.positionMode == PositionMode.fixed ? _config.fixedX : -1;
    int y = _config.positionMode == PositionMode.fixed ? _config.fixedY : -1;
    int button = _config.mouseButton == MouseButton.right ? 1
        : (_config.mouseButton == MouseButton.middle ? 2
        : (_config.mouseButton == MouseButton.x1 ? 3
        : (_config.mouseButton == MouseButton.x2 ? 4
        : (_config.mouseButton == MouseButton.scrollUp ? 5
        : (_config.mouseButton == MouseButton.scrollDown ? 6 : 0)))));
    int targetCount = _targetCount > 0 ? _targetCount : -1;
    int intervalUs = (_config.intervalMs * 1000).round();
    if (intervalUs < 1000) intervalUs = 1000;

    try {
      final bgMode = _bgRun;
      final hwnd = _bgRunHwnd;
      final cx = _bgRunClientX;
      final cy = _bgRunClientY;

      final isKeyboard = _config.clickMode == ClickMode.keyboard;
      int keyVk = 0;
      int keyActionMode = 0;
      List<int> comboKeys = [];

      if (isKeyboard) {
        keyVk = _keyToVk(_config.keyToRepeat);
        switch (_config.keyActionMode) {
          case KeyActionMode.repeat:
            keyActionMode = 0;
            break;
          case KeyActionMode.hold:
            keyActionMode = 1;
            break;
          case KeyActionMode.combo:
            keyActionMode = 2;
            comboKeys = _config.comboKeys.map((k) => _keyToVk(k)).toList();
            break;
          default:
            keyActionMode = 0;
        }
      }

      _platformChannel.invokeMethod<int>('startFastClicker', [
        intervalUs, x, y, button, targetCount,
        bgMode, hwnd, cx, cy,
        isKeyboard, keyVk, keyActionMode,
        ...comboKeys,
        myGen,
      ]).then((gen) {
        _log('native clicker started, cpp gen=$gen');
      });
    } on PlatformException catch (e) {
      _usingNativeClicker = false;
      onError?.call('原生点击器启动失败: ${e.message}');
      stop();
    }
  }

  bool get _usesMouseAlias {
    if (_config.clickMode != ClickMode.keyboard) return false;
    final svc = KeyAliasService.instance;
    if (KeyAliasService.isMouseKey(svc.resolve(_config.keyToRepeat))) return true;
    for (final key in _config.comboKeys) {
      if (KeyAliasService.isMouseKey(svc.resolve(key))) return true;
    }
    for (final item in _config.keySequence) {
      if (KeyAliasService.isMouseKey(svc.resolve(item.key))) return true;
    }
    return false;
  }

  static int _keyToVk(String key) {
    const vkMap = <String, int>{
      'enter': 0x0D, 'tab': 0x09, 'escape': 0x1B, 'backspace': 0x08,
      'space': 0x20, 'left': 0x25, 'right': 0x27, 'up': 0x26, 'down': 0x28,
      'shift': 0x10, 'ctrl': 0x11, 'alt': 0x12, 'delete': 0x2E, 'insert': 0x2D,
      'home': 0x24, 'end': 0x23, 'pageup': 0x21, 'pagedown': 0x22,
      'printscreen': 0x2C, 'scrolllock': 0x91, 'pause': 0x13,
      'capslock': 0x14, 'numlock': 0x90, 'win': 0x5B, 'apps': 0x5D,
      'f1': 0x70, 'f2': 0x71, 'f3': 0x72, 'f4': 0x73, 'f5': 0x74,
      'f6': 0x75, 'f7': 0x76, 'f8': 0x77, 'f9': 0x78, 'f10': 0x79,
      'f11': 0x7A, 'f12': 0x7B, 'f13': 0x7C, 'f14': 0x7D, 'f15': 0x7E,
      'f16': 0x7F, 'f17': 0x80, 'f18': 0x81, 'f19': 0x82, 'f20': 0x83,
      'f21': 0x84, 'f22': 0x85, 'f23': 0x86, 'f24': 0x87,
      '0': 0x30, '1': 0x31, '2': 0x32, '3': 0x33, '4': 0x34,
      '5': 0x35, '6': 0x36, '7': 0x37, '8': 0x38, '9': 0x39,
      'a': 0x41, 'b': 0x42, 'c': 0x43, 'd': 0x44, 'e': 0x45,
      'f': 0x46, 'g': 0x47, 'h': 0x48, 'i': 0x49, 'j': 0x4A,
      'k': 0x4B, 'l': 0x4C, 'm': 0x4D, 'n': 0x4E, 'o': 0x4F,
      'p': 0x50, 'q': 0x51, 'r': 0x52, 's': 0x53, 't': 0x54,
      'u': 0x55, 'v': 0x56, 'w': 0x57, 'x': 0x58, 'y': 0x59, 'z': 0x5A,
      'multiply': 0x6A, 'add': 0x6B, 'subtract': 0x6D,
      'decimal': 0x6E, 'divide': 0x6F,
    };
    final resolved = KeyAliasService.instance.resolve(key);
    final lower = resolved.toLowerCase();
    if (vkMap.containsKey(lower)) return vkMap[lower]!;
    if (resolved.length == 1) return resolved.toUpperCase().codeUnitAt(0);
    return 0;
  }

  int _getDelayUs() {
    final following = hasFollowTarget;
    final fs = _followSettings;
    final baseMs = following ? (fs?.intervalMs ?? 200) : _config.intervalMs;
    final baseUs = (baseMs * 1000).round().clamp(1, 1 << 30).toInt();
    var delay = baseUs;

    final humanLike = _humanizeOn &&
        (following ? (fs?.humanLikeEnabled ?? false) : _config.humanLikeEnabled);
    if (humanLike) {
      final variation = (baseUs * 0.4).round();
      if (variation > 0) {
        delay += _random.nextInt(variation * 2 + 1) - variation;
      }

      final pauseEnabled = following ? (fs?.humanLikeRandomPause ?? false) : _config.humanLikeRandomPause;
      final pauseChance = following ? (fs?.humanLikePauseChance ?? 0) : _config.humanLikePauseChance;
      final pauseLo = following ? (fs?.humanLikePauseMinMs ?? 0) : _config.humanLikePauseMinMs;
      final pauseHi = following ? (fs?.humanLikePauseMaxMs ?? 0) : _config.humanLikePauseMaxMs;
      if (pauseEnabled && _random.nextInt(100) < pauseChance) {
        final pauseMs = pauseHi > pauseLo ? pauseLo + _random.nextInt(pauseHi - pauseLo + 1) : pauseLo;
        delay += pauseMs * 1000;
      }
    }

    final delayEnabled =
        _humanizeOn && (following ? (fs?.randomDelayEnabled ?? false) : true);
    final lo = following ? (fs?.randomDelayMinMs ?? 0) : _config.randomDelayMinMs;
    final hi = following ? (fs?.randomDelayMaxMs ?? 0) : _config.randomDelayMaxMs;
    if (delayEnabled && lo > 0 && hi > 0) {
      final mn = lo < hi ? lo : hi;
      final mx = lo < hi ? hi : lo;
      final randomExtraMs = mn + _random.nextInt(mx - mn + 1);
      delay += randomExtraMs * 1000;
    }
    return delay < 1 ? 1 : delay;
  }

  Future<void> _performAction() async {
    if (floatingPanelPaused) return;
    if (hasFollowTarget) {
      await _performMouseClick();
      return;
    }
    if (_config.clickMode == ClickMode.keyboard) {
      await _performKeyAction();
    } else if (_config.clickMode == ClickMode.touch) {
      await _performTouchAction();
    } else {
      if (_config.clickType == ClickType.drag) {
        await _input.mouseDrag(
          startX: _config.dragStartX, startY: _config.dragStartY,
          endX: _config.dragEndX, endY: _config.dragEndY,
          durationMs: _config.swipeDurationMs,
        );
      } else if (_config.clickType == ClickType.swipe) {
        await _input.mouseSwipe(
          startX: _config.swipeStartX, startY: _config.swipeStartY,
          endX: _config.swipeEndX, endY: _config.swipeEndY,
          durationMs: _config.swipeDurationMs,
        );
      } else if (_config.clickType == ClickType.sequence) {
        await _performMouseSequence();
      } else {
        await _performMouseClick();
      }
    }
  }

  Future<void> _performTouchAction() async {
    int x, y;
    if (_config.positionMode == PositionMode.fixed ||
        _config.positionMode == PositionMode.pick) {
      x = _config.fixedX;
      y = _config.fixedY;
    } else {
      if (Platform.isAndroid || Platform.isIOS) {
        try {
          final size = await _input.getScreenSize();
          x = size.width ~/ 2;
          y = size.height ~/ 2;
        } catch (_) {
          x = 540;
          y = 960;
        }
      } else {
        x = -1;
        y = -1;
      }
    }

    if (_humanizeOn &&
        _config.randomOffsetEnabled &&
        x >= 0 && y >= 0 &&
        (_config.touchAction == TouchAction.tap ||
            _config.touchAction == TouchAction.longPress)) {
      final p = _applyRandomOffset(x, y);
      x = p.$1;
      y = p.$2;
    }

    switch (_config.touchAction) {
      case TouchAction.tap:
        await _input.mouseClick(x: x, y: y, button: 'left', holdMs: _config.clickHoldMs);
        break;
      case TouchAction.longPress:
        await _input.touchLongPress(
          x: x, y: y,
          durationMs: _config.longPressDurationMs,
        );
        break;
      case TouchAction.drag:
        await _input.touchDrag(
          startX: _config.dragStartX, startY: _config.dragStartY,
          endX: _config.dragEndX, endY: _config.dragEndY,
          durationMs: _config.swipeDurationMs,
        );
        break;
      case TouchAction.swipe:
        await _input.touchSwipe(
          startX: _config.swipeStartX, startY: _config.swipeStartY,
          endX: _config.swipeEndX, endY: _config.swipeEndY,
          durationMs: _config.swipeDurationMs,
        );
        break;
    }
  }

  Future<void> _moveMouseBezier(int targetX, int targetY) async {
    int srcX = -1, srcY = -1;
    if (Platform.isWindows) {
      try {
        final pos = await _platformChannel.invokeMethod<Map>('getCursorPosition');
        srcX = pos?['x'] as int? ?? -1;
        srcY = pos?['y'] as int? ?? -1;
      } catch (_) {}
    }
    if (srcX < 0 || srcY < 0) {
      await _input.mouseMove(targetX, targetY);
      return;
    }
    final dx = targetX - srcX;
    final dy = targetY - srcY;
    final dist = sqrt((dx * dx + dy * dy).toDouble());
    if (dist < 8.0) {
      await _input.mouseMove(targetX, targetY);
      return;
    }
    final cpX = (srcX + targetX) / 2.0 + (_random.nextInt(61) - 30);
    final cpY = (srcY + targetY) / 2.0 + (_random.nextInt(61) - 30);
    final steps = (dist / 2.5).clamp(12, 40).toInt();
    for (var i = 1; i <= steps; i++) {
      if (_status != ClickerStatus.running) return;
      final t = i / steps;
      final u = 1.0 - t;
      final x = (u * u * srcX + 2 * u * t * cpX + t * t * targetX).round();
      final y = (u * u * srcY + 2 * u * t * cpY + t * t * targetY).round();
      await _input.mouseMove(x, y);
      await Future.delayed(const Duration(milliseconds: 5));
    }
    await _input.mouseMove(targetX, targetY);
  }

  Future<void> _performMouseClick() async {
    final bool following = hasFollowTarget;
    final fs = _followSettings;
    int x = following
        ? _followX
        : (_config.positionMode == PositionMode.fixed ||
                _config.positionMode == PositionMode.pick
            ? _config.fixedX
            : -1);
    int y = following
        ? _followY
        : (_config.positionMode == PositionMode.fixed ||
                _config.positionMode == PositionMode.pick
            ? _config.fixedY
            : -1);

    if (!following && _humanizeOn && x < 0 && y < 0 && _config.randomOffsetEnabled) {
      await _resolveAnchor();
      x = _anchorX;
      y = _anchorY;
    }

    final int targetX = x;
    final int targetY = y;
    final bool hasFixedTarget = following ||
        _config.positionMode == PositionMode.fixed ||
        _config.positionMode == PositionMode.pick;

    final humanLike = _humanizeOn &&
        (following ? (fs?.humanLikeEnabled ?? false) : _config.humanLikeEnabled);
    final bezier = _humanizeOn &&
        (following ? (fs?.humanLikeBezierCurve ?? false) : _config.humanLikeBezierCurve);
    if (!_bgRun && hasFixedTarget && humanLike && bezier && targetX >= 0 && targetY >= 0) {
      if (_lastMoveX != targetX || _lastMoveY != targetY) {
        await _moveMouseBezier(targetX, targetY);
        _lastMoveX = targetX;
        _lastMoveY = targetY;
      }
    }

    final offsetEnabled =
        _humanizeOn && (following ? (fs?.randomOffsetEnabled ?? false) : _config.randomOffsetEnabled);
    if (x >= 0 && y >= 0 && offsetEnabled) {
      final p = _applyRandomOffset(x, y, following ? fs : null);
      x = p.$1;
      y = p.$2;
    }

    await _input.mouseClick(
      x: x,
      y: y,
      button: (following ? (fs?.mouseButton ?? MouseButton.left) : _config.mouseButton).name,
      doubleClick: following ? (fs?.doubleClick ?? false) : _config.clickType == ClickType.double,
      holdMs: following ? (fs?.holdMs ?? 0) : _config.clickHoldMs,
    );
  }

  Future<void> _performMouseSequence() async {
    int x = _config.positionMode == PositionMode.fixed ||
            _config.positionMode == PositionMode.pick
        ? _config.fixedX
        : -1;
    int y = _config.positionMode == PositionMode.fixed ||
            _config.positionMode == PositionMode.pick
        ? _config.fixedY
        : -1;

    if (_humanizeOn && x < 0 && y < 0 && _config.randomOffsetEnabled) {
      await _resolveAnchor();
      x = _anchorX;
      y = _anchorY;
    }

    final int targetX = x;
    final int targetY = y;
    final bool hasFixedTarget = _config.positionMode == PositionMode.fixed ||
        _config.positionMode == PositionMode.pick;

    if (!_bgRun && hasFixedTarget && _humanizeOn && _config.humanLikeEnabled &&
        _config.humanLikeBezierCurve && targetX >= 0 && targetY >= 0) {
      if (_lastMoveX != targetX || _lastMoveY != targetY) {
        await _moveMouseBezier(targetX, targetY);
        _lastMoveX = targetX;
        _lastMoveY = targetY;
      }
    }

    if (_humanizeOn && x >= 0 && y >= 0 && _config.randomOffsetEnabled) {
      final p = _applyRandomOffset(x, y);
      x = p.$1;
      y = p.$2;
    }

    for (final item in _config.mouseSequence) {
      if (_status != ClickerStatus.running) break;
      switch (item.action) {
        case MouseActionType.click:
          await _input.mouseClick(x: x, y: y, button: item.button.name, doubleClick: false, holdMs: _config.clickHoldMs);
          break;
        case MouseActionType.doubleClick:
          await _input.mouseClick(x: x, y: y, button: item.button.name, doubleClick: true, holdMs: _config.clickHoldMs);
          break;
        case MouseActionType.press:
          await _input.mouseDown(x: x, y: y, button: item.button.name);
          break;
        case MouseActionType.release:
          await _input.mouseUp(x: x, y: y, button: item.button.name);
          break;
        case MouseActionType.delay:
          await Future.delayed(Duration(milliseconds: item.delayMs));
          break;
      }
      if (_status == ClickerStatus.running &&
          item.action != MouseActionType.delay &&
          item.delayMs > 0) {
        await Future.delayed(Duration(milliseconds: item.delayMs));
      }
    }
  }

  Future<void> _performKeyAction() async {
    switch (_config.keyActionMode) {
      case KeyActionMode.repeat:
        await _performKeyRepeat();
        break;
      case KeyActionMode.hold:
        if (!_usingNativeClicker) {
          await _input.keyPress(_config.keyToRepeat);
        }
        break;
      case KeyActionMode.sequence:
        await _performKeySequence();
        break;
      case KeyActionMode.combo:
        await _performComboAction();
        break;
      case KeyActionMode.text:
        await _performTextType();
        break;
    }
  }

  Future<void> _performKeyRepeat() async {
    final key = _config.keyToRepeat;
    if (_config.clickType == ClickType.double) {
      await _input.keyPress(key);
      await _input.keyRelease(key);
      await Future.delayed(const Duration(milliseconds: 30));
      await _input.keyPress(key);
      await _input.keyRelease(key);
    } else {
      await _input.keyPress(key);
      await _input.keyRelease(key);
    }
  }

  Future<void> _performKeySequence() async {
    for (int i = 0; i < _config.keySequence.length; i++) {
      if (_status != ClickerStatus.running) break;
      final item = _config.keySequence[i];
      await _input.keyPress(item.key);
      await _input.keyRelease(item.key);
      if (_humanizeOn && _config.jitterEnabled) {
        final jitter = _config.jitterMinMs +
            _random.nextInt(_config.jitterMaxMs - _config.jitterMinMs + 1);
        await Future.delayed(Duration(milliseconds: item.delayMs + jitter));
      } else if (i < _config.keySequence.length - 1 && item.delayMs > 0) {
        await Future.delayed(Duration(milliseconds: item.delayMs));
      }
    }
  }

  Future<void> _performComboAction() async {
    final keys = _config.comboKeys;
    if (keys.isEmpty) return;
    for (final key in keys) {
      await _input.keyPress(key);
    }
    await Future.delayed(const Duration(milliseconds: 50));
    for (final key in keys.reversed) {
      await _input.keyRelease(key);
    }
  }

  Future<void> _performTextType() async {
    final text = _config.textToType;
    if (text.isEmpty) return;
    await _input.keyType(text, delayMs: _config.textTypeDelayMs);
  }

  bool _shouldStop() {
    if (_targetCount > 0 && _clickCount >= _targetCount) return true;
    if (_durationLimit != null && _startTime != null) {
      if (DateTime.now().difference(_startTime!) >= _durationLimit!) {
        return true;
      }
    }
    return false;
  }

  void _stopNativeFastClicker() {
    if (!_usingNativeClicker) return;
    _usingNativeClicker = false;
    _platformChannel.invokeMethod<bool>('stopFastClicker');
    _fetchNativeClickCount().then((count) {
      _clickCount = count;
    });
  }

  void stop() {
    clearFollowTarget();
    _timer?.cancel();
    _timer = null;
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
    _userPauseTimer?.cancel();
    _userPauseTimer = null;

    if (_usingNativeClicker) {
      _stopNativeFastClicker();
    }

    if (_config.clickMode == ClickMode.keyboard &&
        _config.keyActionMode == KeyActionMode.hold) {
      _input.keyRelease(_config.keyToRepeat);
    }

    if (_config.clickMode == ClickMode.keyboard &&
        _config.keyActionMode == KeyActionMode.combo) {
      for (final key in _config.comboKeys.reversed) {
        _input.keyRelease(key);
      }
    }

    if (_config.soundFeedbackEnabled) {
      final soundConfig = _config.clickMode == ClickMode.keyboard
          ? _config.soundFeedbackKey
          : _config.soundFeedbackClick;
      _playSound(soundConfig, isStart: false);
    }

    _status = ClickerStatus.idle;
    _bgRun = false;

    if (_input is WindowsInput) {
      (_input).setBackgroundMode(false);
      VisionService.instance.setCaptureWindow(0);
    }

    onStatusChanged?.call(_status, _clickCount);
  }

  Duration? get elapsedDuration {
    if (_startTime == null) return null;
    return DateTime.now().difference(_startTime!);
  }

  double get averageCps {
    if (_startTime == null || _clickCount == 0) return 0;
    final elapsed = DateTime.now().difference(_startTime!).inMilliseconds;
    if (elapsed == 0) return 0;
    return _clickCount / (elapsed / 1000);
  }

  void toggle() {
    _log('toggle: current status=$_status');
    if (_status == ClickerStatus.running) {
      stop();
    } else {
      start();
    }
  }

  bool get isUserPaused => _status == ClickerStatus.paused;

  void noteUserInput() {
    if (!_config.userInterventionEnabled) return;
    if (_status != ClickerStatus.running) return;
    if (_config.userInterventionStop) {
      _log('user intervention: stop');
      stop();
      return;
    }
    final resumeMs = _config.userInterventionResumeMs.clamp(100, 60000);
    _userPauseTimer?.cancel();
    if (_status != ClickerStatus.paused) {
      _log('user intervention: pause');
      _status = ClickerStatus.paused;
      _timer?.cancel();
      _timer = null;
      if (_usingNativeClicker) _stopNativeFastClicker();
      onStatusChanged?.call(_status, _clickCount);
    }
    _userPauseTimer = Timer(Duration(milliseconds: resumeMs), () {
      _userPauseTimer = null;
      if (_status != ClickerStatus.paused) return;
      _log('user intervention: resume');
      _status = ClickerStatus.running;
      onStatusChanged?.call(_status, _clickCount);
      _scheduleClick();
    });
  }

  void dispose() {
    stop();
  }
}
