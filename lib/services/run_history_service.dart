import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_paths.dart';

class RunRecord {
  final String name;
  final int startedAtMs;
  final int durationMs;
  final bool success;
  final String error;
  final String? screenshot;

  const RunRecord({
    required this.name,
    required this.startedAtMs,
    required this.durationMs,
    required this.success,
    this.error = '',
    this.screenshot,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'startedAtMs': startedAtMs,
        'durationMs': durationMs,
        'success': success,
        'error': error,
        if (screenshot != null) 'screenshot': screenshot,
      };

  factory RunRecord.fromJson(Map<String, dynamic> json) => RunRecord(
        name: json['name'] as String? ?? '',
        startedAtMs: (json['startedAtMs'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        success: json['success'] as bool? ?? false,
        error: json['error'] as String? ?? '',
        screenshot: json['screenshot'] as String?,
      );
}

class RunHistoryService extends ChangeNotifier {
  RunHistoryService._();
  static final RunHistoryService instance = RunHistoryService._();

  static const int _maxRecords = 50;
  final List<RunRecord> _records = [];
  bool _loaded = false;

  List<RunRecord> get records => List.unmodifiable(_records);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await AppPaths.getDataDir();
      final file = File('$dir${Platform.pathSeparator}run_history.json');
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          _records.addAll(decoded
              .whereType<Map>()
              .map((e) => RunRecord.fromJson(e.cast<String, dynamic>())));
        }
      }
    } catch (_) {}
  }

  Future<void> add(RunRecord record) async {
    await ensureLoaded();
    _records.insert(0, record);
    if (_records.length > _maxRecords) {
      _records.removeRange(_maxRecords, _records.length);
    }
    notifyListeners();
    try {
      final dir = await AppPaths.getDataDir();
      final file = File('$dir${Platform.pathSeparator}run_history.json');
      await file.writeAsString(
          jsonEncode(_records.map((r) => r.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> clear() async {
    _records.clear();
    notifyListeners();
    try {
      final dir = await AppPaths.getDataDir();
      final file = File('$dir${Platform.pathSeparator}run_history.json');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
