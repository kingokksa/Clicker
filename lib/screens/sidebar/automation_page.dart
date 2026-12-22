import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../models/execution_config.dart';
import '../../services/app_state.dart';
import '../../services/automation_io.dart';
import '../../services/run_history_service.dart';
import '../../services/script_engine.dart';
import '../../services/vision_template_store.dart';
import '../../widgets/execution_config_panel.dart';
import '../../widgets/script_block_editor.dart';
import '../../widgets/script_syntax_reference.dart';

class AutomationPage extends StatelessWidget {
  const AutomationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final automations = state.automations;
    final enabled = state.clickerConfig.scriptEngineEnabled;
    final isDark = FluentTheme.of(context).brightness == Brightness.dark;
    final subColor = FluentTheme.of(context).resources.textFillColorSecondary;

    return ScaffoldPage.scrollable(
      padding: const EdgeInsets.all(20),
      children: [
        if (state.macroError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InfoBar(
              title: Text(state.macroError),
              severity: InfoBarSeverity.error,
              onClose: () => state.clearMacroError(),
            ),
          ),
        if (state.isRecording) _recordingStatus(context, state),
        if (state.isPlaying) _playingStatus(context, state),
        if (state.isRecording || state.isPlaying) const SizedBox(height: 12),
        _recordButton(context, state),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Row(children: [
              const Text('自动化功能', style: TextStyle(fontSize: 13)),
              const Spacer(),
              ToggleSwitch(
                checked: enabled,
                onChanged: state.setScriptEngineEnabled,
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              const Icon(FluentIcons.move, size: 14),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('录制鼠标移动', style: TextStyle(fontSize: 13)),
              ),
              ToggleSwitch(
                checked: state.macroRecordMouseMove,
                onChanged: state.setMacroRecordMouseMove,
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: Text('共 ${automations.length} 个自动化',
                style: TextStyle(fontSize: 13, color: subColor)),
          ),
          Button(
            onPressed: () => _importAll(context, state),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.open_file, size: 14),
              SizedBox(width: 4),
              Text('导入'),
            ]),
          ),
          const SizedBox(width: 6),
          Button(
            onPressed: automations.isEmpty ? null : () => _exportAll(state),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.save, size: 14),
              SizedBox(width: 4),
              Text('导出全部'),
            ]),
          ),
          const SizedBox(width: 6),
          Button(
            onPressed: () => _edit(context, state, null),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.add, size: 14),
              SizedBox(width: 4),
              Text('新建'),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        if (automations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text('还没有自动化',
                  style: TextStyle(fontSize: 13, color: subColor)),
            ),
          ),
        for (final automation in automations) ...[
          _AutomationCard(
            automation: automation,
            engineEnabled: enabled,
            subColor: subColor,
            isDark: isDark,
            onRun: () => state.runAutomation(automation),
            onDebug: () => _debug(context, state, automation),
            onEdit: () => _edit(context, state, automation),
            onRename: () => _rename(context, state, automation),
            onExportScript: () => _exportScript(automation),
            onExportAhk: () => _exportAhk(automation),
            onDelete: () => _delete(context, state, automation),
            onToggle: (value) {
              automation.enabled = value;
              state.updateAutomation(automation);
            },
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 20),
        _recentRuns(context, state),
      ],
    );
  }

  String _formatTime(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.month}-${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Widget _recentRuns(BuildContext context, AppState state) {
    final subColor = FluentTheme.of(context).resources.textFillColorSecondary;
    return ListenableBuilder(
      listenable: RunHistoryService.instance,
      builder: (context, _) {
        final records = RunHistoryService.instance.records.take(5).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('最近运行',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const Spacer(),
            if (records.isNotEmpty)
              IconButton(
                icon: const Icon(FluentIcons.delete, size: 14),
                onPressed: () => RunHistoryService.instance.clear(),
              ),
          ]),
          const SizedBox(height: 6),
          if (records.isEmpty)
            Text('还没有运行记录', style: TextStyle(fontSize: 12, color: subColor))
          else
            for (final r in records)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Icon(
                      r.success ? FluentIcons.check_mark : FluentIcons.error_badge,
                      size: 12,
                      color: r.success
                          ? state.accentColor
                          : FluentTheme.of(context).resources.systemFillColorCritical),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${r.name}  ${_formatTime(r.startedAtMs)}  ${r.durationMs}ms${r.error.isEmpty ? '' : '  ${r.error}'}',
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (r.screenshot != null)
                    IconButton(
                      icon: const Icon(FluentIcons.folder_open, size: 14),
                      onPressed: () => Process.start(
                          'explorer.exe', [File(r.screenshot!).parent.path]),
                    ),
                ]),
              ),
        ]);
      },
    );
  }

  Widget _recordingStatus(BuildContext context, AppState state) {
    final isPaused = state.isPaused;
    final color = isPaused ? FluentTheme.of(context).resources.systemFillColorCaution : FluentTheme.of(context).resources.systemFillColorCritical;
    final text = isPaused
        ? '录制已暂停 · ${state.recordingEventCount} 个事件'
        : '录制中 · ${state.recordingEventCount} 个事件';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(children: [
        Icon(isPaused ? FluentIcons.pause : FluentIcons.record2,
            color: color, size: 16),
        const SizedBox(width: 8),
        Text(text, style: TextStyle(color: color, fontSize: 13)),
      ]),
    );
  }

  Widget _playingStatus(BuildContext context, AppState state) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: FluentTheme.of(context).resources.systemFillColorSuccess.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: FluentTheme.of(context).resources.systemFillColorSuccess.withValues(alpha: 0.3)),
      ),
      child: Row(children: [
        Icon(FluentIcons.play, color: FluentTheme.of(context).resources.systemFillColorSuccess, size: 16),
        const SizedBox(width: 8),
        Text(
          '播放中 · ${state.playbackEventIndex}/${state.playbackTotalEvents}',
          style: TextStyle(color: FluentTheme.of(context).resources.systemFillColorSuccess, fontSize: 13),
        ),
      ]),
    );
  }

  Widget _recordButton(BuildContext context, AppState state) {
    if (state.isPaused) {
      return Row(children: [
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: () => _stopRecording(context, state),
              style: ButtonStyle(
                backgroundColor:
                    WidgetStatePropertyAll(FluentTheme.of(context).accentColor),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(FluentIcons.save, size: 16, color: Colors.white),
                  SizedBox(width: 8),
                  Text('保存录制',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: state.cancelRecording,
              style: ButtonStyle(
                backgroundColor: WidgetStatePropertyAll(FluentTheme.of(context).resources.systemFillColorCritical),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(FluentIcons.cancel, size: 16, color: Colors.white),
                  SizedBox(width: 8),
                  Text('丢弃录制',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
      ]);
    }
    if (state.isRecording) {
      return SizedBox(
        width: double.infinity,
        height: 44,
        child: FilledButton(
          onPressed: () => _stopRecording(context, state),
          style: ButtonStyle(backgroundColor: WidgetStatePropertyAll(FluentTheme.of(context).resources.systemFillColorCritical)),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(FluentIcons.stop, size: 16, color: Colors.white),
              SizedBox(width: 8),
              Text('停止录制',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ],
          ),
        ),
      );
    }
    if (state.isPlaying) {
      return SizedBox(
        width: double.infinity,
        height: 44,
        child: FilledButton(
          onPressed: state.stopAutomation,
          style:
              ButtonStyle(backgroundColor: WidgetStatePropertyAll(FluentTheme.of(context).resources.systemFillColorCaution)),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(FluentIcons.stop, size: 16, color: Colors.white),
              SizedBox(width: 8),
              Text('停止播放',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ],
          ),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      height: 44,
      child: FilledButton(
        onPressed: state.startRecording,
        style: ButtonStyle(
          backgroundColor:
              WidgetStatePropertyAll(FluentTheme.of(context).accentColor),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(FluentIcons.record2, size: 16, color: Colors.white),
            SizedBox(width: 8),
            Text('开始录制',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Future<void> _stopRecording(BuildContext context, AppState state) async {
    if (!state.isPaused) state.pauseRecording();
    final nameController = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: const Text('保存录制'),
        content: TextBox(
          controller: nameController,
          autofocus: true,
          placeholder: '名称',
        ),
        actions: [
          Button(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('丢弃'),
          ),
          Button(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameController.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (result == 'discard') {
      state.cancelRecording();
    } else if (result != null) {
      final name = result.isEmpty ? '录制' : result;
      await state.stopRecording(name: name);
    }
  }

  Future<void> _edit(
      BuildContext context, AppState state, ScriptModel? automation) async {
    final templates = await VisionTemplateStore.instance.loadAll();
    if (!context.mounted) return;
    final names = state.automations.map((a) => a.name).toList();
    final result = await showDialog<
        ({String name, List<ScriptCommand> commands, ExecutionConfig config})>(
      context: context,
      builder: (context) => AutomationEditorDialog(
        initial: automation,
        macroNames: names,
        scriptNames: names,
        templateNames: templates.map((t) => t.name).toList(),
      ),
    );
    if (result == null) return;
    if (result.commands.isEmpty) return;
    if (automation == null) {
      await state.addAutomation(ScriptModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: result.name,
        commands: result.commands,
        config: result.config,
      ));
    } else {
      automation.name = result.name;
      automation.commands = result.commands;
      automation.config = result.config;
      await state.updateAutomation(automation);
    }
  }

  Future<void> _debug(
      BuildContext context, AppState state, ScriptModel automation) async {
    final engine = state.scriptEngine;
    if (engine.isRunning) return;
    final model = ScriptModel(
      id: automation.id,
      name: automation.name,
      commands: automation.commands,
      config: automation.config,
    );
    engine.debugRun(model);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          engine.onDebugUpdate = () {
            if (ctx.mounted) setState(() {});
          };
          final commands = automation.commands;
          final variables = engine.debugVariables;
          return ContentDialog(
            title: Text('调试 · ${automation.name}'),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('当前步骤：${engine.debugIndex + 1}/${commands.length}'),
                  const SizedBox(height: 6),
                  Text(
                    '变量：${variables.isEmpty ? '无' : variables.entries.map((e) => '${e.key}=${e.value}').join('  ')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 160,
                    child: ListView.builder(
                      itemCount: commands.length,
                      itemBuilder: (_, i) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          engine.toggleBreakpoint(i);
                          setState(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              vertical: 3, horizontal: 4),
                          color: i == engine.debugIndex
                              ? FluentTheme.of(ctx)
                                  .accentColor
                                  .withValues(alpha: 0.2)
                              : null,
                          child: Row(children: [
                            Text(
                              engine.debugBreakpoints.contains(i) ? '●' : '○',
                              style: const TextStyle(fontSize: 11),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${i + 1}. ${ScriptEngine.formatScript([commands[i]]).replaceAll('\n', ' ')}',
                                style: const TextStyle(fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('日志',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  SizedBox(
                    height: 90,
                    child: SingleChildScrollView(
                      child: Text(engine.debugLogs.join('\n'),
                          style: const TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              Button(
                onPressed: () {
                  engine.debugStep();
                  setState(() {});
                },
                child: const Text('单步'),
              ),
              Button(
                onPressed: () {
                  engine.debugContinue();
                  setState(() {});
                },
                child: const Text('继续'),
              ),
              FilledButton(
                onPressed: () {
                  engine.stop();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('停止'),
              ),
            ],
          );
        },
      ),
    );
    engine.onDebugUpdate = null;
    engine.stop();
  }

  Future<void> _rename(
      BuildContext context, AppState state, ScriptModel automation) async {
    final controller = TextEditingController(text: automation.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: const Text('重命名'),
        content: TextBox(controller: controller, autofocus: true),
        actions: [
          Button(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty) return;
    automation.name = result;
    await state.updateAutomation(automation);
  }

  Future<void> _delete(
      BuildContext context, AppState state, ScriptModel automation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: const Text('删除'),
        content: Text('确定要删除「${automation.name}」吗？'),
        actions: [
          Button(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await state.removeAutomation(automation.id);
  }

  Future<void> _exportScript(ScriptModel automation) async {
    await FilePicker.platform.saveFile(
      dialogTitle: '导出脚本',
      fileName: '${automation.name}.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
      bytes: Uint8List.fromList(
        utf8.encode(ScriptEngine.formatScript(automation.commands)),
      ),
    );
  }

  Future<void> _exportAhk(ScriptModel automation) async {
    await FilePicker.platform.saveFile(
      dialogTitle: '导出 AHK',
      fileName: '${automation.name}.ahk',
      type: FileType.custom,
      allowedExtensions: ['ahk'],
      bytes: Uint8List.fromList(utf8.encode(toAhk(automation))),
    );
  }

  Future<void> _exportAll(AppState state) async {
    final json = const JsonEncoder.withIndent('  ')
        .convert(state.automations.map((a) => a.toJson()).toList());
    await FilePicker.platform.saveFile(
      dialogTitle: '导出全部',
      fileName: 'clicker_automations.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: Uint8List.fromList(utf8.encode(json)),
    );
  }

  Future<void> _importAll(BuildContext context, AppState state) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json', 'txt', 'clicker', 'ahk'],
      dialogTitle: '导入',
    );
    final path = picked?.files.first.path;
    if (path == null) return;
    try {
      final content = await File(path).readAsString();
      final imported = parseAutomationImport(content,
          p.extension(path).toLowerCase(), p.basenameWithoutExtension(path));
      for (final automation in imported) {
        await state.addAutomation(automation);
      }
    } catch (e) {
      if (!context.mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => ContentDialog(
          title: const Text('导入失败'),
          content: Text('无法解析文件: $e'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    }
  }

}

class _AutomationCard extends StatelessWidget {
  final ScriptModel automation;
  final bool engineEnabled;
  final Color subColor;
  final bool isDark;
  final VoidCallback onRun;
  final VoidCallback onDebug;
  final VoidCallback onEdit;
  final VoidCallback onRename;
  final VoidCallback onExportScript;
  final VoidCallback onExportAhk;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  const _AutomationCard({
    required this.automation,
    required this.engineEnabled,
    required this.subColor,
    required this.isDark,
    required this.onRun,
    required this.onDebug,
    required this.onEdit,
    required this.onRename,
    required this.onExportScript,
    required this.onExportAhk,
    required this.onDelete,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final dangerColor =
        isDark ? const Color(0xFFE06666) : const Color(0xFFC0392B);
    final accent = FluentTheme.of(context).accentColor;
    final config = automation.config;

    return Card(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(automation.name,
                style: const TextStyle(
                    fontWeight: FontWeight.w600, fontSize: 14)),
          ),
          if (config.repeatCount != 1) ...[
            _tag('x${config.repeatCount == 0 ? '∞' : config.repeatCount}',
                subColor),
            const SizedBox(width: 6),
          ],
          if (config.speed != 1.0) ...[
            _tag('${config.speed.toStringAsFixed(1)}x', subColor),
            const SizedBox(width: 6),
          ],
          if (config.hotkey != null && config.hotkey!.isNotEmpty) ...[
            _tag(config.hotkey!, accent),
            const SizedBox(width: 6),
          ],
          if (config.backgroundMode) ...[
            _tag('后台', accent),
            const SizedBox(width: 6),
          ],
          Text('${automation.commands.length} 条命令',
              style: TextStyle(fontSize: 12, color: subColor)),
          const SizedBox(width: 10),
          ToggleSwitch(checked: automation.enabled, onChanged: onToggle),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Button(
            onPressed: engineEnabled && automation.enabled ? onRun : null,
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.play, size: 14),
              SizedBox(width: 6),
              Text('运行'),
            ]),
          ),
          const SizedBox(width: 8),
          Button(
            onPressed: engineEnabled && automation.enabled ? onDebug : null,
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.bug, size: 14),
              SizedBox(width: 6),
              Text('调试'),
            ]),
          ),
          const SizedBox(width: 8),
          Button(
            onPressed: onEdit,
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.edit, size: 14),
              SizedBox(width: 6),
              Text('编辑'),
            ]),
          ),
          const Spacer(),
          DropDownButton(
            buttonBuilder: (context, onOpen) => IconButton(
              onPressed: onOpen,
              icon: Icon(FluentIcons.more, size: 14, color: subColor),
            ),
            items: [
              MenuFlyoutItem(
                onPressed: onRename,
                text: const Text('重命名', style: TextStyle(fontSize: 12)),
              ),
              MenuFlyoutItem(
                onPressed: onExportScript,
                text: const Text('导出脚本', style: TextStyle(fontSize: 12)),
              ),
              MenuFlyoutItem(
                onPressed: onExportAhk,
                text: const Text('导出 AHK', style: TextStyle(fontSize: 12)),
              ),
              MenuFlyoutItem(
                onPressed: onDelete,
                text: Text('删除',
                    style: TextStyle(fontSize: 12, color: dangerColor)),
              ),
            ],
          ),
        ]),
      ]),
    );
  }

  Widget _tag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: color)),
    );
  }
}

class AutomationEditorDialog extends StatefulWidget {
  final ScriptModel? initial;
  final List<String> macroNames;
  final List<String> scriptNames;
  final List<String> templateNames;

  const AutomationEditorDialog({
    super.key,
    this.initial,
    this.macroNames = const [],
    this.scriptNames = const [],
    this.templateNames = const [],
  });

  @override
  State<AutomationEditorDialog> createState() => _AutomationEditorDialogState();
}

class _AutomationEditorDialogState extends State<AutomationEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _textController;
  late ExecutionConfig _config;
  late List<ScriptCommand> _commands;
  bool _graphical = true;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initial?.name ?? '');
    _commands = List.of(widget.initial?.commands ?? const []);
    _textController =
        TextEditingController(text: ScriptEngine.formatScript(_commands));
    _config = widget.initial?.config ?? ExecutionConfig.defaults;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _textController.dispose();
    super.dispose();
  }

  void _setGraphical(bool value) {
    if (value == _graphical) return;
    if (value) {
      _commands = ScriptEngine.parseScript(_textController.text);
    } else {
      _textController.text = ScriptEngine.formatScript(_commands);
    }
    setState(() => _graphical = value);
  }

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt', 'clicker', 'json', 'ahk'],
      dialogTitle: '导入',
    );
    final path = picked?.files.first.path;
    if (path == null) return;
    try {
      final content = await File(path).readAsString();
      final extension = p.extension(path).toLowerCase();
      if (extension == '.ahk') {
        _commands = parseAhk(content);
        _textController.text = ScriptEngine.formatScript(_commands);
      } else if (extension == '.json') {
        final text = scriptTextFromJson(content);
        _textController.text = text;
        _commands = ScriptEngine.parseScript(text);
      } else {
        _textController.text = content;
        _commands = ScriptEngine.parseScript(content);
      }
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => ContentDialog(
          title: const Text('导入失败'),
          content: Text('无法解析文件: $e'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _showSyntax() async {
    final theme = FluentTheme.of(context);
    await showDialog(
      context: context,
      builder: (ctx) => ContentDialog(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
        title: const Text('语法'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: ScriptSyntaxReference(
              titleColor: theme.accentColor,
              codeColor: theme.resources.textFillColorPrimary,
              descColor: theme.resources.textFillColorSecondary,
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _export() async {
    final commands = _graphical
        ? _commands
        : ScriptEngine.parseScript(_textController.text);
    final name = _nameController.text.trim();
    await FilePicker.platform.saveFile(
      dialogTitle: '导出脚本',
      fileName: '${name.isEmpty ? '未命名' : name}.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
      bytes: Uint8List.fromList(
        utf8.encode(ScriptEngine.formatScript(commands)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
      title: Text(
          widget.initial == null ? '新建' : '编辑「${widget.initial!.name}」'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextBox(controller: _nameController, placeholder: '名称'),
                const SizedBox(height: 12),
                Row(children: [
                  Button(
                    onPressed: _graphical ? null : () => _setGraphical(true),
                    child: const Text('图形'),
                  ),
                  const SizedBox(width: 8),
                  Button(
                    onPressed: _graphical ? () => _setGraphical(false) : null,
                    child: const Text('文本'),
                  ),
                  const Spacer(),
                  Button(onPressed: _showSyntax, child: const Text('语法')),
                  const SizedBox(width: 8),
                  Button(onPressed: _import, child: const Text('导入')),
                  const SizedBox(width: 8),
                  Button(onPressed: _export, child: const Text('导出')),
                ]),
                const SizedBox(height: 12),
                if (_graphical)
                  ScriptBlockEditor(
                    commands: _commands,
                    onChanged: (value) => _commands = value,
                    macroNames: widget.macroNames,
                    scriptNames: widget.scriptNames,
                    templateNames: widget.templateNames,
                  )
                else ...[
                  TextBox(
                    controller: _textController,
                    maxLines: 14,
                    placeholder: 'click 100 200',
                    style: const TextStyle(fontFamily: 'Consolas', fontSize: 13),
                  ),
                ],
                const SizedBox(height: 16),
                ExecutionConfigPanel(
                  value: _config,
                  onChanged: (v) => setState(() => _config = v),
                ),
              ]),
        ),
      ),
      actions: [
        Button(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            final commands = _graphical
                ? _commands
                : ScriptEngine.parseScript(_textController.text);
            Navigator.pop(context, (
              name: name.isEmpty ? '未命名' : name,
              commands: commands,
              config: _config,
            ));
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}
