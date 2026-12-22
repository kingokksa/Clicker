
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'app_paths.dart';
import 'local_storage.dart';
import 'key_alias_service.dart';
import 'script_engine.dart';
import 'automation_compiler.dart';
import '../models/clicker_config.dart';
import '../models/hold_trigger_key.dart';
import '../models/hotkey_config.dart';
import '../models/macro_model.dart';

class StorageService {
  static const _keyClicker = 'clicker_config';
  static const _keyHotkeys = 'hotkey_config';
  static const _keyTheme = 'theme_mode';
  static const _keyAlwaysOnTop = 'always_on_top';
  static const _keyMinimizeToTray = 'minimize_to_tray';
  static const _keyFloatingAlwaysOnTop = 'floating_always_on_top';
  static const _keyAccentColor = 'accent_color';
  static const _keyUiAnimations = 'ui_animations';
  static const _keyMacroRecordMouseMove = 'macro_record_mouse_move';
  static const _keyUiScale = 'ui_scale';
  static const _keyProfiles = 'profiles';
  static const _keyHoldTriggerKeys = 'hold_trigger_keys';
  static const _keyFloatingPanelVisible = 'floating_panel_visible';

  late String _macrosDir;
  late String _scriptsDir;

  Future<void> init() async {
    await LocalStorage.instance.init();
    await KeyAliasService.instance.ensureLoaded();
    _macrosDir = await AppPaths.getMacrosDir();
    await Directory(_macrosDir).create(recursive: true);
    _scriptsDir = await AppPaths.getScriptsDir();
    await Directory(_scriptsDir).create(recursive: true);
  }

  LocalStorage get _prefs => LocalStorage.instance;


  ClickerConfig loadClickerConfig() {
    final json = _prefs.getString(_keyClicker);
    if (json != null) {
      return ClickerConfig.fromJson(jsonDecode(json));
    }
    return ClickerConfig();
  }

  Future<void> saveClickerConfig(ClickerConfig config) async {
    await _prefs.setString(_keyClicker, jsonEncode(config.toJson()));
  }


  HotkeyConfig loadHotkeyConfig() {
    final json = _prefs.getString(_keyHotkeys);
    if (json != null) {
      return HotkeyConfig.fromJson(jsonDecode(json));
    }
    return HotkeyConfig();
  }

  Future<void> saveHotkeyConfig(HotkeyConfig config) async {
    await _prefs.setString(_keyHotkeys, jsonEncode(config.toJson()));
  }


  List<HoldTriggerKey> loadHoldTriggerKeys() {
    final json = _prefs.getString(_keyHoldTriggerKeys);
    if (json != null) {
      final list = jsonDecode(json) as List<dynamic>;
      return list.map((e) => HoldTriggerKey.fromJson(e as Map<String, dynamic>)).toList();
    }
    return [];
  }

  Future<void> saveHoldTriggerKeys(List<HoldTriggerKey> keys) async {
    final list = keys.map((k) => k.toJson()).toList();
    await _prefs.setString(_keyHoldTriggerKeys, jsonEncode(list));
  }


  String get themeMode => _prefs.getString(_keyTheme) ?? 'dark';

  Future<void> setThemeMode(String mode) async {
    await _prefs.setString(_keyTheme, mode);
  }


  bool get alwaysOnTop => _prefs.getBool(_keyAlwaysOnTop) ?? true;

  Future<void> setAlwaysOnTop(bool value) async {
    await _prefs.setBool(_keyAlwaysOnTop, value);
  }


  bool get minimizeToTray => _prefs.getBool(_keyMinimizeToTray) ?? false;

  bool get hasAskedMinimizeToTray => _prefs.getBool('hasAskedMinimizeToTray') ?? false;

  Future<void> setMinimizeToTray(bool value) async {
    await _prefs.setBool(_keyMinimizeToTray, value);
    await _prefs.setBool('hasAskedMinimizeToTray', true);
  }


  bool get floatingAlwaysOnTop => _prefs.getBool(_keyFloatingAlwaysOnTop) ?? true;

  Future<void> setFloatingAlwaysOnTop(bool value) async {
    await _prefs.setBool(_keyFloatingAlwaysOnTop, value);
  }


  bool get floatingPanelVisible => _prefs.getBool(_keyFloatingPanelVisible) ?? false;

  Future<void> setFloatingPanelVisible(bool value) async {
    await _prefs.setBool(_keyFloatingPanelVisible, value);
  }


  int get accentColorValue => _prefs.getInt(_keyAccentColor) ?? 0xFF7C4DFF;

  Future<void> setAccentColorValue(int value) async {
    await _prefs.setInt(_keyAccentColor, value);
  }

  bool get uiAnimations => _prefs.getBool(_keyUiAnimations) ?? true;

  Future<void> setUiAnimations(bool value) async {
    await _prefs.setBool(_keyUiAnimations, value);
  }


  bool get macroRecordMouseMove =>
      _prefs.getBool(_keyMacroRecordMouseMove) ?? false;

  Future<void> setMacroRecordMouseMove(bool value) async {
    await _prefs.setBool(_keyMacroRecordMouseMove, value);
  }

