
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, Color, PlatformException;
import '../models/clicker_config.dart';
import '../models/hold_trigger_key.dart';
import '../models/hotkey_config.dart';
import '../services/click_service.dart';
import '../services/macro_service.dart';
import '../services/hotkey_service.dart';
import '../services/trigger_service.dart';
import '../services/storage_service.dart';
import '../services/launch_service.dart';
import '../services/window_detect_service.dart';
import '../services/script_engine.dart';
import '../services/action_executor.dart';
import '../services/condition_evaluator.dart';
import '../services/automation_compiler.dart';
import '../services/raw_input_service.dart';
import 'api/api_action.dart';
import 'api/api_capabilities.dart';
import 'api/api_server.dart';
import '../services/vision_service.dart';
import '../services/vision_overlay_service.dart';
import '../services/local_storage.dart';
import '../services/exclusion_region_service.dart';
import 'plugin/plugin_api.dart';
import 'plugin/plugin_host.dart';
import 'plugin/plugin_manager.dart';
import '../services/platform/platform_input.dart';
import '../services/platform/windows_input.dart';
import '../services/platform/android_input.dart';
import '../services/platform/linux_input.dart';
import '../services/system_tray_service.dart';
import '../services/schedule_controller.dart';
import '../services/key_alias_service.dart';
import 'package:window_manager/window_manager.dart';

class AppState extends ChangeNotifier {
  static final StreamController<void> _emergencyStopController = StreamController<void>.broadcast();
  static Stream<void> get onEmergencyStopSignal => _emergencyStopController.stream;
  static void broadcastEmergencyStop() {
    _emergencyStopController.add(null);
    PluginHost.instance.events.emit('emergencyStop');
  }

  late final StorageService _storage;
  late final PlatformInput _platformInput;
  late final ClickService _clickService;
  late final MacroService _macroService;
  late final HotkeyService _hotkeyService;
  late final TriggerService _triggerService;
  late final WindowDetectService _windowDetectService;
  late final ScriptEngine _scriptEngine;
  late final ActionExecutor _actionExecutor;
  late final ConditionEvaluator _conditionEvaluator;
  late final ApiActionRegistry _apiRegistry;
  late final ApiServer _apiServer;
  bool _pluginUserInputMonitor = false;
  bool _pluginGatesReady = false;

  bool _pluginEnabled(String id) =>
      !_pluginGatesReady || PluginManager.instance.isEnabled(id);

  ClickerConfig _clickerConfig = ClickerConfig();
  HotkeyConfig _hotkeyConfig = HotkeyConfig();
  String _themeMode = 'dark';
  Color _accentColor = const Color(0xFF7C4DFF);
  bool _alwaysOnTop = true;
  bool _minimizeToTray = true;
  bool _floatingAlwaysOnTop = true;
  bool _uiAnimations = true;
  bool _visionOverlayEnabled = false;
  int _backgroundHwnd = 0;
  String _backgroundTitle = '';
  bool _macroRecordMouseMove = false;
  double _uiScale = 1.15;

  ClickerStatus _clickerStatus = ClickerStatus.idle;
  bool _followClickerActive = false;
  MacroStatus _macroStatus = MacroStatus.idle;
  int _clickCount = 0;
  int _recordingEventCount = 0;
  int _playbackEventIndex = 0;
  int _playbackTotalEvents = 0;
  String _macroError = '';
  bool _isInitialized = false;

  late final ScheduleController _schedules;

  final ValueNotifier<int> clickCountNotifier = ValueNotifier<int>(0);

  List<ScriptModel> _automations = [];
  List<String> _profiles = [];

  final List<WindowRule> _windowRules = [];

  List<HoldTriggerKey> _holdTriggerKeys = [];

  int _remoteControlPort = 9876;

