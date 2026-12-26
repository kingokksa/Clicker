
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Color, MethodChannel;
import '../models/clicker_config.dart';
import '../models/hold_trigger_key.dart';
import '../models/hotkey_config.dart';
import '../services/click_service.dart';
import '../services/macro_service.dart';
import '../services/system_tray_service.dart';
import '../services/hotkey_service.dart';
import '../services/trigger_service.dart';
import '../services/storage_service.dart';
import '../services/script_engine.dart';
import '../services/action_executor.dart';
import '../services/automation_compiler.dart';
import '../services/condition_evaluator.dart';
import '../services/key_alias_service.dart';
import '../services/exclusion_region_service.dart';
import '../services/platform/platform_input.dart';
import '../services/platform/android_input.dart';
import '../services/schedule_controller.dart';

class MobileAppState extends ChangeNotifier {
  static const _platformChannel = MethodChannel('com.clicker.pro/platform');
  static final StreamController<void> _emergencyStopController =
      StreamController<void>.broadcast();
  static Stream<void> get onEmergencyStopSignal =>
      _emergencyStopController.stream;
  static void broadcastEmergencyStop() {
    _emergencyStopController.add(null);
  }

  late final StorageService _storage;
  late final PlatformInput _platformInput;
  late final ClickService _clickService;
  late final MacroService _macroService;
  late final HotkeyService _hotkeyService;
  late final TriggerService _triggerService;
  late final ActionExecutor _actionExecutor;
  late final ConditionEvaluator _conditionEvaluator;
  late final ScriptEngine _scriptEngine;

  ClickerConfig _clickerConfig = ClickerConfig(
    clickMode: ClickMode.touch,
    positionMode: PositionMode.pick,
  );
  HotkeyConfig _hotkeyConfig = HotkeyConfig();
  String _themeMode = 'dark';
  Color _accentColor = const Color(0xFF7C4DFF);
  bool _uiAnimations = true;

  ClickerStatus _clickerStatus = ClickerStatus.idle;
  MacroStatus _macroStatus = MacroStatus.idle;
  int _clickCount = 0;
  int _recordingEventCount = 0;
  int _playbackEventIndex = 0;
  int _playbackTotalEvents = 0;
  String _macroError = '';
  String _clickError = '';
  bool _isInitialized = false;

  List<ScriptModel> _automations = [];
  List<String> _profiles = [];

  List<HoldTriggerKey> _holdTriggerKeys = [];

  late final ScheduleController _schedules;

  ClickerConfig get clickerConfig => _clickerConfig;
  HotkeyConfig get hotkeyConfig => _hotkeyConfig;
  String get themeMode => _themeMode;
  Color get accentColor => _accentColor;
  bool get uiAnimations => _uiAnimations;
  ClickService get clickService => _clickService;
  ClickerStatus get clickerStatus => _clickerStatus;
  MacroStatus get macroStatus => _macroStatus;
  int get clickCount => _clickCount;
  int get recordingEventCount => _recordingEventCount;
  int get playbackEventIndex => _playbackEventIndex;
  int get playbackTotalEvents => _playbackTotalEvents;
  String get macroError => _macroError;
  String get clickError => _clickError;
  bool get isInitialized => _isInitialized;
  List<ScriptModel> get automations => List.unmodifiable(_automations);
  ScriptEngine get scriptEngine => _scriptEngine;

  ScriptStatus get scriptStatus => _scriptEngine.status;
  bool get scriptEngineEnabled => _clickerConfig.scriptEngineEnabled;
  List<String> get profiles => List.unmodifiable(_profiles);
  List<HoldTriggerKey> get holdTriggerKeys => List.unmodifiable(_holdTriggerKeys);
  bool get isClickerRunning => _clickerStatus == ClickerStatus.running;
  bool get isFloatingPanelVisible => _floatingPanelVisible;
  bool get isRecording =>
      _macroStatus == MacroStatus.recording ||
      _macroStatus == MacroStatus.paused;
  bool get isPaused => _macroStatus == MacroStatus.paused;
  bool get isPlaying => _scriptEngine.isRunning;
  PlatformInput get platformInput => _platformInput;
  TriggerService get triggerService => _triggerService;

  bool _floatingPanelVisible = false;

  void clearMacroError() {
    _macroError = '';
    notifyListeners();
  }

