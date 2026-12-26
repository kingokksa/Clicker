import 'dart:convert';
import 'dart:io';
import 'app_paths.dart';

class LocalStorage {
  LocalStorage._();
  static final LocalStorage instance = LocalStorage._();

  Map<String, dynamic> _data = {};
  String? _filePath;
  bool _initialized = false;
  Future<void> _writeQueue = Future<void>.value();

  Future<void> init() async {
    if (_initialized) return;
    final dataDir = await AppPaths.getDataDir();
    _filePath = '$dataDir${Platform.pathSeparator}config.json';
    final file = File(_filePath!);
    if (!await file.exists()) {
      final tmp = File('${_filePath!}.tmp');
      final loaded = await _tryRead(tmp);
      if (loaded != null) {
        _data = loaded;
        _initialized = true;
        await _save();
        return;
      }
    }
    if (await file.exists()) {
      final loaded = await _tryRead(file);
      if (loaded != null) {
        _data = loaded;
      } else {
        final bak = File('${_filePath!}.bak');
        final tmp = File('${_filePath!}.tmp');
        Map<String, dynamic>? recovered;
        if (await bak.exists()) recovered = await _tryRead(bak);
        if (recovered == null && await tmp.exists()) {
          recovered = await _tryRead(tmp);
        }
        final stamp = DateTime.now().millisecondsSinceEpoch;
        try {
          await file.rename('${_filePath!}.corrupt-$stamp');
        } catch (_) {
          try {
            await file.copy('${_filePath!}.corrupt-$stamp');
            await file.delete();
          } catch (_) {}
        }
        _data = recovered ?? {};
        _initialized = true;
        if (recovered != null) {
          await _save();
        }
        return;
      }
    }
    _initialized = true;
  }

  Future<Map<String, dynamic>?> _tryRead(File file) async {
    try {
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      final decoded = jsonDecode(content);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> _save() {
    final content = const JsonEncoder.withIndent('  ').convert(_data);
    final path = _filePath;
    _writeQueue = _writeQueue.then((_) async {
      if (path == null) return;
      final file = File(path);
      final tmp = File('$path.tmp');
      await tmp.writeAsString(content, flush: true);
      try {
        if (await file.exists()) {
          await file.copy('$path.bak');
        }
      } catch (_) {}
      try {
        await tmp.rename(path);
      } catch (_) {
        await file.writeAsString(content, flush: true);
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    }).catchError((_) {});
    return _writeQueue;
  }

  String? getString(String key) => _data[key]?.toString();

  bool? getBool(String key) => _data[key] as bool?;

  int? getInt(String key) => _data[key] as int?;

  double? getDouble(String key) => (_data[key] as num?)?.toDouble();

  List<String>? getStringList(String key) {
    final value = _data[key];
    if (value is List) return value.cast<String>();
    return null;
  }

  Future<void> setString(String key, String value) async {
    _data[key] = value;
    await _save();
  }

  Future<void> setBool(String key, bool value) async {
    _data[key] = value;
    await _save();
  }

  Future<void> setInt(String key, int value) async {
    _data[key] = value;
    await _save();
  }

  Future<void> setDouble(String key, double value) async {
    _data[key] = value;
    await _save();
  }

  Future<void> setStringList(String key, List<String> value) async {
    _data[key] = value;
    await _save();
  }

  Future<void> remove(String key) async {
    _data.remove(key);
    await _save();
  }

  bool containsKey(String key) => _data.containsKey(key);
}