  ClickerConfig get clickerConfig => _clickerConfig;
  HotkeyConfig get hotkeyConfig => _hotkeyConfig;
  String get themeMode => _themeMode;
  Color get accentColor => _accentColor;
  bool get alwaysOnTop => _alwaysOnTop;
  bool get minimizeToTray => _minimizeToTray;
  bool get hasAskedMinimizeToTray => _storage.hasAskedMinimizeToTray;
  bool get floatingAlwaysOnTop => _floatingAlwaysOnTop;
  bool get uiAnimations => _uiAnimations;
  bool get visionOverlayEnabled => _visionOverlayEnabled;
  int get backgroundHwnd => _backgroundHwnd;
  String get backgroundTitle => _backgroundTitle;
  bool get macroRecordMouseMove => _macroRecordMouseMove;
  double get uiScale => _uiScale;
  ClickService get clickService => _clickService;
  ClickerStatus get clickerStatus => _clickerStatus;
  bool get followClickerActive => _followClickerActive;
  MacroStatus get macroStatus => _macroStatus;
  int get clickCount => _clickCount;
  int get recordingEventCount => _recordingEventCount;
  int get playbackEventIndex => _playbackEventIndex;
  int get playbackTotalEvents => _playbackTotalEvents;
  String get macroError => _macroError;
  bool get isInitialized => _isInitialized;

  void clearMacroError() {
    _macroError = '';
    notifyListeners();
  }
  List<ScriptModel> get automations => List.unmodifiable(_automations);
  List<String> get profiles => List.unmodifiable(_profiles);
  bool get isClickerRunning => _clickerStatus == ClickerStatus.running;
  bool get isRecording => _macroStatus == MacroStatus.recording || _macroStatus == MacroStatus.paused;
  bool get isPaused => _macroStatus == MacroStatus.paused;
  bool get isPlaying => _scriptEngine.isRunning;
  PlatformInput get platformInput => _platformInput;
  TriggerService get triggerService => _triggerService;
  WindowDetectService get windowDetectService => _windowDetectService;
  ScriptEngine get scriptEngine => _scriptEngine;
  ApiActionRegistry get apiRegistry => _apiRegistry;
  ApiServer get apiServer => _apiServer;
  List<WindowRule> get windowRules => List.unmodifiable(_windowRules);
  List<HoldTriggerKey> get holdTriggerKeys => List.unmodifiable(_holdTriggerKeys);
  int get remoteControlPort => _remoteControlPort;
  bool get isRemoteControlRunning => _apiServer.isRunning;
  bool get isWindowDetectRunning => _windowDetectService.isRunning;
  ScriptStatus get scriptStatus => _scriptEngine.status;

  void _handleLaunchIntent() {
    final name = LaunchService.takePendingRun();
    if (name == null) return;
    Future.delayed(const Duration(milliseconds: 800), () {
      if (_automations.isEmpty) return;
      ScriptModel? target;
      for (final a in _automations) {
        if (a.name == name || a.id == name) {
          target = a;
          break;
        }
      }
      target ??= _automations.where((a) => a.name.contains(name)).firstOrNull;
      if (target != null) runAutomation(target);
    });
  }

