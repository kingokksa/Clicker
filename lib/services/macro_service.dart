
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import '../models/clicker_config.dart';
import '../models/macro_model.dart';
import 'action_executor.dart';
import 'automation_compiler.dart';
import 'platform/platform_input.dart';
import 'platform/windows_input.dart';
import 'platform/android_input.dart';
import 'raw_input_service.dart';

enum MacroStatus { idle, recording, paused, playing }

class MacroService {
  final PlatformInput _input;
  final ActionExecutor _executor;

  MacroStatus _status = MacroStatus.idle;
  final List<MacroEvent> _recordingBuffer = [];
  int _recordStartMs = 0;

  bool recordMouseMove = false;
  StreamSubscription<(int, int)>? _rawMoveSub;
  Timer? _moveFlushTimer;
  int _pendingMoveDx = 0;
  int _pendingMoveDy = 0;
  int _pendingMoveMs = 0;

  bool _playing = false;
  final Set<String> _heldKeys = {};
  final Set<String> _heldMouseButtons = {};

  void Function(MacroStatus status)? onStatusChanged;
  void Function(int eventCount)? onRecordingUpdate;
  void Function(int eventIndex, int totalEvents)? onPlaybackProgress;
  void Function(String message)? onError;
  Future<void> Function()? onRecordingStopRequest;

  ClickerConfig? Function()? getConfig;

  static const MethodChannel _platformChannel =
      MethodChannel('com.clicker.pro/platform');
  int _selfHwnd = 0;
  int _recordScreenWidth = 0;
  int _recordScreenHeight = 0;

  MacroService(this._input, this._executor);

  MacroStatus get status => _playing ? MacroStatus.playing : _status;
  List<MacroEvent> get recordingEvents => List.unmodifiable(_recordingBuffer);
  bool get isRecording => _status == MacroStatus.recording || _status == MacroStatus.paused;
  bool get isPaused => _status == MacroStatus.paused;
  bool get isPlaying => _playing;


  Future<void> startRecording() async {
    if (_status != MacroStatus.idle) return;

    _recordingBuffer.clear();
    _heldKeys.clear();
    _heldMouseButtons.clear();
    _recordStartMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final size = await _input.getScreenSize();
      _recordScreenWidth = size.width;
      _recordScreenHeight = size.height;
    } catch (_) {
      _recordScreenWidth = 0;
      _recordScreenHeight = 0;
    }

    _status = MacroStatus.recording;
    onStatusChanged?.call(_status);

    if (_input is WindowsInput) {
      final winInput = _input;
      winInput.onRecordEvent = _handleJournalEvent;
      winInput.onRecordingCancelled = () {
        if (_status == MacroStatus.recording && _recordingBuffer.isNotEmpty) {
          stopRecording(name: '录制中断的宏');
          onError?.call('录制被系统中断，已自动保存已捕获的事件');
        } else {
          cancelRecording();
          onError?.call('录制被系统中断');
        }
      };
      _selfHwnd = await _resolveSelfHwnd();
      final success = await winInput.startJournalRecording();
      if (!success) {
        _status = MacroStatus.idle;
        onStatusChanged?.call(_status);
        onError?.call('录制初始化失败，请检查权限');
      }
    } else if (_input is AndroidInput) {
      final andInput = _input;
      andInput.onRecordEvent = _handleAndroidRecordEvent;
      andInput.onStopRecordingRequested = () {
        onRecordingStopRequest?.call();
      };
      await andInput.startRecording();
    }

