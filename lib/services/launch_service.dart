class LaunchService {
  static String? pendingRun;

  static void parseArgs(List<String> args) {
    for (var i = 0; i < args.length; i++) {
      final arg = args[i].trim();
      if (arg.isEmpty) continue;
      if (arg.startsWith('clicker://')) {
        try {
          final uri = Uri.parse(arg);
          final name = uri.queryParameters['name'];
          if (name != null && name.isNotEmpty) {
            pendingRun = name;
            return;
          }
          final action = uri.host.isNotEmpty ? uri.host : (uri.path.replaceAll('/', ''));
          if ((action == 'run' || action == 'start') && uri.pathSegments.length > 1) {
            pendingRun = uri.pathSegments[1];
            return;
          }
        } catch (_) {}
        continue;
      }
      if ((arg == '--run' || arg == 'run' || arg == 'start') && i + 1 < args.length) {
        final name = args[i + 1].trim();
        if (name.isNotEmpty) {
          pendingRun = name;
          return;
        }
      }
      if (arg.startsWith('--run=')) {
        final name = arg.substring(6).trim();
        if (name.isNotEmpty) {
          pendingRun = name;
          return;
        }
      }
    }
  }

  static String? takePendingRun() {
    final value = pendingRun;
    pendingRun = null;
    return value;
  }
}
