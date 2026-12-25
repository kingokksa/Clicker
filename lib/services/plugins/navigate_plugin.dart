import 'package:flutter/foundation.dart';

import '../../screens/sidebar/navigate_page.dart';
import '../local_storage.dart';
import '../navigation_service.dart';
import '../plugin/plugin_api.dart';
import '../plugin/plugin_manifest.dart';

class NavigatePlugin extends Plugin {
  static NavigatePlugin? instance;

  static const String _hotkeyKey = 'navigation_hotkey';
  static const String _hotkeySlot = 'navigate.toggle';
  static const String _defaultHotkey = 'Alt+F10';

  final ValueNotifier<int> tick = ValueNotifier<int>(0);

  NavigationService? _service;
  PluginContext? _context;
  String _hotkey = _defaultHotkey;

  NavigationService get service => _service!;
  String get hotkey => _hotkey;

  @override
  final PluginManifest manifest = const PluginManifest(
    id: 'navigate',
    name: '自动寻路',
    version: '1.0.0',
    author: 'Clicker',
    category: 'vision',
    platforms: ['windows'],
    runtime: PluginRuntime.dart,
    permissions: [PluginPermission.screen, PluginPermission.input],
    activationEvents: ['onStartup'],
    contributions: PluginContributions(pages: [
      PageContribution(id: 'navigate', title: '自动寻路', icon: 'explore_content', order: 58),
    ]),
    icon: 'explore_content',
  );

  @override
  Future<void> onActivate(PluginContext context) async {
    instance = this;
    _context = context;
    _hotkey = LocalStorage.instance.getString(_hotkeyKey) ?? _defaultHotkey;

    final service = NavigationService(context.services);
    _service = service;
    service.onChanged = (_, __) {
      context.services.setUserInputMonitor(service.isRunning);
      context.services.notifyHostChanged();
      tick.value++;
    };
    service.loadConfig();
    context.services.setUserInputMonitor(service.isRunning);

    context.on('emergencyStop', (_) {
      if (service.isRunning) service.stop();
    });
    context.on('userInput', (_) {
      service.handleUserInput();
    });

    await context.registerHotkey(_hotkeySlot, _hotkey, () {
      service.toggle();
    });

    context.registerPage(
      const PageContribution(
          id: 'navigate', title: '自动寻路', icon: 'explore_content', order: 58),
      (context) => const NavigatePage(),
    );
  }

  Future<void> setHotkey(String value) async {
    _hotkey = value;
    await LocalStorage.instance.setString(_hotkeyKey, value);
    await _context?.registerHotkey(_hotkeySlot, value, () {
      _service?.toggle();
    });
    tick.value++;
  }

  @override
  Future<void> onDeactivate() async {
    _service?.dispose();
    _service = null;
    _context = null;
    if (identical(instance, this)) instance = null;
  }
}