    if (recordMouseMove) _startRawMoveCapture();
  }

  void _startRawMoveCapture() {
    if (!Platform.isWindows) return;
    _pendingMoveDx = 0;
    _pendingMoveDy = 0;
    _rawMoveSub = RawInputService.instance.mouseMoves.listen(_onRawMove);
    RawInputService.instance.setRawInputEnabled(true);
  }

  void _onRawMove((int, int) delta) {
    if (_status != MacroStatus.recording) return;
    if (_pendingMoveDx == 0 && _pendingMoveDy == 0) {
      _pendingMoveMs = DateTime.now().millisecondsSinceEpoch - _recordStartMs;
    }
    _pendingMoveDx += delta.$1;
    _pendingMoveDy += delta.$2;
    _moveFlushTimer ??= Timer(const Duration(milliseconds: 40), _flushRawMove);
  }

  void _flushRawMove() {
    _moveFlushTimer = null;
    if (_pendingMoveDx == 0 && _pendingMoveDy == 0) return;
    final dx = _pendingMoveDx;
    final dy = _pendingMoveDy;
    final timestampMs = _pendingMoveMs;
    _pendingMoveDx = 0;
    _pendingMoveDy = 0;
    if (_status != MacroStatus.recording) return;
    if (dx.abs() + dy.abs() <= 2) return;
    _addEvent(MacroEventType.mouseMoveBy, timestampMs, x: dx, y: dy);
  }

  void _stopRawMoveCapture() {
    _flushRawMove();
    _moveFlushTimer?.cancel();
    _moveFlushTimer = null;
    _rawMoveSub?.cancel();
    _rawMoveSub = null;
    if (Platform.isWindows) RawInputService.instance.setRawInputEnabled(false);
  }

  void _handleAndroidRecordEvent(Map<String, dynamic> data) {
    if (_status != MacroStatus.recording) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final time = now - _recordStartMs;
    final type = data['type'] as String?;
    switch (type) {
      case 'click':
        _addEvent(MacroEventType.click, time,
            button: 'left', x: data['x'] as int?, y: data['y'] as int?);
        break;
      case 'longPress':
        _recordingBuffer.add(MacroEvent(
          type: MacroEventType.click,
          timestampMs: time,
          button: 'longPress',
          x: data['x'] as int?,
          y: data['y'] as int?,
          holdMs: (data['durationMs'] as int?) ?? 1000,
        ));
        onRecordingUpdate?.call(_recordingBuffer.length);
        break;
      case 'drag':
        _recordingBuffer.add(MacroEvent(
          type: MacroEventType.drag,
          timestampMs: time,
          x: data['startX'] as int?,
          y: data['startY'] as int?,
          endX: data['endX'] as int?,
          endY: data['endY'] as int?,
          durationMs: (data['durationMs'] as int?) ?? 300,
        ));
        onRecordingUpdate?.call(_recordingBuffer.length);
        break;
    }
  }

  Future<int> _resolveSelfHwnd() async {
    if (!Platform.isWindows) return 0;
    try {
      final list = await _platformChannel.invokeMethod('enumerateWindows');
      if (list is List) {
        for (final item in list) {
          if (item is! Map) continue;
          final title = (item['title'] as String?) ?? '';
          if (title == 'Clicker' || title.startsWith('Clicker')) {
            return (item['hwnd'] as num?)?.toInt() ?? 0;
          }
        }
      }
    } catch (_) {}
    return 0;
  }

  bool _isSelfPoint(int x, int y) {
    final hwnd = _selfHwnd;
    if (hwnd == 0) return false;
    if (Platform.isWindows) {
      _platformChannel.invokeMethod<Map>('windowAtPoint', [x, y]).then((res) {
        final hit = (res?['hwnd'] as num?)?.toInt() ?? 0;
        _lastSelfHit = hit == hwnd;
      }).catchError((Object _) {
        _lastSelfHit = false;
        return <String, dynamic>{};
      });
    }
    return _lastSelfHit;
  }

  bool _lastSelfHit = false;

  void _handleJournalEvent(Map<String, dynamic> data) {
    if (_status != MacroStatus.recording) return;

    final time = data['time'] as int? ?? 0;
    final source = data['source'] as String? ?? '';

    if (source == 'keyboard') {
      final msg = data['message'] as int? ?? 0;
      final vk = data['vk'] as int? ?? 0;
      final keyName = _vkToKeyName(vk);
      if (keyName == null) return;

      if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN) {
        if (_heldKeys.contains(keyName)) return;
        _heldKeys.add(keyName);
        _addEvent(MacroEventType.keyPress, time, key: keyName);
      } else if (msg == WM_KEYUP || msg == WM_SYSKEYUP) {
        _heldKeys.remove(keyName);
        _addEvent(MacroEventType.keyRelease, time, key: keyName);
      }
    } else if (source == 'mouse') {
      final msg = data['message'] as int? ?? 0;
      final x = data['x'] as int? ?? 0;
      final y = data['y'] as int? ?? 0;
      final self = _isSelfPoint(x, y);
      if (self && (msg == WM_LBUTTONDOWN || msg == WM_RBUTTONDOWN || msg == WM_MBUTTONDOWN)) {
        _ignoreUntilMs = DateTime.now().millisecondsSinceEpoch + 300;
        return;
      }
      if (DateTime.now().millisecondsSinceEpoch < _ignoreUntilMs) return;

      if (msg == WM_LBUTTONDOWN) {
        if (!_heldMouseButtons.contains('left')) {
          _heldMouseButtons.add('left');
          _addEvent(MacroEventType.mouseDown, time, button: 'left', x: x, y: y);
        }
      } else if (msg == WM_LBUTTONUP) {
        _heldMouseButtons.remove('left');
        _addEvent(MacroEventType.mouseUp, time, button: 'left', x: x, y: y);
      } else if (msg == WM_RBUTTONDOWN) {
        if (!_heldMouseButtons.contains('right')) {
          _heldMouseButtons.add('right');
          _addEvent(MacroEventType.mouseDown, time, button: 'right', x: x, y: y);
        }
      } else if (msg == WM_RBUTTONUP) {
        _heldMouseButtons.remove('right');
        _addEvent(MacroEventType.mouseUp, time, button: 'right', x: x, y: y);
      } else if (msg == WM_MBUTTONDOWN) {
        if (!_heldMouseButtons.contains('middle')) {
          _heldMouseButtons.add('middle');
          _addEvent(MacroEventType.mouseDown, time, button: 'middle', x: x, y: y);
        }
      } else if (msg == WM_MBUTTONUP) {
        _heldMouseButtons.remove('middle');
        _addEvent(MacroEventType.mouseUp, time, button: 'middle', x: x, y: y);
      } else if (msg == WM_XBUTTONDOWN) {
        final mouseData = data['mouseData'] as int? ?? 0;
        final xbtn = (mouseData >> 16) == 2 ? 'x2' : 'x1';
        if (!_heldMouseButtons.contains(xbtn)) {
          _heldMouseButtons.add(xbtn);
          _addEvent(MacroEventType.mouseDown, time, button: xbtn, x: x, y: y);
        }
      } else if (msg == WM_XBUTTONUP) {
        final mouseData = data['mouseData'] as int? ?? 0;
        final xbtn = (mouseData >> 16) == 2 ? 'x2' : 'x1';
        _heldMouseButtons.remove(xbtn);
        _addEvent(MacroEventType.mouseUp, time, button: xbtn, x: x, y: y);
      } else if (msg == WM_MOUSEWHEEL) {
        final mouseData = data['mouseData'] as int? ?? 0;
        final delta = mouseData >> 16;
        final dy = delta > 32767 ? (delta - 65536) / 120.0 : delta / 120.0;
        _addEvent(MacroEventType.scroll, time, scrollDx: 0, scrollDy: dy);
      }
    }
  }

  int _ignoreUntilMs = 0;

  static const int WM_KEYDOWN = 0x0100;
  static const int WM_KEYUP = 0x0101;
  static const int WM_SYSKEYDOWN = 0x0104;
  static const int WM_SYSKEYUP = 0x0105;
  static const int WM_LBUTTONDOWN = 0x0201;
  static const int WM_LBUTTONUP = 0x0202;
  static const int WM_RBUTTONDOWN = 0x0204;
  static const int WM_RBUTTONUP = 0x0205;
  static const int WM_MBUTTONDOWN = 0x0207;
  static const int WM_MBUTTONUP = 0x0208;
  static const int WM_XBUTTONDOWN = 0x020B;
  static const int WM_XBUTTONUP = 0x020C;
  static const int WM_MOUSEWHEEL = 0x020A;

  void _addEvent(MacroEventType type, int timestampMs, {String? button, int? x, int? y, String? key, double? scrollDx, double? scrollDy}) {
    _recordingBuffer.add(MacroEvent(
      type: type,
      timestampMs: timestampMs,
      button: button,
      x: x,
      y: y,
      key: key,
      scrollDx: scrollDx,
      scrollDy: scrollDy,
    ));
    onRecordingUpdate?.call(_recordingBuffer.length);
  }

  String? _vkToKeyName(int vk) {
    const vkMap = <int, String>{
      0x08: 'Backspace', 0x09: 'Tab', 0x0D: 'Enter', 0x1B: 'Escape',
      0x10: 'Shift', 0x11: 'Ctrl', 0x12: 'Alt',
      0x20: 'Space', 0x21: 'PageUp', 0x22: 'PageDown', 0x23: 'End',
      0x24: 'Home', 0x25: 'Left', 0x26: 'Up', 0x27: 'Right', 0x28: 'Down',
      0x2D: 'Insert', 0x2E: 'Delete',
      0x70: 'F1', 0x71: 'F2', 0x72: 'F3', 0x73: 'F4',
      0x74: 'F5', 0x75: 'F6', 0x76: 'F7', 0x77: 'F8',
      0x78: 'F9', 0x79: 'F10', 0x7A: 'F11', 0x7B: 'F12',
    };
    if (vkMap.containsKey(vk)) return vkMap[vk];
    if (vk >= 0x41 && vk <= 0x5A) return String.fromCharCode(vk);
    if (vk >= 0x30 && vk <= 0x39) return String.fromCharCode(vk);
    return null;
  }

  void recordEvent({
    required MacroEventType type,
    String? button,
    int? x,
    int? y,
    String? key,
    double? scrollDx,
    double? scrollDy,
  }) {
    if (_status != MacroStatus.recording) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    _recordingBuffer.add(MacroEvent(
      type: type,
      timestampMs: now - _recordStartMs,
      button: button,
      x: x,
      y: y,
      key: key,
      scrollDx: scrollDx,
      scrollDy: scrollDy,
    ));
    onRecordingUpdate?.call(_recordingBuffer.length);
  }

  void pauseRecording() {
    if (_status != MacroStatus.recording) return;
    _stopRawMoveCapture();

    if (_input is WindowsInput) {
      final winInput = _input;
      winInput.onRecordEvent = null;
      winInput.onRecordingCancelled = null;
      winInput.stopJournalRecording();
    } else if (_input is AndroidInput) {
      final andInput = _input;
      andInput.onRecordEvent = null;
      andInput.stopRecording();
    }

    final elapsedNow = DateTime.now().millisecondsSinceEpoch - _recordStartMs;
    while (_recordingBuffer.isNotEmpty) {
      final last = _recordingBuffer.last;
      if (elapsedNow - last.timestampMs < 200) {
        _recordingBuffer.removeLast();
      } else {
        break;
      }
    }

    _removeOrphanedPresses();

    onRecordingUpdate?.call(_recordingBuffer.length);
    _status = MacroStatus.paused;
    onStatusChanged?.call(_status);
  }

  void _removeOrphanedPresses() {
    final heldKeySet = <String>{};
    final heldMouseSet = <String>{};

    for (final event in _recordingBuffer) {
      if (event.type == MacroEventType.keyPress && event.key != null) {
        heldKeySet.add(event.key!);
      } else if (event.type == MacroEventType.keyRelease && event.key != null) {
        heldKeySet.remove(event.key!);
      } else if (event.type == MacroEventType.mouseDown && event.button != null) {
        heldMouseSet.add(event.button!);
      } else if (event.type == MacroEventType.mouseUp && event.button != null) {
        heldMouseSet.remove(event.button!);
      }
    }

    if (heldKeySet.isEmpty && heldMouseSet.isEmpty) return;

    _recordingBuffer.removeWhere((event) {
      if (event.type == MacroEventType.keyPress && event.key != null && heldKeySet.contains(event.key!)) {
        return true;
      }
      if (event.type == MacroEventType.mouseDown && event.button != null && heldMouseSet.contains(event.button!)) {
        return true;
      }
      return false;
    });
  }

  MacroModel stopRecording({String name = 'Recorded Macro'}) {
    if (_status != MacroStatus.recording && _status != MacroStatus.paused) {
      throw StateError('Not recording');
    }
    _stopRawMoveCapture();

    if (_input is WindowsInput) {
      final winInput = _input;
      if (winInput.onRecordEvent != null) {
        winInput.onRecordEvent = null;
        winInput.onRecordingCancelled = null;
        winInput.stopJournalRecording();
      }
    } else if (_input is AndroidInput) {
      final andInput = _input;
      if (andInput.onRecordEvent != null) {
        andInput.onRecordEvent = null;
        andInput.stopRecording();
      }
    }

    _status = MacroStatus.idle;
    onStatusChanged?.call(_status);

    final macro = MacroModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      events: List.from(_recordingBuffer),
      screenWidth: _recordScreenWidth,
      screenHeight: _recordScreenHeight,
    );
    _recordingBuffer.clear();
    _heldKeys.clear();
    _heldMouseButtons.clear();
    return macro;
  }

  void cancelRecording() {
    _stopRawMoveCapture();
    if (_input is WindowsInput) {
      final winInput = _input;
      winInput.onRecordEvent = null;
      winInput.onRecordingCancelled = null;
      winInput.stopJournalRecording();
    } else if (_input is AndroidInput) {
      final andInput = _input;
      andInput.onRecordEvent = null;
      andInput.stopRecording();
    }

    _status = MacroStatus.idle;
    _recordingBuffer.clear();
    _heldKeys.clear();
    _heldMouseButtons.clear();
    onStatusChanged?.call(_status);
  }

  Future<void> playMacro(MacroModel macro) async {
    if (_executor.isRunning) return;

    _playing = true;
    _executor.onStatusChanged = (status) {
      _playing = status != ExecutionStatus.idle;
      if (_playing) {
        onStatusChanged?.call(MacroStatus.playing);
      } else {
        _status = MacroStatus.idle;
        onStatusChanged?.call(MacroStatus.idle);
      }
    };
    _executor.onProgress = (index, total) => onPlaybackProgress?.call(index, total);
    _executor.onError = (message) => onError?.call(message);

    onStatusChanged?.call(MacroStatus.playing);

    final scaled = await _scaleMacroToScreen(macro);
    final program = AutomationProgram(
      label: '宏 "${macro.name}"',
      kind: 'macro',
      actions: AutomationCompiler.fromMacro(scaled),
      config: scaled.executionConfig,
    );

    await _executor.run(program);
    _playing = false;
  }

  Future<MacroModel> _scaleMacroToScreen(MacroModel macro) async {
    if (macro.screenWidth <= 0 || macro.screenHeight <= 0) return macro;
    int width = macro.screenWidth;
    int height = macro.screenHeight;
    try {
      final size = await _input.getScreenSize();
      if (size.width > 0 && size.height > 0) {
        width = size.width;
        height = size.height;
      }
    } catch (_) {}
    if (width == macro.screenWidth && height == macro.screenHeight) return macro;
    final sx = width / macro.screenWidth;
    final sy = height / macro.screenHeight;
    int scaleX(int? value) => value == null ? 0 : (value * sx).round();
    int scaleY(int? value) => value == null ? 0 : (value * sy).round();
    final events = macro.events.map((e) {
      if (e.type == MacroEventType.mouseMoveBy ||
          e.type == MacroEventType.scroll) {
        return e;
      }
      return e.copyWith(
        x: e.x == null ? null : scaleX(e.x),
        y: e.y == null ? null : scaleY(e.y),
        endX: e.endX == null ? null : scaleX(e.endX),
        endY: e.endY == null ? null : scaleY(e.endY),
      );
    }).toList();
    return macro.copyWith(events: events);
  }

  void stopPlayback() {
    _executor.stop();
    if (_playing) {
      _playing = false;
      _status = MacroStatus.idle;
      onStatusChanged?.call(_status);
    }
  }

  void dispose() {
    stopPlayback();
    cancelRecording();
  }
}
