import 'package:flutter/foundation.dart';

class ApiAuditEntry {
  final int timeMs;
  final String action;
  final bool ok;
  final String error;
  final int durationMs;
  final Map<String, dynamic> args;

  const ApiAuditEntry({
    required this.timeMs,
    required this.action,
    required this.ok,
    required this.error,
    required this.durationMs,
    required this.args,
  });

  Map<String, dynamic> toJson() => {
        'timeMs': timeMs,
        'action': action,
        'ok': ok,
        if (error.isNotEmpty) 'error': error,
        'durationMs': durationMs,
        'args': args,
      };
}

class ApiAudit extends ChangeNotifier {
  ApiAudit._();
  static final ApiAudit instance = ApiAudit._();

  static const int _maxEntries = 200;
  final List<ApiAuditEntry> _entries = [];

  List<ApiAuditEntry> get entries => List.unmodifiable(_entries);

  void record(
    String action,
    Map<String, dynamic> args,
    bool ok,
    String error,
    int durationMs,
  ) {
    _entries.insert(
      0,
      ApiAuditEntry(
        timeMs: DateTime.now().millisecondsSinceEpoch,
        action: action,
        ok: ok,
        error: error,
        durationMs: durationMs,
        args: _compact(args),
      ),
    );
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    notifyListeners();
  }

  Map<String, dynamic> _compact(Map<String, dynamic> args) {
    final out = <String, dynamic>{};
    args.forEach((key, value) {
      if (value is num || value is bool) {
        out[key] = value;
      } else if (value is String) {
        if (value.length <= 200) out[key] = value;
      } else if (value is List && value.length <= 20 && value.every((e) => e is num || e is String)) {
        out[key] = value;
      } else if (value is Map && value.length <= 20) {
        out[key] = _compact(value.cast<String, dynamic>());
      }
    });
    return out;
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  String scriptFromRecent({int count = 30}) {
    final lines = <String>[];
    final recent = _entries.where((e) => e.ok).take(count).toList().reversed;
    for (final e in recent) {
      final line = _lineFor(e);
      if (line != null && line.isNotEmpty) lines.add(line);
    }
    return lines.join('\n');
  }

  String? _lineFor(ApiAuditEntry e) {
    final a = e.args;
    switch (e.action) {
      case 'clicker_click_at':
        final x = a['x'] ?? 0;
        final y = a['y'] ?? 0;
        final button = a['button'] ?? 'left';
        return 'click $x $y $button';
      case 'input_move':
        return 'move ${a['x'] ?? 0} ${a['y'] ?? 0}';
      case 'input_drag':
        return 'drag ${a['fromX'] ?? a['x'] ?? 0} ${a['fromY'] ?? a['y'] ?? 0} ${a['toX'] ?? a['endX'] ?? 0} ${a['toY'] ?? a['endY'] ?? 0} ${a['durationMs'] ?? 300}';
      case 'input_scroll':
        return 'scroll ${a['dx'] ?? 0} ${a['dy'] ?? 0}';
      case 'input_key':
        final mode = a['mode'] ?? 'tap';
        final key = a['key'] ?? '';
        if (mode == 'down') return 'keydown $key';
        if (mode == 'up') return 'keyup $key';
        return 'key $key';
      case 'input_type':
        return 'type ${a['text'] ?? ''}';
      default:
        return null;
    }
  }
}
