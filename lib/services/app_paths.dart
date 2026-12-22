import 'dart:io';

import 'package:path_provider/path_provider.dart';

class AppPaths {
  AppPaths._();

  static String? _appDir;

  static String get sep => Platform.pathSeparator;

  static Future<String> getAppDir() async {
    if (_appDir != null) return _appDir!;
    if (Platform.isAndroid) {
      final dir = await getApplicationSupportDirectory();
      _appDir = dir.path;
      await _migrateLegacyAndroidData();
      return _appDir!;
    }
    final exePath = Platform.resolvedExecutable;
    _appDir = File(exePath).parent.path;
    return _appDir!;
  }

  static Future<void> _migrateLegacyAndroidData() async {
    final legacy = Directory('/data/data/com.clicker.app/data');
    final target = Directory('${_appDir!}${sep}data');
    try {
      if (!await legacy.exists()) return;
      if (await target.exists() && !(await target.list().isEmpty)) return;
      await target.create(recursive: true);
      await for (final entity in legacy.list()) {
        final name = entity.path.split(sep).last;
        if (entity is File) {
          await entity.copy('${target.path}$sep$name');
        } else if (entity is Directory) {
          await _copyDirectory(entity, Directory('${target.path}$sep$name'));
        }
      }
    } catch (_) {}
  }

  static Future<void> _copyDirectory(
      Directory source, Directory target) async {
    await target.create(recursive: true);
    await for (final entity in source.list()) {
      final name = entity.path.split(sep).last;
      if (entity is File) {
        await entity.copy('${target.path}$sep$name');
      } else if (entity is Directory) {
        await _copyDirectory(entity, Directory('${target.path}$sep$name'));
      }
    }
  }

  static Future<String> getDataDir() async {
    final appDir = await getAppDir();
    final dir = Directory('$appDir${sep}data');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> getMacrosDir() async {
    final dataDir = await getDataDir();
    final dir = Directory('$dataDir${sep}macros');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }
  static Future<String> getScriptsDir() async {
    final dataDir = await getDataDir();
    final dir = Directory('$dataDir${sep}scripts');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> getLogsDir() async {
    final dataDir = await getDataDir();
    final dir = Directory('$dataDir${sep}logs');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> getPluginsDir() async {
    final dataDir = await getDataDir();
    final dir = Directory('$dataDir${sep}plugins');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> getScreenshotsDir() async {
    final dataDir = await getDataDir();
    final dir = Directory('$dataDir${sep}screenshots');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> getTempDir() async {
    final dataDir = await getDataDir();
    final dir = Directory('$dataDir${sep}temp');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir.path;
  }

  static Future<String> getPluginDir(String pluginId) async {
    final pluginsDir = await getPluginsDir();
    final dir = Directory('$pluginsDir$sep$pluginId');
    return dir.path;
  }
}