  double get uiScale => _prefs.getDouble(_keyUiScale) ?? 1.15;

  Future<void> setUiScale(double value) async {
    await _prefs.setDouble(_keyUiScale, value);
  }


  List<String> listProfiles() {
    final json = _prefs.getString(_keyProfiles);
    if (json != null) {
      return List<String>.from(jsonDecode(json));
    }
    return [];
  }

  Future<void> saveProfile(String name, ClickerConfig config) async {
    final profiles = listProfiles().toList();
    if (!profiles.contains(name)) {
      profiles.add(name);
      await _prefs.setString(_keyProfiles, jsonEncode(profiles));
    }
    await _prefs.setString('profile_$name', jsonEncode(config.toJson()));
  }

  ClickerConfig? loadProfile(String name) {
    final json = _prefs.getString('profile_$name');
    if (json != null) {
      return ClickerConfig.fromJson(jsonDecode(json));
    }
    return null;
  }

  Future<void> deleteProfile(String name) async {
    final profiles = listProfiles().toList();
    profiles.remove(name);
    await _prefs.setString(_keyProfiles, jsonEncode(profiles));
    await _prefs.remove('profile_$name');
  }


  Future<List<String>> listMacroFiles() async {
    final dir = Directory(_macrosDir);
    if (!await dir.exists()) return [];
    return dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .map((f) => f.uri.pathSegments.last)
        .toList();
  }

  Future<List<MacroModel>> loadAllMacros() async {
    final files = await listMacroFiles();
    final macros = <MacroModel>[];
    for (final f in files) {
      try {
        final file = File('$_macrosDir/$f');
        macros.add(MacroModel.fromJsonString(await file.readAsString()));
      } catch (_) {}
    }
    macros.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return macros;
  }

  Future<void> saveAutomation(ScriptModel automation) async {
    final file = File('$_scriptsDir/${automation.id}.json');
    await file.writeAsString(jsonEncode(automation.toJson()));
  }

  Future<void> deleteAutomation(String id) async {
    final file = File('$_scriptsDir/$id.json');
    if (await file.exists()) await file.delete();
    final legacy = File('$_macrosDir/$id.json');
    if (await legacy.exists()) await legacy.delete();
  }