  void clearClickError() {
    _clickError = '';
    notifyListeners();
  }

  Future<void> init() async {
    try {
      _storage = StorageService();
      await _storage.init();
      await ExclusionRegionService.instance.load();
      await KeyAliasService.instance.ensureLoaded();

      SystemTrayService().registerExternalHandler((call) async {
        switch (call.method) {
          case 'onFloatingToggle':
            toggleClicker();
            break;
          case 'onConfigChange':
            final args = call.arguments as Map?;
            if (args != null) {
              _handleFloatingConfigChange(args);
            }
            break;
          case 'onFloatingPickResult':
            final args = call.arguments as Map?;
            if (args != null) {
              final x = args['x'] as int;
              final y = args['y'] as int;
              _handleFloatingPickResult(x, y);
            }
            break;
          case 'onFloatingAreaResult':
            final args = call.arguments as Map?;
            if (args != null) {
              final x1 = args['x1'] as int;
              final y1 = args['y1'] as int;
              final x2 = args['x2'] as int;
              final y2 = args['y2'] as int;
              _handleFloatingAreaResult(x1, y1, x2, y2);
            }
            break;
          case 'onEmergencyStop':
            emergencyStop();
            break;
          case 'onFloatingPause':
            ClickService.floatingPanelPaused = true;
            break;
          case 'onFloatingResume':
            ClickService.floatingPanelPaused = false;
            break;
        }
        return null;
      });

      if (Platform.isAndroid) {
        _platformInput = AndroidInput();
      } else if (Platform.isIOS) {
        _platformInput = AndroidInput();
      } else {
        _platformInput = AndroidInput();
      }

      _clickerConfig = _storage.loadClickerConfig().copyWith(
        clickMode: ClickMode.touch,
      );
      _hotkeyConfig = _storage.loadHotkeyConfig();
      _themeMode = _storage.themeMode;
      _accentColor = Color(_storage.accentColorValue);
      _uiAnimations = _storage.uiAnimations;
      _profiles = _storage.listProfiles();

      _clickService = ClickService(_platformInput);
      _clickService.updateConfig(_clickerConfig);
      _clickService.onConfigChanged = setClickerConfig;

      _conditionEvaluator = ConditionEvaluator();
      _actionExecutor = ActionExecutor(_platformInput);
      _actionExecutor.getConfig = () => _clickerConfig;
      _actionExecutor.evaluateCondition = _conditionEvaluator.evaluate;
      _actionExecutor.doStartClicker = () async => _clickService.start();
      _actionExecutor.doStopClicker = () async => _clickService.stop();
      _actionExecutor.doStopAll = () async {
        _clickService.stop();
        _scriptEngine.stop();
      };
      _actionExecutor.resolveMacro = _resolveAutomationProgram;
      _actionExecutor.resolveScript = _resolveAutomationProgram;

      _scriptEngine = ScriptEngine(_actionExecutor);
      _scriptEngine.onStatusChanged = (_) => notifyListeners();
      _scriptEngine.onLog = (_) {};
      _scriptEngine.onError = (message) {
        _macroError = message;
        notifyListeners();
      };
      _scriptEngine.onProgress = (index, total) {
        _playbackEventIndex = index;
        _playbackTotalEvents = total;
        notifyListeners();
      };

      _macroService = MacroService(_platformInput, _actionExecutor);
      _macroService.getConfig = () => _clickerConfig;

      _hotkeyService = HotkeyService(_platformInput);
      _hotkeyService.updateConfig(_hotkeyConfig);

      _triggerService = TriggerService(
        input: _platformInput,
        hotkeyService: _hotkeyService,
        getClickService: () => _clickService,
        getAutomations: () => _automations,
        runAutomation: (automation) => runAutomation(automation),
        isAutoClickEnabled: () => _clickerConfig.autoClickEnabled,
        onRunAutomation: (name) async {
          for (final a in _automations) {
            if (a.name == name) {
              await runAutomation(a);
              return;
            }
          }
        },
      );
      await _triggerService.load();
      _triggerService.start();

      _clickService.onStatusChanged = (status, count) {
        _clickerStatus = status;
        _clickCount = count;
        _updateFloatingPanel();
        notifyListeners();
      };

      _clickService.onError = (message) {
        _clickError = message;
        notifyListeners();
        Future.delayed(const Duration(seconds: 5), () {
          if (_clickError == message) {
            _clickError = '';
            notifyListeners();
          }
        });
      };

      _platformInput.onFastClickerStopped = (count, generation) {
        _clickService.handleNativeClickerStopped(count, generation: generation);
      };

      _macroService.onStatusChanged = (status) {
        _macroStatus = status;
        notifyListeners();
      };

      _macroService.onRecordingUpdate = (count) {
        _recordingEventCount = count;
        notifyListeners();
      };

      _macroService.onError = (message) {
        _macroError = message;
        notifyListeners();
        Future.delayed(const Duration(seconds: 5), () {
          if (_macroError == message) {
            _macroError = '';
            notifyListeners();
          }
        });
      };

      _macroService.onRecordingStopRequest = () async {
        if (_macroService.recordingEvents.isNotEmpty) {
          await stopRecording(name: '录制');
        } else {
          cancelRecording();
        }
      };

      _hotkeyService.onStartStopClicker = () {
        _clickService.toggle();
      };
      _hotkeyService.onStartStopRecording = () async {
        if (_macroService.isRecording) {
          _macroService.pauseRecording();
          notifyListeners();
        } else {
          await _macroService.startRecording();
          notifyListeners();
        }
      };
      _hotkeyService.onEmergencyStop = () {
        _clickService.stop();
        _scriptEngine.stop();
        _macroService.cancelRecording();
        broadcastEmergencyStop();
        notifyListeners();
      };
      _hotkeyService.onPlayMacro = () {
        if (_automations.isNotEmpty && !_scriptEngine.isRunning) {
          _scriptEngine.run(_automations.first);
        }
      };
      _hotkeyService.onAutomationHotkey = (slot) {
        if (!_clickerConfig.scriptEngineEnabled) return;
        if (_scriptEngine.isRunning) return;
        final prefixes = [
          HotkeyService.macroSlotPrefix,
          HotkeyService.scriptSlotPrefix,
        ];
        for (final prefix in prefixes) {
          if (!slot.startsWith(prefix)) continue;
          final id = slot.substring(prefix.length);
          final automation =
              _automations.where((a) => a.id == id).firstOrNull;
          if (automation != null) _scriptEngine.run(automation);
          return;
        }
      };

      _hotkeyService.start();

      _automations = await _storage.loadAllAutomations();
      await _reregisterAutomationHotkeys();

      _holdTriggerKeys = _storage.loadHoldTriggerKeys();
      _registerHoldTriggerKeys();

      _initScheduleController();
      _schedules.start();

      _isInitialized = true;
      notifyListeners();

      if (Platform.isAndroid && _storage.floatingPanelVisible) {
        Future.delayed(const Duration(milliseconds: 500), () {
          showFloatingPanel();
        });
      }
    } catch (e) {
      _isInitialized = true;
      notifyListeners();
    }
  }


