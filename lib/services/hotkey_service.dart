
import 'dart:async';
import 'dart:io';
import '../models/hotkey_config.dart';
import 'platform/platform_input.dart';
import 'platform/windows_input.dart';
import 'app_logger.dart';

class HotkeyService {
  final PlatformInput _input;
  HotkeyConfig _config = HotkeyConfig();
  StreamSubscription<String>? _subscription;

  bool _holdTriggerActive = false;
  Timer? _holdTriggerPollTimer;
  DateTime? _lastHoldTriggerTime;

  final Map<int, String> _automationHotkeySlots = {};
  final Map<String, String> _automationHotkeys = {};
  static const int _automationHotkeyBaseId = 100;
  static const String macroSlotPrefix = 'macro:';
  static const String scriptSlotPrefix = 'script:';

  final Map<String, int> _dynamicHotkeyIds = {};
  final Map<int, void Function()> _dynamicHotkeyHandlers = {};
  static const int _dynamicHotkeyBaseId = 200;

  void Function()? onStartStopClicker;
  void Function()? onStartStopRecording;
  void Function()? onEmergencyStop;
  void Function()? onPlayMacro;
  void Function()? onHoldTriggerStart;
  void Function()? onHoldTriggerStop;
  void Function(String slot)? onAutomationHotkey;
  void Function()? onBackgroundClick;

  HotkeyService(this._input);

  HotkeyConfig get config => _config;

  void updateConfig(HotkeyConfig config) {
    _config = config;
    _registerSystemHotkeys();
  }

  void start() {
    _subscription?.cancel();
    _subscription = _input.globalKeyEvents.listen(_handleKeyEvent);
    _input.startListening();
    _registerSystemHotkeys();
  }

  Future<void> _registerSystemHotkeys() async {
    if (Platform.isWindows) {
      final winInput = _input as WindowsInput;
      await winInput.registerHotkey('startStopClicker', _config.startStopClicker);
      await winInput.registerHotkey('startStopRecording', _config.startStopRecording);
      await winInput.registerHotkey('emergencyStop', _config.emergencyStop);
      await winInput.registerHotkey('playMacro', _config.playMacro);
      await winInput.registerHotkey('holdTrigger', _config.holdTrigger);
      await winInput.registerHotkey('backgroundClick', _config.backgroundClick);
    }
  }

  void _handleKeyEvent(String field) {
    AppLogger.instance.log('HotkeyService', 'received: $field');
    final fieldId = int.tryParse(field);
    if (fieldId != null) {
      final pluginHandler = _dynamicHotkeyHandlers[fieldId];
      if (pluginHandler != null) {
        pluginHandler();
        return;
      }
    }
    if (fieldId != null && fieldId >= _automationHotkeyBaseId) {
      final slot = _automationHotkeySlots[fieldId];
      if (slot != null) {
        AppLogger.instance.log('HotkeyService', 'automation hotkey: $slot');
        onAutomationHotkey?.call(slot);
        return;
      }
    }
    switch (field) {
      case 'startStopClicker':
        AppLogger.instance.log('HotkeyService', 'toggle clicker');
        onStartStopClicker?.call();
        break;
      case 'startStopRecording':
        onStartStopRecording?.call();
        break;
      case 'emergencyStop':
        onEmergencyStop?.call();
        break;
      case 'playMacro':
        onPlayMacro?.call();
        break;
      case 'holdTrigger':
        _handleHoldTrigger();
        break;
      case 'backgroundClick':
        onBackgroundClick?.call();
        break;
    }
  }

  Future<bool> registerDynamicHotkey(
    String slot,
    String hotkey,
    void Function() handler,
  ) async {
    await unregisterDynamicHotkey(slot);
    if (!Platform.isWindows) return false;
    final winInput = _input as WindowsInput;
    int id = _dynamicHotkeyBaseId;
    while (_dynamicHotkeyHandlers.containsKey(id)) {
      id++;
    }
    final ok = await winInput.registerHotkey(id.toString(), hotkey);
    if (ok) {
      _dynamicHotkeyIds[slot] = id;
      _dynamicHotkeyHandlers[id] = handler;
    }
    return ok;
  }

  Future<void> unregisterDynamicHotkey(String slot) async {
    final id = _dynamicHotkeyIds.remove(slot);
    if (id == null) return;
    _dynamicHotkeyHandlers.remove(id);
    if (Platform.isWindows) {
      await (_input as WindowsInput).unregisterHotkey(id.toString());
    }
  }

  void _handleHoldTrigger() {
    _lastHoldTriggerTime = DateTime.now();

    if (_holdTriggerActive) return;
    _holdTriggerActive = true;
    onHoldTriggerStart?.call();

    _holdTriggerPollTimer?.cancel();
    _holdTriggerPollTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!_holdTriggerActive) return;
      final elapsed = DateTime.now().difference(_lastHoldTriggerTime!);
      if (elapsed.inMilliseconds > 300) {
        _holdTriggerActive = false;
        _holdTriggerPollTimer?.cancel();
        _holdTriggerPollTimer = null;
        onHoldTriggerStop?.call();
      }
    });
  }

  void cancelHoldTrigger() {
    _holdTriggerActive = false;
    _holdTriggerPollTimer?.cancel();
    _holdTriggerPollTimer = null;
  }

  void stop() {
    _subscription?.cancel();
    _subscription = null;
    _holdTriggerPollTimer?.cancel();
    _holdTriggerPollTimer = null;
    _holdTriggerActive = false;
    _input.stopListening();
  }

  Future<void> registerAutomationHotkey(String slot, String hotkey) async {
    await unregisterAutomationHotkey(slot);
    if (!Platform.isWindows || hotkey.isEmpty) return;

    final winInput = _input as WindowsInput;
    int id = _automationHotkeyBaseId;
    while (_automationHotkeySlots.containsKey(id)) {
      id++;
    }
    final ok = await winInput.registerHotkey(id.toString(), hotkey);
    if (ok) {
      _automationHotkeySlots[id] = slot;
      _automationHotkeys[slot] = hotkey;
    }
  }

  Future<void> unregisterAutomationHotkey(String slot) async {
    final hotkey = _automationHotkeys.remove(slot);
    if (hotkey == null) return;

    if (Platform.isWindows) {
      final winInput = _input as WindowsInput;
      final entry = _automationHotkeySlots.entries.firstWhere(
        (e) => e.value == slot,
        orElse: () => const MapEntry(-1, ''),
      );
      if (entry.key >= _automationHotkeyBaseId) {
        await winInput.unregisterHotkey(entry.key.toString());
        _automationHotkeySlots.remove(entry.key);
      }
    }
  }

  Future<void> reregisterAutomationHotkeys(Map<String, String> slotHotkeys) async {
    if (!Platform.isWindows) return;
    final winInput = _input as WindowsInput;
    for (final id in _automationHotkeySlots.keys.toList()) {
      await winInput.unregisterHotkey(id.toString());
    }
    _automationHotkeySlots.clear();
    _automationHotkeys.clear();

    int nextId = _automationHotkeyBaseId;
    for (final entry in slotHotkeys.entries) {
      if (entry.value.isEmpty) continue;
      await winInput.registerHotkey(nextId.toString(), entry.value);
      _automationHotkeySlots[nextId] = entry.key;
      _automationHotkeys[entry.key] = entry.value;
      nextId++;
    }
  }

  void dispose() {
    stop();
  }
}
