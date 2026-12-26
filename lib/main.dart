
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'app.dart';
import 'mobile_app.dart';
import 'services/plugin/plugin_manager.dart';
import 'services/plugin/declarative_settings.dart';
import 'services/plugins/automation_plugin.dart';
import 'services/plugins/hold_trigger_plugin.dart';
import 'services/plugins/image_recognition_plugin.dart';
import 'services/plugins/theme_center_plugin.dart';
import 'services/plugins/background_execution_plugin.dart';
import 'services/plugins/ai_tracker_plugin.dart';
import 'services/plugins/schedule_plugin.dart';
import 'services/plugins/humanize_plugin.dart';
import 'services/plugins/api_plugin.dart';
import 'services/plugins/key_alias_plugin.dart';
import 'services/plugins/navigate_plugin.dart';
import 'services/plugins/trigger_plugin.dart';
import 'services/system_tray_service.dart';
import 'services/app_logger.dart';
import 'services/launch_service.dart';
import 'services/local_storage.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  LaunchService.parseArgs(args);
  await AppLogger.instance.init();

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    _registerBuiltinPlugins();
    await _initDesktopWindow();
    await LocalStorage.instance.init();
    runApp(ClickerApp(
      initialThemeMode: LocalStorage.instance.getString('theme_mode') ?? 'dark',
      initialAccentColor: Color(LocalStorage.instance.getInt('accent_color') ?? 0xFF7C4DFF),
    ));
  } else {
    await SystemTrayService().init();
    await LocalStorage.instance.init();
    runApp(MobileClickerApp(
      initialThemeMode: LocalStorage.instance.getString('theme_mode') ?? 'dark',
      initialAccentColor: Color(LocalStorage.instance.getInt('accent_color') ?? 0xFF7C4DFF),
    ));
  }
}

void _registerBuiltinPlugins() {
  final pm = PluginManager.instance;
  pm.registerDartPlugin(AutomationPlugin.new);
  pm.registerDartPlugin(HoldTriggerPlugin.new);
  pm.registerDartPlugin(ImageRecognitionPlugin.new);
  pm.registerDartPlugin(ThemeCenterPlugin.new);
  pm.registerDartPlugin(BackgroundExecutionPlugin.new);
  pm.registerDartPlugin(AiTrackerPlugin.new);
  pm.registerDartPlugin(SchedulePlugin.new);
  pm.registerDartPlugin(HumanizePlugin.new);
  pm.registerDartPlugin(ApiPlugin.new);
  pm.registerDartPlugin(KeyAliasPlugin.new);
  pm.registerDartPlugin(NavigatePlugin.new);
  pm.registerDartPlugin(TriggerPlugin.new);
  PluginManager.declarativePageFactory = buildDeclarativePluginPage;
}

Future<void> _initDesktopWindow() async {
  try {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(500, 680));
    await windowManager.setSize(const Size(1080, 760));
    await windowManager.setTitle('Clicker');
    await windowManager.center();
    await windowManager.setPreventClose(true);
  } catch (_) {}
}
