
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart';
import 'platform_input.dart';
import '../key_alias_service.dart';
import '../../models/hotkey_config.dart';

class WindowsInput extends PlatformInput {
  final StreamController<String> _keyController =
      StreamController<String>.broadcast();
  bool _listening = false;

  static const _channel = MethodChannel('clicker/hotkeys');
  static const _recordChannel = MethodChannel('com.clicker.pro/record');
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');

  final Map<String, int> _registeredHotkeys = {};

  bool _backgroundMode = false;
  int _backgroundHwnd = 0;
  int _backgroundX = 0;
  int _backgroundY = 0;

  void setBackgroundMode(bool enabled, {int hwnd = 0, int x = 0, int y = 0}) {
    _backgroundMode = enabled;
    _backgroundHwnd = hwnd;
    _backgroundX = x;
    _backgroundY = y;
  }

  bool get isBackgroundMode => _backgroundMode;

  bool isBackgroundWindowValid() {
    if (_backgroundHwnd == 0) return false;
    return IsWindow(_backgroundHwnd) != 0;
  }

  void Function(Map<String, dynamic> event)? onRecordEvent;
  void Function()? onRecordingCancelled;

  WindowsInput() {
    _channel.setMethodCallHandler(_handleMethodCall);
    _recordChannel.setMethodCallHandler(_handleRecordCall);
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onHotkey') {
      final id = call.arguments as int;
      final field = HotkeyConfig.idToField(id);
      if (field.isNotEmpty) {
        _keyController.add(field);
      } else {
        _keyController.add(id.toString());
      }
    }
  }

  Future<dynamic> _handleRecordCall(MethodCall call) async {
    if (call.method == 'onRecordEvent') {
      final args = call.arguments as Map<dynamic, dynamic>;
      onRecordEvent?.call(args.cast<String, dynamic>());
    } else if (call.method == 'onRecordingCancelled') {
      onRecordingCancelled?.call();
    }
  }


  Future<bool> startJournalRecording() async {
    try {
      final result = await _recordChannel.invokeMethod<bool>('startRecording');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopJournalRecording() async {
    try {
      await _recordChannel.invokeMethod<void>('stopRecording');
    } on PlatformException {
    }
  }


  @override
  bool get isSupported => Platform.isWindows;

  @override
  Future<void> mouseMove(int x, int y) async {
    if (x < 0 || y < 0) return;
    SetCursorPos(x, y);
  }

  @override
  Future<void> mouseMoveBy(int dx, int dy) async {
    if (dx == 0 && dy == 0) return;
    final p = calloc<INPUT>();
    p.ref.type = INPUT_MOUSE;
    p.ref.mi.dx = dx;
    p.ref.mi.dy = dy;
    p.ref.mi.dwFlags = const MOUSE_EVENT_FLAGS(MOUSEEVENTF_MOVE);
    final result = SendInput(1, p, sizeOf<INPUT>());
    calloc.free(p);
    if (result == 0) {
      final cursor = calloc<POINT>();
      if (GetCursorPos(cursor) != 0) {
        SetCursorPos(cursor.ref.x + dx, cursor.ref.y + dy);
      }
      calloc.free(cursor);
    }
  }

  @override
  Future<void> mouseClick({
    required int x,
    required int y,
    String button = 'left',
    bool doubleClick = false,
    int holdMs = 0,
  }) async {
    if (button == 'scrollUp' || button == 'scrollDown') {
      if (x >= 0 && y >= 0) SetCursorPos(x, y);
      final dy = button == 'scrollUp' ? 120.0 : -120.0;
      await mouseScroll(dy: dy);
      return;
    }
    if (button == 'x1' || button == 'x2') {
      if (_backgroundMode && _backgroundHwnd != 0) return;
      if (x >= 0 && y >= 0) SetCursorPos(x, y);
      final xData = _xButtonData(button);
      _sendMouseInput(_down(button), mouseData: xData);
      if (holdMs > 0) {
        await Future.delayed(Duration(milliseconds: holdMs));
      }
      _sendMouseInput(_up(button), mouseData: xData);
      return;
    }
    if (_backgroundMode && _backgroundHwnd != 0) {
      final btn = button == 'right' ? 1 : (button == 'middle' ? 2 : 0);
      final fromScreen = x > 0 || y > 0;
      final cx = fromScreen ? x : _backgroundX;
      final cy = fromScreen ? y : _backgroundY;
      await _backgroundClick(cx, cy, btn, holdMs, fromScreen);
      if (doubleClick) {
        await Future.delayed(const Duration(milliseconds: 50));
        await _backgroundClick(cx, cy, btn, holdMs, fromScreen);
      }
      return;
    }
    if (x >= 0 && y >= 0) {
      SetCursorPos(x, y);
    }
    final down = _down(button);
    final up = _up(button);
    _sendMouseInput(down);
    if (holdMs > 0) {
      await Future.delayed(Duration(milliseconds: holdMs));
    }
    _sendMouseInput(up);
    if (doubleClick) {
      await Future.delayed(Duration(milliseconds: GetDoubleClickTime() ~/ 2));
      _sendMouseInput(down);
      if (holdMs > 0) {
        await Future.delayed(Duration(milliseconds: holdMs));
      }
      _sendMouseInput(up);
    }
  }

  Future<void> _backgroundClick(int cx, int cy, int btn, int holdMs, bool fromScreen) async {
    final flag = fromScreen ? 1 : 0;
    if (holdMs <= 0) {
      await _platformChannel.invokeMethod('backgroundClick', [
        _backgroundHwnd, cx, cy, btn, flag,
      ]);
      return;
    }
    await _platformChannel.invokeMethod('backgroundMouseDown', [
      _backgroundHwnd, cx, cy, btn, flag,
    ]);
    await Future.delayed(Duration(milliseconds: holdMs));
    await _platformChannel.invokeMethod('backgroundMouseUp', [
      _backgroundHwnd, cx, cy, btn, flag,
    ]);
  }

  @override
  void syncClick({required int x, required int y, String button = 'left'}) {
    if (button == 'scrollUp' || button == 'scrollDown') {
      if (x >= 0 && y >= 0) SetCursorPos(x, y);
      final dy = button == 'scrollUp' ? 120.0 : -120.0;
      final p = calloc<INPUT>();
      p.ref.type = INPUT_MOUSE;
      p.ref.mi.dwFlags = const MOUSE_EVENT_FLAGS(MOUSEEVENTF_WHEEL);
      p.ref.mi.mouseData = (dy).round();
      SendInput(1, p, sizeOf<INPUT>());
      calloc.free(p);
      return;
    }
    if (button == 'x1' || button == 'x2') {
      if (_backgroundMode && _backgroundHwnd != 0) return;
      if (x >= 0 && y >= 0) SetCursorPos(x, y);
      final xData = _xButtonData(button);
      _sendMouseInput(_down(button), mouseData: xData);
      _sendMouseInput(_up(button), mouseData: xData);
      return;
    }
    if (_backgroundMode && _backgroundHwnd != 0) {
      final btn = button == 'right' ? 1 : (button == 'middle' ? 2 : 0);
      final cx = (x > 0 || y > 0) ? x : _backgroundX;
      final cy = (x > 0 || y > 0) ? y : _backgroundY;
      _platformChannel.invokeMethod('backgroundClick', [
        _backgroundHwnd, cx, cy, btn,
      ]);
      return;
    }
    if (x >= 0 && y >= 0) {
      SetCursorPos(x, y);
    }
    _sendMouseInput(_down(button));
    _sendMouseInput(_up(button));
  }

  @override
  Future<void> mouseDown({
    required int x,
    required int y,
    String button = 'left',
  }) async {
    if (button == 'x1' || button == 'x2') {
      if (_backgroundMode && _backgroundHwnd != 0) return;
      if (x >= 0 && y >= 0) SetCursorPos(x, y);
      _sendMouseInput(_down(button), mouseData: _xButtonData(button));
      return;
    }
    if (_backgroundMode && _backgroundHwnd != 0) {
      final btn = button == 'right' ? 1 : (button == 'middle' ? 2 : 0);
      final fromScreen = x > 0 || y > 0;
      final cx = fromScreen ? x : _backgroundX;
      final cy = fromScreen ? y : _backgroundY;
      await _platformChannel.invokeMethod('backgroundMouseDown', [
        _backgroundHwnd, cx, cy, btn, fromScreen ? 1 : 0,
      ]);
      return;
    }
    if (x >= 0 && y >= 0) {
      SetCursorPos(x, y);
    }
    _sendMouseInput(_down(button));
  }

  @override
  Future<void> mouseUp({
    required int x,
    required int y,
    String button = 'left',
  }) async {
    if (button == 'x1' || button == 'x2') {
      if (_backgroundMode && _backgroundHwnd != 0) return;
      if (x >= 0 && y >= 0) SetCursorPos(x, y);
      _sendMouseInput(_up(button), mouseData: _xButtonData(button));
      return;
    }
    if (_backgroundMode && _backgroundHwnd != 0) {
      final btn = button == 'right' ? 1 : (button == 'middle' ? 2 : 0);
      final fromScreen = x > 0 || y > 0;
      final cx = fromScreen ? x : _backgroundX;
      final cy = fromScreen ? y : _backgroundY;
      await _platformChannel.invokeMethod('backgroundMouseUp', [
        _backgroundHwnd, cx, cy, btn, fromScreen ? 1 : 0,
      ]);
      return;
    }
    if (x >= 0 && y >= 0) {
      SetCursorPos(x, y);
    }
    _sendMouseInput(_up(button));
  }

  @override
  Future<void> mouseScroll({double dx = 0, double dy = 0}) async {
    if (dy != 0) {
      final p = calloc<INPUT>();
      p.ref.type = INPUT_MOUSE;
      p.ref.mi.dwFlags = const MOUSE_EVENT_FLAGS(MOUSEEVENTF_WHEEL);
      p.ref.mi.mouseData = (dy * 120).round();
      SendInput(1, p, sizeOf<INPUT>());
      calloc.free(p);
    }
  }

  @override
  Future<void> touchLongPress({required int x, required int y, int durationMs = 500}) async {
    await mouseDown(x: x, y: y);
    await Future.delayed(Duration(milliseconds: durationMs));
    await mouseUp(x: x, y: y);
  }

  @override
  Future<void> touchDrag({
    required int startX, required int startY,
    required int endX, required int endY,
    int durationMs = 300,
  }) async {
    await mouseMove(startX, startY);
    await mouseDown(x: startX, y: startY);
    final steps = (durationMs / 16).ceil().clamp(1, 60);
    final stepDelay = Duration(milliseconds: (durationMs / steps).round());
    for (int i = 1; i <= steps; i++) {
      final t = i / steps;
      final cx = (startX + (endX - startX) * t).round();
      final cy = (startY + (endY - startY) * t).round();
      await mouseMove(cx, cy);
      await Future.delayed(stepDelay);
    }
    await mouseUp(x: endX, y: endY);
  }

  @override
  Future<void> touchSwipe({
    required int startX, required int startY,
    required int endX, required int endY,
    int durationMs = 200,
  }) async {
    await touchDrag(
      startX: startX, startY: startY,
      endX: endX, endY: endY,
      durationMs: durationMs,
    );
  }

  MOUSE_EVENT_FLAGS _down(String b) => switch (b) {
        'right' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_RIGHTDOWN),
        'middle' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_MIDDLEDOWN),
        'x1' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_XDOWN),
        'x2' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_XDOWN),
        _ => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_LEFTDOWN),
      };

  MOUSE_EVENT_FLAGS _up(String b) => switch (b) {
        'right' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_RIGHTUP),
        'middle' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_MIDDLEUP),
        'x1' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_XUP),
        'x2' => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_XUP),
        _ => const MOUSE_EVENT_FLAGS(MOUSEEVENTF_LEFTUP),
      };

  int _xButtonData(String b) => b == 'x2' ? 2 : 1;

  void _sendMouseInput(MOUSE_EVENT_FLAGS flags, {int mouseData = 0}) {
    final p = calloc<INPUT>();
    p.ref.type = INPUT_MOUSE;
    p.ref.mi.mouseData = mouseData;
    final cursor = calloc<POINT>();
    if (GetCursorPos(cursor) != 0) {
      final int flagValue = flags;
      final sw = GetSystemMetrics(SM_CXSCREEN);
      final sh = GetSystemMetrics(SM_CYSCREEN);
      p.ref.mi.dx = cursor.ref.x * 65535 ~/ (sw - 1);
      p.ref.mi.dy = cursor.ref.y * 65535 ~/ (sh - 1);
      p.ref.mi.dwFlags =
          MOUSE_EVENT_FLAGS(flagValue | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_MOVE);
    } else {
      p.ref.mi.dwFlags = flags;
    }
    calloc.free(cursor);
    final result = SendInput(1, p, sizeOf<INPUT>());
    calloc.free(p);
    if (result == 0) {
      _mouseEventFallback(flags, mouseData);
    }
  }

  static final _user32 = DynamicLibrary.open('user32.dll');
  static final _mouseEventPtr = _user32.lookupFunction<
      Void Function(Uint32, Int32, Int32, Uint32, IntPtr),
      void Function(int, int, int, int, int)>('mouse_event');

  void _mouseEventFallback(int flags, [int mouseData = 0]) {
    _mouseEventPtr(flags, 0, 0, mouseData, 0);
  }


  static const _vk = <String, int>{
    'enter': 0x0D,
    'tab': 0x09,
    'escape': 0x1B,
    'backspace': 0x08,
    'space': 0x20,
    'left': 0x25,
    'right': 0x27,
    'up': 0x26,
    'down': 0x28,
    'shift': 0x10,
    'ctrl': 0x11,
    'alt': 0x12,
    'delete': 0x2E,
    'insert': 0x2D,
    'home': 0x24,
    'end': 0x23,
    'pageup': 0x21,
    'pagedown': 0x22,
    'printscreen': 0x2C,
    'scrolllock': 0x91,
    'pause': 0x13,
    'capslock': 0x14,
    'numlock': 0x90,
    'win': 0x5B,
    'apps': 0x5D,
    'f1': 0x70,
    'f2': 0x71,
    'f3': 0x72,
    'f4': 0x73,
    'f5': 0x74,
    'f6': 0x75,
    'f7': 0x76,
    'f8': 0x77,
    'f9': 0x78,
    'f10': 0x79,
    'f11': 0x7A,
    'f12': 0x7B,
    'numpad0': 0x60,
    'numpad1': 0x61,
    'numpad2': 0x62,
    'numpad3': 0x63,
    'numpad4': 0x64,
    'numpad5': 0x65,
    'numpad6': 0x66,
    'numpad7': 0x67,
    'numpad8': 0x68,
    'numpad9': 0x69,
    'multiply': 0x6A,
    'add': 0x6B,
    'subtract': 0x6D,
    'decimal': 0x6E,
    'divide': 0x6F,
  };

  @override
  Future<void> keyPress(String key) async {
    final resolved = KeyAliasService.instance.resolve(key);
    if (KeyAliasService.isMouseKey(resolved)) {
      await _mouseAlias(resolved, down: true);
      return;
    }
    final vk = _vk[resolved.toLowerCase()] ??
        (resolved.length == 1 ? resolved.toUpperCase().codeUnitAt(0) : null);
    if (vk == null) return;
    if (await _postBackgroundKey(vk, true)) return;
    _sendKey(vk, const KEYBD_EVENT_FLAGS(0));
  }

  @override
  Future<void> keyRelease(String key) async {
    final resolved = KeyAliasService.instance.resolve(key);
    if (KeyAliasService.isMouseKey(resolved)) {
      await _mouseAlias(resolved, down: false);
      return;
    }
    final vk = _vk[resolved.toLowerCase()] ??
        (resolved.length == 1 ? resolved.toUpperCase().codeUnitAt(0) : null);
    if (vk == null) return;
    if (await _postBackgroundKey(vk, false)) return;
    _sendKey(vk, const KEYBD_EVENT_FLAGS(KEYEVENTF_KEYUP));
  }

  Future<bool> backgroundKeyAt(int hwnd, String key, bool down) async {
    if (hwnd == 0) return false;
    final resolved = KeyAliasService.instance.resolve(key);
    final vk = _vk[resolved.toLowerCase()] ??
        (resolved.length == 1 ? resolved.toUpperCase().codeUnitAt(0) : null);
    if (vk == null) return false;
    try {
      final ok = await _platformChannel
          .invokeMethod<bool>('backgroundKey', [hwnd, vk, down]);
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _postBackgroundKey(int vk, bool down) async {
    if (!_backgroundMode || _backgroundHwnd == 0) return false;
    try {
      final ok = await _platformChannel
          .invokeMethod<bool>('backgroundKey', [_backgroundHwnd, vk, down]);
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _mouseAlias(String spec, {required bool down}) async {
    final button = KeyAliasService.mouseButtonOf(spec);
    if (button == 'scrollUp') {
      if (down) await mouseScroll(dy: 1);
      return;
    }
    if (button == 'scrollDown') {
      if (down) await mouseScroll(dy: -1);
      return;
    }
    if (down) {
      await mouseDown(x: -1, y: -1, button: button);
    } else {
      await mouseUp(x: -1, y: -1, button: button);
    }
  }

  @override
  Future<void> keyType(String text, {int delayMs = 30}) async {
    if (_backgroundMode && _backgroundHwnd != 0) {
      try {
        final ok = await _platformChannel
            .invokeMethod<bool>('backgroundType', [_backgroundHwnd, text]);
        if (ok ?? false) return;
      } catch (_) {}
    }
    await _pasteText(text);
  }

  Future<void> _pasteText(String text) async {
    String? savedClip;
    try {
      savedClip = await Clipboard.getData(Clipboard.kTextPlain).then((d) => d?.text);
    } catch (_) {}

    await Clipboard.setData(ClipboardData(text: text));
    await Future.delayed(const Duration(milliseconds: 30));

    _sendKey(VK_CONTROL, const KEYBD_EVENT_FLAGS(0));
    _sendKey(0x56, const KEYBD_EVENT_FLAGS(0));
    await Future.delayed(const Duration(milliseconds: 10));
    _sendKey(0x56, const KEYBD_EVENT_FLAGS(KEYEVENTF_KEYUP));
    _sendKey(VK_CONTROL, const KEYBD_EVENT_FLAGS(KEYEVENTF_KEYUP));

    await Future.delayed(const Duration(milliseconds: 50));

    try {
      if (savedClip != null && savedClip.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: savedClip));
      }
    } catch (_) {}
  }

  void _sendKey(int vk, KEYBD_EVENT_FLAGS flags) {
    final p = calloc<INPUT>();
    p.ref.type = INPUT_KEYBOARD;
    p.ref.ki.wVk = VIRTUAL_KEY(vk);
    p.ref.ki.dwFlags = flags;
    SendInput(1, p, sizeOf<INPUT>());
    calloc.free(p);
  }


  @override
  Stream<String> get globalKeyEvents => _keyController.stream;

  @override
  void startListening() {
    if (_listening) return;
    _listening = true;
  }

  @override
  void stopListening() {
    _listening = false;
    unregisterAllHotkeys();
  }

  Future<bool> registerHotkey(String field, String hotkeyStr) async {
    int id;
    final numericId = int.tryParse(field);
    if (numericId != null) {
      id = numericId;
    } else {
      id = HotkeyConfig.fieldToId(field);
      if (id == 0) return false;
    }

    if (_registeredHotkeys.containsKey(field)) {
      await unregisterHotkey(field);
    }

    final parsed = HotkeyConfig.parseHotkey(hotkeyStr);
    try {
      final result = await _channel.invokeMethod<bool>('registerHotkey', [
        id,
        parsed.modifiers,
        parsed.vk,
      ]);
      if (result == true) {
        _registeredHotkeys[field] = id;
      }
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> unregisterHotkey(String field) async {
    final id = _registeredHotkeys[field];
    if (id == null) return true;
    try {
      final result = await _channel.invokeMethod<bool>('unregisterHotkey', [id]);
      if (result == true) {
        _registeredHotkeys.remove(field);
      }
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> unregisterAllHotkeys() async {
    if (_registeredHotkeys.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('unregisterAll');
      _registeredHotkeys.clear();
    } on PlatformException {
    }
  }

  Future<bool> isHotkeyStillHeld(String hotkeyStr) async {
    final parsed = HotkeyConfig.parseHotkey(hotkeyStr);
    final vk = parsed.vk;
    if (vk == 0) return false;

    final keyState = GetAsyncKeyState(vk);
    final keyHeld = (keyState & 0x8000) != 0;

    final mods = parsed.modifiers;
    bool modsHeld = true;
    if (mods & 0x0001 != 0) {
      final altState = GetAsyncKeyState(0x12);
      if ((altState & 0x8000) == 0) modsHeld = false;
    }
    if (mods & 0x0002 != 0) {
      final ctrlState = GetAsyncKeyState(0x11);
      if ((ctrlState & 0x8000) == 0) modsHeld = false;
    }
    if (mods & 0x0004 != 0) {
      final shiftState = GetAsyncKeyState(0x10);
      if ((shiftState & 0x8000) == 0) modsHeld = false;
    }
    if (mods & 0x0008 != 0) {
      final winState = GetAsyncKeyState(0x5B);
      if ((winState & 0x8000) == 0) modsHeld = false;
    }

    return keyHeld && modsHeld;
  }

  @override
  Future<({int height, int width})> getScreenSize() {
    final w = GetSystemMetrics(SM_CXSCREEN);
    final h = GetSystemMetrics(SM_CYSCREEN);
    return Future.value((width: w, height: h));
  }

  @override
  void dispose() {
    stopListening();
    _keyController.close();
  }

  @override
  Future<dynamic> invokeMethod(String method, [dynamic arguments]) {
    return _platformChannel.invokeMethod(method, arguments);
  }
}