  Future<void> init() async {
    try {
      _storage = StorageService();
      await _storage.init();
      await ExclusionRegionService.instance.load();
      await KeyAliasService.instance.ensureLoaded();

      if (Platform.isWindows) {
        _platformInput = WindowsInput();
      } else if (Platform.isLinux) {
        _platformInput = LinuxInput();
      } else if (Platform.isAndroid) {
        _platformInput = AndroidInput();
      } else {
        _platformInput = WindowsInput();
      }

      _clickerConfig = _storage.loadClickerConfig();
      _hotkeyConfig = _storage.loadHotkeyConfig();
      _themeMode = _storage.themeMode;
      _accentColor = Color(_storage.accentColorValue);
      _alwaysOnTop = _storage.alwaysOnTop;
      _minimizeToTray = _storage.minimizeToTray;
      _floatingAlwaysOnTop = _storage.floatingAlwaysOnTop;
      _uiAnimations = _storage.uiAnimations;
      _visionOverlayEnabled = LocalStorage.instance.getBool('vision_overlay') ?? false;
      VisionOverlayService.instance.enabled = _visionOverlayEnabled;
      _backgroundHwnd = LocalStorage.instance.getInt('background_target_hwnd') ?? _clickerConfig.targetHwnd;
      _backgroundTitle = LocalStorage.instance.getString('background_target_title') ?? _clickerConfig.targetWindowTitle;
      if (_clickerConfig.targetHwnd != _backgroundHwnd ||
          _clickerConfig.targetWindowTitle != _backgroundTitle) {
        _clickerConfig = _clickerConfig.copyWith(
          targetHwnd: _backgroundHwnd,
          targetWindowTitle: _backgroundTitle,
        );
        _storage.saveClickerConfig(_clickerConfig);
      }
      if (Platform.isWindows) {
        VisionService.instance.setBaseCaptureWindow(_backgroundHwnd);
      }
      _macroRecordMouseMove = _storage.macroRecordMouseMove;
      _uiScale = _storage.uiScale;
      _profiles = _storage.listProfiles();

      if (_alwaysOnTop) {
        windowManager.setAlwaysOnTop(true);
      }

      _clickService = ClickService(_platformInput);
      _clickService.updateConfig(_clickerConfig);
      _clickService.onConfigChanged = setClickerConfig;
      _clickService.isHumanizeEnabled = () => _pluginEnabled('humanize');
      _clickService.isBackgroundEnabled = () =>
          _pluginEnabled('background_execution');

      _conditionEvaluator = ConditionEvaluator();
      _actionExecutor = ActionExecutor(_platformInput);
      _actionExecutor.getConfig = () => _clickerConfig;
      _actionExecutor.getBackgroundHwnd = () => _backgroundHwnd;
      _actionExecutor.isHumanizeEnabled = () => _pluginEnabled('humanize');
      _actionExecutor.evaluateCondition = _conditionEvaluator.evaluate;
      _actionExecutor.doStartClicker = () async => _clickService.start();
      _actionExecutor.doStopClicker = () async => _clickService.stop();
      _actionExecutor.doStopAll = () async => emergencyStop();
      _actionExecutor.resolveMacro = _resolveAutomationProgram;
      _actionExecutor.resolveScript = _resolveAutomationProgram;

      _macroService = MacroService(_platformInput, _actionExecutor);
      _macroService.getConfig = () => _clickerConfig;
      _macroService.recordMouseMove = _macroRecordMouseMove;

      _hotkeyService = HotkeyService(_platformInput);
      _hotkeyService.updateConfig(_hotkeyConfig);

      _windowDetectService = WindowDetectService();
      _windowDetectService.onRuleMatched = (rule) {
        loadProfile(rule.profileName);
        notifyListeners();
      };
      _windowDetectService.onWindowChanged = (_) {
        notifyListeners();
      };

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

      _apiRegistry = buildApiRegistry(this);
      _apiServer = ApiServer(registry: _apiRegistry, port: _remoteControlPort);

      _clickService.onStatusChanged = (status, count) {
        final statusChanged = _clickerStatus != status;
        _clickerStatus = status;
        _clickCount = count;
        clickCountNotifier.value = count;
        if (statusChanged) notifyListeners();
        _syncUserInputMonitor();
      };

      _clickService.onFollowChanged = (following) {
        _followClickerActive = following;
        notifyListeners();
      };

      RawInputService.instance.onUserInput = (kind, vk, message, delta) {
        _clickService.noteUserInput();
        PluginHost.instance.events.emit('userInput');
      };

      _platformInput.onFastClickerStopped = (count, generation) {
        _clickService.handleNativeClickerStopped(count, generation: generation);
      };

      SystemTrayService().platformInput = _platformInput;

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
      _hotkeyService.onEmergencyStop = emergencyStop;
      _hotkeyService.onPlayMacro = () {
        if (!_pluginEnabled('automation')) return;
        if (_automations.isNotEmpty && !_scriptEngine.isRunning) {
          _scriptEngine.run(_automations.first);
        }
      };
      _hotkeyService.onAutomationHotkey = (slot) {
        if (!_pluginEnabled('automation')) return;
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
      _hotkeyService.onHoldTriggerStart = () {
        if (_clickerConfig.holdTriggerEnabled && !_clickService.isRunning) {
          _clickService.start();
        }
      };
      _hotkeyService.onHoldTriggerStop = () {
        if (_clickerConfig.holdTriggerEnabled && _clickService.isRunning) {
          _clickService.stop();
        }
      };
      _hotkeyService.onBackgroundClick = () {
        if (!_pluginEnabled('background_execution')) return;
        if (_clickerConfig.backgroundExecutionEnabled && _clickerConfig.targetHwnd != 0) {
          _clickService.toggle();
        }
      };
      _hotkeyService.start();

      _triggerService = TriggerService(
        input: _platformInput,
        hotkeyService: _hotkeyService,
        getBackgroundHwnd: () => _backgroundHwnd,
        isBackgroundEnabled: () =>
            _pluginEnabled('background_execution') &&
            _clickerConfig.backgroundExecutionEnabled,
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

      _initScheduleController();

      _holdTriggerKeys = _storage.loadHoldTriggerKeys();

      _platformInput.onKeyCaptured = (keyName) {
        _keyCaptureCompleter?.complete(keyName);
        _keyCaptureCompleter = null;
      };

      _automations = await _storage.loadAllAutomations();

      _handleLaunchIntent();

      PluginHost.instance.setServices(PluginHostServices(
        mouseDown: (x, y, button) =>
            _platformInput.mouseDown(x: x, y: y, button: button),
        mouseUp: (x, y, button) =>
            _platformInput.mouseUp(x: x, y: y, button: button),
        keyDown: (key) => _platformInput.keyPress(key),
        keyUp: (key) => _platformInput.keyRelease(key),
        moveCursor: (x, y) => _platformInput.mouseMove(x, y),
        moveCursorBy: (dx, dy) => _platformInput.mouseMoveBy(dx, dy),
        scroll: (dx, dy) => _platformInput.mouseScroll(dx: dx, dy: dy),
        captureScreen: (x, y, w, h) =>
            VisionService.instance.captureScreenRect(x, y, w, h),
        showNotification: (title, message) {
          debugPrint('[plugin-notification] $title: $message');
        },
        readClipboard: () async =>
            (await Clipboard.getData('text/plain'))?.text,
        writeClipboard: (text) =>
            Clipboard.setData(ClipboardData(text: text)),
        registerHotkey: (slot, hotkey, handler) =>
            _hotkeyService.registerDynamicHotkey(slot, hotkey, handler),
        unregisterHotkey: (slot) =>
            _hotkeyService.unregisterDynamicHotkey(slot),
        setUserInputMonitor: (enabled) {
          _pluginUserInputMonitor = enabled;
          _syncUserInputMonitor();
        },
        notifyHostChanged: notifyListeners,
      ));
      await PluginManager.instance.initialize();
      _pluginGatesReady = true;
      PluginManager.instance.addListener(_onPluginChanged);
      await _applyPluginGates();

      _isInitialized = true;
      notifyListeners();
    } catch (e) {
      _isInitialized = true;
      notifyListeners();
    }
  }


  void setClickerConfig(ClickerConfig config) {
    final targetChanged = config.targetHwnd != _backgroundHwnd ||
        config.targetWindowTitle != _backgroundTitle;
    final backgroundModeChanged = config.backgroundExecutionEnabled !=
        _clickerConfig.backgroundExecutionEnabled;
    _clickerConfig = config;
    _clickService.updateConfig(config);
    _storage.saveClickerConfig(config);
    if (targetChanged) {
      _applyBackgroundTarget(config.targetHwnd, config.targetWindowTitle);
    } else if (backgroundModeChanged) {
      _registerHoldTriggerKeys();
    }
    notifyListeners();
    _syncUserInputMonitor();
  }

  void setBackgroundTarget(int hwnd, String title) {
    if (_backgroundHwnd == hwnd && _backgroundTitle == title) return;
    _applyBackgroundTarget(hwnd, title);
    final config = _clickerConfig;
    if (config.targetHwnd != hwnd || config.targetWindowTitle != title) {
      _clickerConfig = config.copyWith(targetHwnd: hwnd, targetWindowTitle: title);
      _clickService.updateConfig(_clickerConfig);
      _storage.saveClickerConfig(_clickerConfig);
    }
    notifyListeners();
  }

  void _applyBackgroundTarget(int hwnd, String title) {
    _backgroundHwnd = hwnd;
    _backgroundTitle = title;
    LocalStorage.instance.setInt('background_target_hwnd', hwnd);
    LocalStorage.instance.setString('background_target_title', title);
    if (Platform.isWindows) {
      VisionService.instance.setBaseCaptureWindow(hwnd);
    }
    _registerHoldTriggerKeys();
  }

  Future<void> _syncUserInputMonitor() async {
    final want = (_clickerConfig.userInterventionEnabled &&
            _clickerStatus == ClickerStatus.running) ||
        _pluginUserInputMonitor;
    if (!want && !RawInputService.instance.monitoring) return;
    await RawInputService.instance.setUserInputMonitor(want);
  }

  void toggleClicker() {
    if (!_clickerConfig.autoClickEnabled && !_clickService.isRunning) return;
    _clickService.toggle();
  }

  void stopClicker() => _clickService.stop();

  void emergencyStop() {
    _clickService.stop();
    _macroService.stopPlayback();
    _macroService.cancelRecording();
    _scriptEngine.stop();
    _triggerService.stop();
    unawaited(_triggerService.clearHotkeys());
    _schedules.stop();
    _hotkeyService.cancelHoldTrigger();
    _registerHoldTriggerKeys();
    broadcastEmergencyStop();
    notifyListeners();
  }

  bool get schedulesRunning => _schedules.isRunning;

  void setSchedulesRunning(bool running) {
    if (running) {
      if (!_pluginEnabled('schedule')) return;
      _schedules.start();
    } else {
      _schedules.stop();
    }
    notifyListeners();
  }


  Future<void> setWindowAutoDetectEnabled(bool enabled) async {
    _clickerConfig = _clickerConfig.copyWith(windowAutoDetectEnabled: enabled);
    _storage.saveClickerConfig(_clickerConfig);
    if (enabled) {
      _windowDetectService.start();
    } else {
      _windowDetectService.stop();
    }
    notifyListeners();
  }

  void addWindowRule(WindowRule rule) {
    _windowRules.add(rule);
    _windowDetectService.addRule(rule);
    notifyListeners();
  }

  void removeWindowRule(String id) {
    _windowRules.removeWhere((r) => r.id == id);
    _windowDetectService.removeRule(id);
    notifyListeners();
  }

  void setImageRecognitionEnabled(bool enabled) {
    _clickerConfig = _clickerConfig.copyWith(imageRecognitionEnabled: enabled);
    _storage.saveClickerConfig(_clickerConfig);
    notifyListeners();
  }

  Future<void> setScriptEngineEnabled(bool enabled) async {
    _clickerConfig = _clickerConfig.copyWith(scriptEngineEnabled: enabled);
    _storage.saveClickerConfig(_clickerConfig);
    if (!enabled && _scriptEngine.status == ScriptStatus.running) {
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
    if (!_pluginEnabled('automation')) return;
    await _scriptEngine.run(automation);
  }

  void stopAutomation() {
    _scriptEngine.stop();
  }

  Future<void> _reregisterAutomationHotkeys() async {
    final slots = <String, String>{};
    if (_pluginEnabled('automation') && _clickerConfig.scriptEngineEnabled) {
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

  Future<void> setRemoteControlEnabled(bool enabled) async {
    _clickerConfig = _clickerConfig.copyWith(remoteControlEnabled: enabled);
    _storage.saveClickerConfig(_clickerConfig);
    if (enabled && _pluginEnabled('external_api')) {
      await _apiServer.start(port: _remoteControlPort);
    } else {
      await _apiServer.stop();
    }
    notifyListeners();
  }

  void _onPluginChanged() {
    if (!_pluginGatesReady) return;
    unawaited(_applyPluginGates());
  }

  Future<void> _applyPluginGates() async {
    if (_pluginGatesReady == false) return;
    if (_pluginEnabled('trigger')) {
      _triggerService.start();
      await _triggerService.syncHotkeys();
    } else {
      _triggerService.stop();
      await _triggerService.clearHotkeys();
    }
    if (_pluginEnabled('schedule')) {
      _schedules.start();
    } else {
      _schedules.stop();
    }
    if (_pluginEnabled('hold_trigger')) {
      _registerHoldTriggerKeys();
    } else {
      _unregisterHoldTriggerKeys();
    }
    if (!_pluginEnabled('automation') && _scriptEngine.isRunning) {
      _scriptEngine.stop();
    }
    KeyAliasService.instance.enabled = _pluginEnabled('key_alias');
    await _reregisterAutomationHotkeys();
    if (_pluginEnabled('external_api') &&
        _clickerConfig.remoteControlEnabled) {
      if (!_apiServer.isRunning) {
        await _apiServer.start(port: _remoteControlPort);
      }
    } else if (_apiServer.isRunning) {
      await _apiServer.stop();
    }
    notifyListeners();
  }

  void setRemoteControlPort(int port) {
    _remoteControlPort = port;
    _apiServer.port = port;
    if (_apiServer.isRunning) {
      _apiServer.stop().then((_) {
        _apiServer.start(port: port);
      });
    }
    notifyListeners();
  }


  Future<void> startRecording() => _macroService.startRecording();

  void pauseRecording() => _macroService.pauseRecording();

  Future<void> stopRecording({String name = '录制'}) async {
    final macro = _macroService.stopRecording(name: name);
    final automation = ScriptModel(
      id: macro.id,
      name: macro.name,
      commands: AutomationCompiler.macroEventsToCommands(macro.events),
      enabled: macro.enabled,
      createdAt: macro.createdAt,
      config: macro.executionConfig,
    );
    await addAutomation(automation);
  }

  void cancelRecording() => _macroService.cancelRecording();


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
    notifyListeners();
  }

  void setAlwaysOnTop(bool value) {
    _alwaysOnTop = value;
    _storage.setAlwaysOnTop(value);
    windowManager.setAlwaysOnTop(value);
    notifyListeners();
  }

  void setMinimizeToTray(bool value) {
    _minimizeToTray = value;
    _storage.setMinimizeToTray(value);
    notifyListeners();
  }

  void setFloatingAlwaysOnTop(bool value) {
    _floatingAlwaysOnTop = value;
    _storage.setFloatingAlwaysOnTop(value);
    notifyListeners();
  }

  void setUiAnimations(bool value) {
    _uiAnimations = value;
    _storage.setUiAnimations(value);
    notifyListeners();
  }

  void setVisionOverlayEnabled(bool value) {
    _visionOverlayEnabled = value;
    VisionOverlayService.instance.enabled = value;
    LocalStorage.instance.setBool('vision_overlay', value);
    notifyListeners();
  }

  void setMacroRecordMouseMove(bool value) {
    _macroRecordMouseMove = value;
    _macroService.recordMouseMove = value;
    _storage.setMacroRecordMouseMove(value);
    notifyListeners();
  }

  void setUiScale(double value) {
    _uiScale = value.clamp(0.8, 1.8);
    _storage.setUiScale(_uiScale);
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


  void _initScheduleController() {
    _schedules = ScheduleController(
      readSchedules: () => _clickerConfig.schedules,
      writeSchedules: (list) =>
          setClickerConfig(_clickerConfig.copyWith(schedules: list)),
      actions: _AppScheduleActions(this),
    );
  }

  void addSchedule() => _schedules.add();

  void removeScheduleAt(int index) => _schedules.removeAt(index);

  void updateScheduleAt(int index, ClickerSchedule ns, {bool rearm = false}) =>
      _schedules.updateAt(index, ns, rearm: rearm);


  Future<bool> exportConfig() => _storage.exportConfigToFile(
    clickerConfig: _clickerConfig,
    hotkeyConfig: _hotkeyConfig,
    themeMode: _themeMode,
    alwaysOnTop: _alwaysOnTop,
    holdTriggerKeys: _holdTriggerKeys,
    accentColorValue: _accentColor.toARGB32(),
    uiAnimations: _uiAnimations,
    uiScale: _uiScale,
    macroRecordMouseMove: _macroRecordMouseMove,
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
      if (result.alwaysOnTop != null) _alwaysOnTop = result.alwaysOnTop!;
      if (result.accentColorValue != null) {
        _accentColor = Color(result.accentColorValue!);
      }
      if (result.uiAnimations != null) _uiAnimations = result.uiAnimations!;
      if (result.uiScale != null) _uiScale = result.uiScale!;
      if (result.macroRecordMouseMove != null) {
        _macroRecordMouseMove = result.macroRecordMouseMove!;
        _macroService.recordMouseMove = _macroRecordMouseMove;
      }
      _automations = await _storage.loadAllAutomations();
      _profiles = _storage.listProfiles();
      if (result.holdTriggerKeys != null) {
        _holdTriggerKeys = result.holdTriggerKeys!;
        _registerHoldTriggerKeys();
      }
      notifyListeners();
    }
    return result;
  }

  @override
  void dispose() {
    PluginManager.instance.removeListener(_onPluginChanged);
    _triggerService.stop();
    _schedules.dispose();
    _clickService.dispose();
    _macroService.dispose();
    _hotkeyService.dispose();
    _windowDetectService.dispose();
    _scriptEngine.dispose();
    _apiServer.dispose();
    _unregisterHoldTriggerKeys();
    super.dispose();
  }


  Completer<String?>? _keyCaptureCompleter;

  Future<String?> captureKey() async {
    if (_keyCaptureCompleter != null && !_keyCaptureCompleter!.isCompleted) {
      _keyCaptureCompleter!.completeError('Cancelled');
    }
    _keyCaptureCompleter = Completer<String?>();
    try {
      await _platformInput.invokeMethod('captureKey');
      return await _keyCaptureCompleter!.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () => null,
      );
    } on PlatformException {
      return null;
    }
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

  void _registerHoldTriggerKeys() {
    if (!_pluginEnabled('hold_trigger')) {
      _unregisterHoldTriggerKeys();
      return;
    }
    final enabledKeys = _holdTriggerKeys.where((k) => k.enabled).toList();
    if (enabledKeys.isEmpty) {
      _unregisterHoldTriggerKeys();
      return;
    }
    final bgOn = _pluginEnabled('background_execution') &&
        _clickerConfig.backgroundExecutionEnabled;

    final configs = enabledKeys.map((k) {
      int action;
      dynamic actionParam;
      switch (k.action) {
        case HoldTriggerAction.mouseClick:
        case HoldTriggerAction.touchTap:
        case HoldTriggerAction.touchLongPress:
          action = 0;
          int mb = 0;
          if (k.mouseButton == 'right') {
            mb = 1;
          } else if (k.mouseButton == 'middle') {
            mb = 2;
          }
          actionParam = mb;
          break;
        case HoldTriggerAction.keyRepeat:
          action = 1;
          actionParam = KeyAliasService.instance.resolve(k.keyToRepeat);
          break;
        case HoldTriggerAction.keyCombo:
          action = 2;
          actionParam =
              k.comboKeys.map((c) => KeyAliasService.instance.resolve(c)).toList();
          break;
      }

      final backgroundMode = bgOn && _backgroundHwnd != 0;
      return [
        k.triggerKey,
        action,
        k.intervalMs.toInt(),
        actionParam,
        backgroundMode,
        backgroundMode ? _backgroundHwnd : 0,
        k.targetX,
        k.targetY,
        k.triggerType.name,
        k.triggerType == HoldTriggerType.mouse
          ? (k.triggerMouseButton == 'right' ? 1 : (k.triggerMouseButton == 'middle' ? 2 : 0))
          : 0,
      ];
    }).toList();

    _platformInput.invokeMethod('registerHoldTriggerKeys', configs);
  }

  void _unregisterHoldTriggerKeys() {
    _platformInput.invokeMethod('unregisterHoldTriggerKeys');
  }
}

class _AppScheduleActions extends ScheduleActions {
  const _AppScheduleActions(this.state);

  final AppState state;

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
