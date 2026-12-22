import '../../screens/sidebar/trigger_page.dart';
import '../plugin/plugin_api.dart';
import '../plugin/plugin_manifest.dart';

class TriggerPlugin extends Plugin {
  static TriggerPlugin? instance;

  @override
  final PluginManifest manifest = const PluginManifest(
    id: 'trigger',
    name: '触发器',
    version: '1.0.0',
    author: 'Clicker',
    category: 'automation',
    platforms: ['windows', 'linux', 'macos'],
    runtime: PluginRuntime.dart,
    permissions: [PluginPermission.screen, PluginPermission.input],
    activationEvents: ['manual'],
    contributions: PluginContributions(pages: [
      PageContribution(id: 'trigger', title: '触发器', icon: 'play', order: 57),
    ]),
    icon: 'play',
  );

  @override
  Future<void> onDeactivate() async {
    if (identical(instance, this)) instance = null;
  }

  @override
  Future<void> onActivate(PluginContext context) async {
    instance = this;
    context.registerPage(
      const PageContribution(
          id: 'trigger', title: '触发器', icon: 'play', order: 57),
      (context) => const TriggerPage(),
    );
  }
}
