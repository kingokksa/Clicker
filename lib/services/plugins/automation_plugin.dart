import '../../screens/sidebar/automation_page.dart';
import '../plugin/plugin_api.dart';
import '../plugin/plugin_manifest.dart';

class AutomationPlugin extends Plugin {
  @override
  final PluginManifest manifest = const PluginManifest(
    id: 'automation',
    name: '自动化',
    version: '1.0.0',
    author: 'Clicker',
    category: 'automation',
    platforms: ['windows', 'linux', 'macos'],
    runtime: PluginRuntime.dart,
    permissions: [PluginPermission.input, PluginPermission.storage],
    activationEvents: ['manual'],
    contributions: PluginContributions(pages: [
      PageContribution(
          id: 'automation', title: '自动化', icon: 'record2', order: 20),
    ]),
    icon: 'record2',
  );

  @override
  Future<void> onActivate(PluginContext context) async {
    context.registerPage(
      const PageContribution(
          id: 'automation', title: '自动化', icon: 'record2', order: 20),
      (context) => const AutomationPage(),
    );
  }

  @override
  Future<void> onDeactivate() async {}
}
