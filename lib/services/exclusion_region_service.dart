import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'local_storage.dart';

class ExclusionRegion {
  final String id;
  int x;
  int y;
  int w;
  int h;
  bool enabled;

  ExclusionRegion({
    required this.id,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'enabled': enabled,
      };

  factory ExclusionRegion.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    return ExclusionRegion(
      id: json['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
      x: asInt(json['x']),
      y: asInt(json['y']),
      w: asInt(json['w']),
      h: asInt(json['h']),
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

class ExclusionRegionService extends ChangeNotifier {
  ExclusionRegionService._();
  static final ExclusionRegionService instance = ExclusionRegionService._();

  static const String storageKey = 'exclusion_regions';

  final List<ExclusionRegion> _regions = [];
  bool _loaded = false;

  List<ExclusionRegion> get regions => List.unmodifiable(_regions);
  bool get hasEnabled => _regions.any((r) => r.enabled);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = LocalStorage.instance.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        _regions
          ..clear()
          ..addAll(decoded
              .whereType<Map>()
              .map((e) => ExclusionRegion.fromJson(e.cast<String, dynamic>()))
              .where((r) => r.w > 0 && r.h > 0));
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    await LocalStorage.instance.setString(
      storageKey,
      jsonEncode(_regions.map((r) => r.toJson()).toList()),
    );
  }

  Future<void> addRect(int x, int y, int w, int h) async {
    if (w <= 0 || h <= 0) return;
    _regions.add(ExclusionRegion(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      x: x,
      y: y,
      w: w,
      h: h,
    ));
    await _save();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    _regions.removeWhere((r) => r.id == id);
    await _save();
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    for (final region in _regions) {
      if (region.id != id) continue;
      region.enabled = enabled;
      await _save();
      notifyListeners();
      return;
    }
  }

  bool containsScreenPoint(int x, int y) {
    if (x < 0 || y < 0) return false;
    for (final r in _regions) {
      if (!r.enabled) continue;
      if (x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h) {
        return true;
      }
    }
    return false;
  }
}