  void setClickerConfig(ClickerConfig config) {
    _clickerConfig = config;
    _clickService.updateConfig(config);
    _storage.saveClickerConfig(config);
    notifyListeners();
  }

  void toggleClicker() {
    if (!_clickerConfig.autoClickEnabled && !_clickService.isRunning) return;
    _clickService.toggle();
    _updateFloatingPanel();
  }

  void stopClicker() => _clickService.stop();


  void _initScheduleController() {
    _schedules = ScheduleController(
      readSchedules: () => _clickerConfig.schedules,
      writeSchedules: (list) =>
          setClickerConfig(_clickerConfig.copyWith(schedules: list)),
      actions: _MobileScheduleActions(this),
    );
  }

  void addSchedule() => _schedules.add();

  void removeScheduleAt(int index) => _schedules.removeAt(index);

  void updateScheduleAt(int index, ClickerSchedule ns, {bool rearm = false}) =>
      _schedules.updateAt(index, ns, rearm: rearm);

  void emergencyStop() {
    _clickService.stop();
    _macroService.stopPlayback();
    _macroService.cancelRecording();
    _scriptEngine.stop();
    _triggerService.stop();
    broadcastEmergencyStop();
  }


  Future<bool> checkOverlayPermission() async {
    try {
      final result = await _platformChannel.invokeMethod<bool>('checkOverlayPermission');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestOverlayPermission() async {
    try {
      await _platformChannel.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  Future<void> showFloatingPanel() async {
    try {
      await _platformChannel.invokeMethod('showFloatingPanel');
      _floatingPanelVisible = true;
      _storage.setFloatingPanelVisible(true);
      _updateFloatingPanel();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> hideFloatingPanel() async {
    try {
      await _platformChannel.invokeMethod('hideFloatingPanel');
      _floatingPanelVisible = false;
      _storage.setFloatingPanelVisible(false);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _updateFloatingPanel() async {
    if (!_floatingPanelVisible) return;
    try {
      await _platformChannel.invokeMethod('updateFloatingPanel', {
        'running': isClickerRunning,
      });
      await _platformChannel.invokeMethod('updateFloatingPanelConfig', {
        'touchAction': _clickerConfig.touchAction.name,
        'intervalMs': _clickerConfig.intervalMs.round(),
        'repeatMode': _clickerConfig.repeatMode.name,
        'repeatCount': _clickerConfig.repeatCount,
        'themeColor': _accentColor.toARGB32(),
      });
    } catch (_) {}
  }

  void _handleFloatingConfigChange(Map args) {
    var config = _clickerConfig;
    if (args.containsKey('touchAction')) {
      final action = TouchAction.values.firstWhere(
        (a) => a.name == args['touchAction'],
        orElse: () => TouchAction.tap,
      );
      config = config.copyWith(touchAction: action);
    }
    if (args.containsKey('intervalMs')) {
      config = config.copyWith(intervalMs: (args['intervalMs'] as num).toDouble());
    }
    if (args.containsKey('repeatMode')) {
      final mode = ClickRepeatMode.values.firstWhere(
        (m) => m.name == args['repeatMode'],
        orElse: () => ClickRepeatMode.infinite,
      );
      config = config.copyWith(repeatMode: mode);
    }
    if (args.containsKey('repeatCount')) {
      config = config.copyWith(repeatCount: (args['repeatCount'] as num).toInt());
    }
    if (config != _clickerConfig) {
      _clickerConfig = config;
      _clickService.updateConfig(config);
      _storage.saveClickerConfig(config);
      notifyListeners();
    }
  }

  void _handleFloatingPickResult(int x, int y) {
    var config = _clickerConfig;
    switch (config.touchAction) {
      case TouchAction.tap:
      case TouchAction.longPress:
        config = config.copyWith(fixedX: x, fixedY: y);
        break;
      case TouchAction.drag:
        if (config.dragStartX == 0 && config.dragStartY == 0) {
          config = config.copyWith(dragStartX: x, dragStartY: y);
        } else {
          config = config.copyWith(dragEndX: x, dragEndY: y);
        }
        break;
      case TouchAction.swipe:
        if (config.swipeStartX == 0 && config.swipeStartY == 0) {
          config = config.copyWith(swipeStartX: x, swipeStartY: y);
        } else {
          config = config.copyWith(swipeEndX: x, swipeEndY: y);
        }
        break;
    }
    if (config != _clickerConfig) {
      _clickerConfig = config;
      _clickService.updateConfig(config);
      _storage.saveClickerConfig(config);
      notifyListeners();
    }
  }

  void _handleFloatingAreaResult(int x1, int y1, int x2, int y2) {
    var config = _clickerConfig;
    switch (config.touchAction) {
      case TouchAction.drag:
        config = config.copyWith(
          dragStartX: x1, dragStartY: y1,
          dragEndX: x2, dragEndY: y2,
        );
        break;
      case TouchAction.swipe:
        config = config.copyWith(
          swipeStartX: x1, swipeStartY: y1,
          swipeEndX: x2, swipeEndY: y2,
        );
        break;
      default:
        config = config.copyWith(
          fixedX: (x1 + x2) ~/ 2, fixedY: (y1 + y2) ~/ 2,
        );
        break;
    }
    if (config != _clickerConfig) {
      _clickerConfig = config;
      _clickService.updateConfig(config);
      _storage.saveClickerConfig(config);
      notifyListeners();
    }
  }


  Future<void> startRecording() => _macroService.startRecording();

  void pauseRecording() => _macroService.pauseRecording();

  Future<void> stopRecording({String name = '录制'}) async {
    final macro = _macroService.stopRecording(name: name);
    if (macro.events.isEmpty) {
      _macroError = '未捕获到任何操作，未保存';
      notifyListeners();
      return;
    }
    _macroError = '';
    await addAutomation(ScriptModel(
      id: macro.id,
      name: macro.name,
      commands: AutomationCompiler.macroEventsToCommands(macro.events),
      enabled: macro.enabled,
      createdAt: macro.createdAt,
      config: macro.executionConfig,
    ));
  }

  void cancelRecording() => _macroService.cancelRecording();

  Future<void> setScriptEngineEnabled(bool enabled) async {
    _clickerConfig = _clickerConfig.copyWith(scriptEngineEnabled: enabled);
    _storage.saveClickerConfig(_clickerConfig);
    if (!enabled && _scriptEngine.isRunning) {
      _scriptEngine.stop();
    }
    await _reregisterAutomationHotkeys();
    notifyListeners();
  }

  Future<void> addAutomation(ScriptModel automation) async {
    _automations.insert(0, automation);
    await _storage.saveAutomation(automation);
    await _reregisterAutomationHotkeys();
    notifyListeners();
  }

  Future<void> updateAutomation(ScriptModel automation) async {
    final index =
        _automations.indexWhere((a) => a.id == automation.id);
    if (index < 0) {
      await addAutomation(automation);
      return;
    }
    _automations[index] = automation;
    await _storage.saveAutomation(automation);
    await _reregisterAutomationHotkeys();
    notifyListeners();
  }

  Future<void> removeAutomation(String id) async {
    _automations.removeWhere((a) => a.id == id);
    await _storage.deleteAutomation(id);
    await _reregisterAutomationHotkeys();
    notifyListeners();
  }

  Future<void> runAutomation(ScriptModel automation) async {
    _macroError = '';
    await _scriptEngine.run(automation);
  }

  void stopAutomation() => _scriptEngine.stop();

  Future<void> _reregisterAutomationHotkeys() async {
    final slots = <String, String>{};
    if (_clickerConfig.scriptEngineEnabled) {
      for (final automation in _automations) {
        final hotkey = automation.hotkey;
        if (!automation.enabled || hotkey == null || hotkey.isEmpty) continue;
        slots['${HotkeyService.macroSlotPrefix}${automation.id}'] = hotkey;
      }
    }
    await _hotkeyService.reregisterAutomationHotkeys(slots);
  }

  AutomationProgram? _resolveAutomationProgram(String target) {
    final automation = _automations
        .where((a) => a.id == target || a.name == target)
        .firstOrNull;
    if (automation == null) return null;
    return AutomationProgram(
      label: '自动化 "${automation.name}"',
      kind: 'automation',
      actions: AutomationCompiler.fromScript(automation),
      config: automation.config,
    );
  }


  void setHotkeyConfig(HotkeyConfig config) {
    _hotkeyConfig = config;
    _hotkeyService.updateConfig(config);
    _storage.saveHotkeyConfig(config);
    notifyListeners();
  }


  void setThemeMode(String mode) {
    _themeMode = mode;
    _storage.setThemeMode(mode);
    notifyListeners();
  }

  void setAccentColor(Color color) {
    _accentColor = color;
    _storage.setAccentColorValue(color.toARGB32());
    _updateFloatingPanel();
    notifyListeners();
  }

  void setUiAnimations(bool value) {
    _uiAnimations = value;
    _storage.setUiAnimations(value);
    notifyListeners();
  }


  Future<void> saveProfile(String name) async {
    await _storage.saveProfile(name, _clickerConfig);
    if (!_profiles.contains(name)) {
      _profiles.add(name);
    }
    notifyListeners();
  }

  void loadProfile(String name) {
    final config = _storage.loadProfile(name);
    if (config != null) {
      _clickerConfig = config;
      _clickService.updateConfig(config);
      notifyListeners();
    }
  }

  Future<void> deleteProfile(String name) async {
    await _storage.deleteProfile(name);
    _profiles.remove(name);
    notifyListeners();
  }


  Future<bool> exportConfig() => _storage.exportConfigToFile(
        clickerConfig: _clickerConfig,
        hotkeyConfig: _hotkeyConfig,
        themeMode: _themeMode,
        alwaysOnTop: false,
        holdTriggerKeys: _holdTriggerKeys,
        accentColorValue: _accentColor.toARGB32(),
        uiAnimations: _uiAnimations,
      );

  Future<ImportResult> importConfig() async {
    final result = await _storage.importConfigFromFile();
    if (result.success) {
      if (result.clickerConfig != null) {
        _clickerConfig = result.clickerConfig!;
        _clickService.updateConfig(_clickerConfig);
      }
      if (result.hotkeyConfig != null) {
        _hotkeyConfig = result.hotkeyConfig!;
        _hotkeyService.updateConfig(_hotkeyConfig);
      }
      if (result.themeMode != null) _themeMode = result.themeMode!;
      if (result.accentColorValue != null) {
        _accentColor = Color(result.accentColorValue!);
      }
      if (result.uiAnimations != null) _uiAnimations = result.uiAnimations!;
      if (result.holdTriggerKeys != null) {
        _holdTriggerKeys = result.holdTriggerKeys!;
      }
      _automations = await _storage.loadAllAutomations();
      _profiles = _storage.listProfiles();
      notifyListeners();
    }
    return result;
  }


  void setHoldTriggerKeys(List<HoldTriggerKey> keys) {
    _holdTriggerKeys = keys;
    _storage.saveHoldTriggerKeys(keys);
    _registerHoldTriggerKeys();
    notifyListeners();
  }

  void addHoldTriggerKey(HoldTriggerKey key) {
    _holdTriggerKeys = [..._holdTriggerKeys, key];
    _storage.saveHoldTriggerKeys(_holdTriggerKeys);
    _registerHoldTriggerKeys();
    notifyListeners();
  }

  /// 把启用的按住触发项交给无障碍服务，按住硬件键时连续执行。
  void _registerHoldTriggerKeys() {
    if (!Platform.isAndroid) return;
    final configs = _holdTriggerKeys
        .where((k) => k.enabled)
        .map((k) => <String, dynamic>{
              'triggerKey': k.triggerKey,
              'action': k.action == HoldTriggerAction.touchLongPress
                  ? 'touchLongPress'
                  : 'tap',
              'intervalMs': k.intervalMs.toInt(),
              'targetX': k.targetX,
              'targetY': k.targetY,
            })
        .toList();
    _platformInput.invokeMethod('registerHoldTriggerKeys', configs);
  }

  void updateHoldTriggerKey(String id, HoldTriggerKey key) {
    _holdTriggerKeys = [
      for (final k in _holdTriggerKeys)
        if (k.id == id) key else k,
    ];
    _storage.saveHoldTriggerKeys(_holdTriggerKeys);
    _registerHoldTriggerKeys();
    notifyListeners();
  }

  void removeHoldTriggerKey(String id) {
    _holdTriggerKeys = _holdTriggerKeys.where((k) => k.id != id).toList();
    _storage.saveHoldTriggerKeys(_holdTriggerKeys);
    _registerHoldTriggerKeys();
    notifyListeners();
  }


  Completer<String?>? _keyCaptureCompleter;

  Future<String?> captureKey() async {
    _keyCaptureCompleter = Completer<String?>();
    return _keyCaptureCompleter!.future;
  }

  @override
  void dispose() {
    _triggerService.stop();
    _schedules.dispose();
    _clickService.dispose();
    _macroService.dispose();
    _hotkeyService.dispose();
    super.dispose();
  }
}

class _MobileScheduleActions extends ScheduleActions {
  const _MobileScheduleActions(this.state);

  final MobileAppState state;

  @override
  void startClick() {
    if (!state._clickService.isRunning) state._clickService.start();
  }

  @override
  void stopClick() {
    if (state._clickService.isRunning) state._clickService.stop();
  }

  @override
  void playMacro(String? macroId) {
    final automation =
        state._automations.where((a) => a.id == macroId).firstOrNull;
    if (automation != null) state._scriptEngine.run(automation);
  }

  @override
  void stopMacro() {
    if (state._scriptEngine.isRunning) state._scriptEngine.stop();
  }

  @override
  void runScript(String? scriptId) {
    final automation =
        state._automations.where((a) => a.id == scriptId).firstOrNull;
    if (automation != null) state._scriptEngine.run(automation);
  }

  @override
  void stopScript() {
    if (state._scriptEngine.isRunning) state._scriptEngine.stop();
  }
}