  Future<List<ScriptModel>> loadAllScripts() async {
    final dir = Directory(_scriptsDir);
    if (!await dir.exists()) return [];
    final scripts = <ScriptModel>[];
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await f.readAsString());
        scripts.add(ScriptModel.fromJson(json as Map<String, dynamic>));
      } catch (_) {}
    }
    scripts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return scripts;
  }

  Future<List<ScriptModel>> loadAllAutomations() async {
    final automations = await loadAllScripts();
    final known = automations.map((a) => a.id).toSet();
    for (final macro in await loadAllMacros()) {
      if (known.contains(macro.id)) continue;
      final converted = ScriptModel(
        id: macro.id,
        name: macro.name,
        commands: AutomationCompiler.macroEventsToCommands(macro.events),
        enabled: macro.enabled,
        createdAt: macro.createdAt,
        config: macro.executionConfig,
      );
      automations.add(converted);
      await saveAutomation(converted);
    }
    automations.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return automations;
  }


  Future<String> exportConfig({
    required ClickerConfig clickerConfig,
    required HotkeyConfig hotkeyConfig,
    required String themeMode,
    required bool alwaysOnTop,
    List<HoldTriggerKey>? holdTriggerKeys,
    int? accentColorValue,
    bool? uiAnimations,
    double? uiScale,
    bool? macroRecordMouseMove,
  }) async {
    final automations = await loadAllAutomations();
    final data = {
      'version': 2,
      'clickerConfig': clickerConfig.toJson(),
      'hotkeyConfig': hotkeyConfig.toJson(),
      'themeMode': themeMode,
      'alwaysOnTop': alwaysOnTop,
      if (accentColorValue != null) 'accentColor': accentColorValue,
      if (uiAnimations != null) 'uiAnimations': uiAnimations,
      if (uiScale != null) 'uiScale': uiScale,
      if (macroRecordMouseMove != null)
        'macroRecordMouseMove': macroRecordMouseMove,
      if (holdTriggerKeys != null)
        'holdTriggerKeys': holdTriggerKeys.map((k) => k.toJson()).toList(),
      'automations': automations.map((a) => a.toJson()).toList(),
      'profiles': {
        'list': listProfiles(),
        'data': {
          for (final p in listProfiles())
            p: loadProfile(p)?.toJson(),
        },
      },
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  Future<bool> exportConfigToFile({
    required ClickerConfig clickerConfig,
    required HotkeyConfig hotkeyConfig,
    required String themeMode,
    required bool alwaysOnTop,
    List<HoldTriggerKey>? holdTriggerKeys,
    int? accentColorValue,
    bool? uiAnimations,
    double? uiScale,
    bool? macroRecordMouseMove,
  }) async {
    try {
      final json = await exportConfig(
        clickerConfig: clickerConfig,
        hotkeyConfig: hotkeyConfig,
        themeMode: themeMode,
        alwaysOnTop: alwaysOnTop,
        holdTriggerKeys: holdTriggerKeys,
        accentColorValue: accentColorValue,
        uiAnimations: uiAnimations,
        uiScale: uiScale,
        macroRecordMouseMove: macroRecordMouseMove,
      );
      final path = await FilePicker.platform.saveFile(
        dialogTitle: '导出配置',
        fileName: 'clicker_config.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: Uint8List.fromList(utf8.encode(json)),
      );
      return path != null;
    } catch (_) {
      return false;
    }
  }

  Future<ImportResult> importConfig(String jsonStr) async {
    try {
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;
      final clickerConfig = ClickerConfig.fromJson(data['clickerConfig'] as Map<String, dynamic>);
      final hotkeyConfig = HotkeyConfig.fromJson(data['hotkeyConfig'] as Map<String, dynamic>);
      final themeMode = data['themeMode'] as String? ?? 'dark';
      final alwaysOnTop = data['alwaysOnTop'] as bool? ?? true;
      final accentColorValue = data['accentColor'] as int?;
      final uiAnimations = data['uiAnimations'] as bool?;
      final uiScale = data['uiScale'] as double?;
      final macroRecordMouseMove = data['macroRecordMouseMove'] as bool?;

      await saveClickerConfig(clickerConfig);
      await saveHotkeyConfig(hotkeyConfig);
      await setThemeMode(themeMode);
      await setAlwaysOnTop(alwaysOnTop);
      if (accentColorValue != null) await setAccentColorValue(accentColorValue);
      if (uiAnimations != null) await setUiAnimations(uiAnimations);
      if (uiScale != null) await setUiScale(uiScale);
      if (macroRecordMouseMove != null) {
        await setMacroRecordMouseMove(macroRecordMouseMove);
      }

      final legacyMacros = <ScriptModel>[];
      if (data['macros'] != null) {
        for (final m in data['macros'] as List) {
          final macro = MacroModel.fromJson(m as Map<String, dynamic>);
          legacyMacros.add(ScriptModel(
            id: macro.id,
            name: macro.name,
            commands: AutomationCompiler.macroEventsToCommands(macro.events),
            enabled: macro.enabled,
            createdAt: macro.createdAt,
            config: macro.executionConfig,
          ));
        }
      }

      if (data['scripts'] != null) {
        for (final s in data['scripts'] as List) {
          await saveAutomation(ScriptModel.fromJson(s as Map<String, dynamic>));
        }
      }

      if (data['automations'] != null) {
        for (final a in data['automations'] as List) {
          await saveAutomation(ScriptModel.fromJson(a as Map<String, dynamic>));
        }
      }

      for (final legacy in legacyMacros) {
        await saveAutomation(legacy);
      }

      if (data['profiles'] != null) {
        final profData = data['profiles'] as Map<String, dynamic>;
        final profList = List<String>.from(profData['list'] ?? []);
        for (final p in profList) {
          final pData = (profData['data'] as Map<String, dynamic>?)?[p];
          if (pData != null) {
            await saveProfile(p, ClickerConfig.fromJson(pData as Map<String, dynamic>));
          }
        }
      }

      List<HoldTriggerKey>? holdTriggerKeys;
      if (data['holdTriggerKeys'] != null) {
        holdTriggerKeys = (data['holdTriggerKeys'] as List)
            .map((k) => HoldTriggerKey.fromJson(k as Map<String, dynamic>))
            .toList();
        await saveHoldTriggerKeys(holdTriggerKeys);
      }

      return ImportResult(
        success: true,
        clickerConfig: clickerConfig,
        hotkeyConfig: hotkeyConfig,
        themeMode: themeMode,
        alwaysOnTop: alwaysOnTop,
        accentColorValue: accentColorValue,
        uiAnimations: uiAnimations,
        uiScale: uiScale,
        holdTriggerKeys: holdTriggerKeys,
        macroRecordMouseMove: macroRecordMouseMove,
      );
    } catch (e) {
      return ImportResult(success: false, error: e.toString());
    }
  }

  Future<ImportResult> importConfigFromFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: '导入配置',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.isEmpty) {
        return const ImportResult(success: false, error: '未选择文件');
      }
      final file = File(result.files.single.path!);
      final jsonStr = await file.readAsString();
      return importConfig(jsonStr);
    } catch (e) {
      return ImportResult(success: false, error: e.toString());
    }
  }
}

class ImportResult {
  final bool success;
  final String? error;
  final ClickerConfig? clickerConfig;
  final HotkeyConfig? hotkeyConfig;
  final String? themeMode;
  final bool? alwaysOnTop;
  final int? accentColorValue;
  final bool? uiAnimations;
  final double? uiScale;
  final bool? macroRecordMouseMove;
  final List<HoldTriggerKey>? holdTriggerKeys;

  const ImportResult({
    required this.success,
    this.error,
    this.clickerConfig,
    this.hotkeyConfig,
    this.themeMode,
    this.alwaysOnTop,
    this.accentColorValue,
    this.uiAnimations,
    this.uiScale,
    this.macroRecordMouseMove,
    this.holdTriggerKeys,
  });
}
