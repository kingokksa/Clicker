import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fluent_ui/fluent_ui.dart' as fluent;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../models/execution_config.dart';
import '../../services/automation_io.dart';
import '../../services/mobile_app_state.dart';
import '../../services/run_history_service.dart';
import '../../services/script_engine.dart';
import '../../services/vision_template_store.dart';
import '../../widgets/debounced_double_field.dart';
import '../../widgets/script_block_editor.dart';
import '../../widgets/script_syntax_reference.dart';

class MobileAutomationPage extends StatelessWidget {
  const MobileAutomationPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<MobileAppState>();
    final isDark = state.themeMode == 'dark';
    final accent = state.accentColor;
    final automations = state.automations;
    final isRecording = state.isRecording;
    final isPlaying = state.isPlaying;

    return Scaffold(
      appBar: AppBar(
        title: const Text('自动化'),
        centerTitle: true,
        backgroundColor:
            isDark ? const Color(0xFF1A1A2E) : accent.withValues(alpha: 0.1),
        foregroundColor: isDark ? Colors.white : accent,
        elevation: 0,
        actions: [
          if (!isRecording && !isPlaying)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (action) {
                if (action == 'import') _importAll(context, state);
                if (action == 'export') _exportAll(state);
                if (action == 'runs') _showRuns(context, state);
              },
              itemBuilder: (ctx) => const [
                PopupMenuItem(value: 'runs', child: Text('运行记录')),
                PopupMenuItem(value: 'import', child: Text('导入')),
                PopupMenuItem(value: 'export', child: Text('导出全部')),
              ],
            ),
          if (!isRecording && !isPlaying)
            IconButton(
              icon: const Icon(Icons.fiber_manual_record),
              onPressed: () => state.startRecording(),
            ),
          if (isRecording)
            IconButton(
              icon: const Icon(Icons.stop),
              onPressed: () => _saveRecording(context, state),
            ),
          if (isRecording)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => state.cancelRecording(),
            ),
          if (isPlaying)
            IconButton(
              icon: const Icon(Icons.stop_circle),
              onPressed: state.stopAutomation,
            ),
        ],
      ),
      body: Column(children: [
        if (isRecording)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Theme.of(context).colorScheme.error.withValues(alpha: 0.15),
            child: Row(children: [
              Icon(
                  state.isPaused ? Icons.pause : Icons.fiber_manual_record,
                  color: Theme.of(context).colorScheme.error,
                  size: 16),
              const SizedBox(width: 8),
              Text(
                  '${state.isPaused ? '录制已暂停' : '录制中'} ${state.recordingEventCount} 个事件',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
            ]),
          ),
        if (isPlaying)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: accent.withValues(alpha: 0.15),
            child: Row(children: [
              Icon(Icons.play_circle_filled, color: accent, size: 16),
              const SizedBox(width: 8),
              Text(
                  '播放中 ${state.playbackEventIndex + 1}/${state.playbackTotalEvents}',
                  style: TextStyle(
                      color: accent, fontWeight: FontWeight.w600)),
            ]),
          ),
        if (state.macroError.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.15),
            child: Text(state.macroError,
                style: TextStyle(color: Theme.of(context).colorScheme.tertiary, fontSize: 13)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Card(
            color: isDark ? const Color(0xFF22223A) : Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: SwitchListTile(
              title: Text('自动化功能',
                  style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white : Colors.black87)),
              value: state.scriptEngineEnabled,
              activeThumbColor: accent,
              onChanged: state.setScriptEngineEnabled,
            ),
          ),
        ),
        Expanded(
          child: automations.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.playlist_play, size: 48, color: Theme.of(context).colorScheme.outline),
                    const SizedBox(height: 12),
                    Text('暂无自动化',
                        style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.outline)),
                  ]),
                )
              : ListView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  itemCount: automations.length,
                  itemBuilder: (ctx, i) =>
                      _card(context, state, automations[i], isDark, accent),
                ),
        ),
      ]),
      floatingActionButton: !isRecording && !isPlaying
          ? FloatingActionButton(
              onPressed: () => _openEditor(context, state, null),
              backgroundColor: accent,
              child: const Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }

  void _showRuns(BuildContext context, MobileAppState state) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('运行记录'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListenableBuilder(
            listenable: RunHistoryService.instance,
            builder: (context, _) {
              final records = RunHistoryService.instance.records.take(20).toList();
              if (records.isEmpty) {
                return const Text('还没有运行记录');
              }
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final r in records)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        r.success ? Icons.check_circle : Icons.error,
                        size: 18,
                        color: r.success ? state.accentColor : Colors.red,
                      ),
                      title: Text(r.name, style: const TextStyle(fontSize: 13)),
                      subtitle: Text(
                        '${r.durationMs}ms${r.error.isEmpty ? '' : '  ${r.error}'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => RunHistoryService.instance.clear(),
            child: const Text('清空'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, MobileAppState state, ScriptModel automation,
      bool isDark, Color accent) {
    final cfg = automation.config;
    final parts = <String>[
      '${automation.commands.length} 条命令',
      '重复 ${cfg.repeatCount == 0 ? "无限" : "${cfg.repeatCount}次"}',
      '${cfg.speed}x',
    ];

    return Card(
      color: isDark ? const Color(0xFF22223A) : Colors.white,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        title: Text(automation.name,
            style: TextStyle(
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black87)),
        subtitle: Text(parts.join(' | '),
            style: TextStyle(
                fontSize: 12, color: isDark ? Theme.of(context).colorScheme.outline : Colors.black54)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(
            value: automation.enabled,
            activeThumbColor: accent,
            onChanged: (v) {
              automation.enabled = v;
              state.updateAutomation(automation);
            },
          ),
          IconButton(
            icon: Icon(
              Icons.play_arrow,
              color: state.scriptEngineEnabled && automation.enabled
                  ? accent
                  : Theme.of(context).colorScheme.outline,
            ),
            onPressed: state.scriptEngineEnabled && automation.enabled
                ? () => state.runAutomation(automation)
                : null,
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert,
                color: isDark ? Theme.of(context).colorScheme.outline : Colors.black54),
            onSelected: (action) {
              switch (action) {
                case 'debug':
                  _openDebug(context, state, automation);
                  break;
                case 'edit':
                  _openEditor(context, state, automation);
                  break;
                case 'rename':
                  _rename(context, state, automation);
                  break;
                case 'script':
                  _exportScript(automation);
                  break;
                case 'ahk':
                  _exportAhk(automation);
                  break;
                case 'delete':
                  _confirmDelete(context, state, automation);
                  break;
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'debug', child: Text('调试')),
              PopupMenuItem(value: 'edit', child: Text('编辑')),
              PopupMenuItem(value: 'rename', child: Text('重命名')),
              PopupMenuItem(value: 'script', child: Text('导出脚本')),
              PopupMenuItem(value: 'ahk', child: Text('导出 AHK')),
              PopupMenuItem(value: 'delete', child: Text('删除')),
            ],
          ),
        ]),
      ),
    );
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

  Future<void> _exportAll(MobileAppState state) async {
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

  Future<void> _importAll(
      BuildContext context, MobileAppState state) async {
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
        builder: (ctx) => AlertDialog(
          title: const Text('导入失败'),
          content: Text('无法解析文件: $e'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _rename(BuildContext context, MobileAppState state,
      ScriptModel automation) async {
    final ctrl = TextEditingController(text: automation.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '名称'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    automation.name = name;
    await state.updateAutomation(automation);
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

  void _confirmDelete(
      BuildContext context, MobileAppState state, ScriptModel automation) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除确认'),
        content: Text('确定要删除「${automation.name}」吗？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              state.removeAutomation(automation.id);
              Navigator.pop(ctx);
            },
            child: Text('删除', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        ],
      ),
    );
  }

  Future<void> _saveRecording(
      BuildContext context, MobileAppState state) async {
    if (!state.isPaused) state.pauseRecording();
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存录制'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '名称'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null) return;
    await state.stopRecording(name: name.isEmpty ? '录制' : name);
  }

  void _openDebug(
      BuildContext context, MobileAppState state, ScriptModel automation) {
    final engine = state.scriptEngine;
    if (engine.isRunning) return;
    engine.debugRun(ScriptModel(
      id: automation.id,
      name: automation.name,
      commands: automation.commands,
      config: automation.config,
    ));
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          engine.onDebugUpdate = () {
            if (ctx.mounted) setState(() {});
          };
          final commands = automation.commands;
          final vars = engine.debugVariables;
          return AlertDialog(
            title: Text('调试 · ${automation.name}'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('步骤 ${engine.debugIndex + 1}/${commands.length}',
                      style: const TextStyle(fontSize: 12)),
                  Text(
                    vars.isEmpty
                        ? '变量：无'
                        : '变量：${vars.entries.map((e) => '${e.key}=${e.value}').join('  ')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 180,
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
                              vertical: 4, horizontal: 4),
                          color: i == engine.debugIndex
                              ? state.accentColor.withValues(alpha: 0.18)
                              : null,
                          child: Text(
                            '${engine.debugBreakpoints.contains(i) ? '●' : '○'} ${i + 1}. '
                            '${ScriptEngine.formatScript([commands[i]]).replaceAll('\n', ' ')}',
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 80,
                    child: SingleChildScrollView(
                      child: Text(engine.debugLogs.join('\n'),
                          style: const TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  engine.debugStep();
                  setState(() {});
                },
                child: const Text('单步'),
              ),
              TextButton(
                onPressed: () {
                  engine.debugContinue();
                  setState(() {});
                },
                child: const Text('继续'),
              ),
              TextButton(
                onPressed: () {
                  engine.stop();
                  Navigator.pop(ctx);
                },
                child: const Text('停止'),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      engine.onDebugUpdate = null;
      engine.stop();
    });
  }

  void _openEditor(
      BuildContext context, MobileAppState state, ScriptModel? automation) async {
    final templates = await VisionTemplateStore.instance.loadAll();
    if (!context.mounted) return;
    final names = state.automations.map((a) => a.name).toList();
    Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _MobileAutomationEditor(
            state: state,
            automation: automation,
            macroNames: names,
            scriptNames: names,
            templateNames: templates.map((t) => t.name).toList(),
          ),
        ));
  }
}

class _MobileAutomationEditor extends StatefulWidget {
  final MobileAppState state;
  final ScriptModel? automation;
  final List<String> macroNames;
  final List<String> scriptNames;
  final List<String> templateNames;

  const _MobileAutomationEditor({
    required this.state,
    this.automation,
    this.macroNames = const [],
    this.scriptNames = const [],
    this.templateNames = const [],
  });

  @override
  State<_MobileAutomationEditor> createState() =>
      _MobileAutomationEditorState();
}

class _MobileAutomationEditorState extends State<_MobileAutomationEditor> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _textCtrl;
  late int _repeatCount;
  late double _speed;
  late bool _enabled;
  late bool _soundEnabled;
  late List<ScriptCommand> _commands;
  bool _graphical = true;

  @override
  void initState() {
    super.initState();
    final s = widget.automation;
    _nameCtrl = TextEditingController(text: s?.name ?? '');
    _commands = List.of(s?.commands ?? const []);
    _textCtrl =
        TextEditingController(text: ScriptEngine.formatScript(_commands));
    _repeatCount = s?.config.repeatCount ?? 1;
    _speed = s?.config.speed ?? 1.0;
    _enabled = s?.enabled ?? true;
    _soundEnabled = s?.config.soundEnabled ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  void _setGraphical(bool value) {
    if (value == _graphical) return;
    if (value) {
      _commands = ScriptEngine.parseScript(_textCtrl.text);
    } else {
      _textCtrl.text = ScriptEngine.formatScript(_commands);
    }
    setState(() => _graphical = value);
  }

  Future<void> _import() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt', 'clicker', 'json', 'ahk'],
      dialogTitle: '导入',
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.first.path;
    if (path == null) return;
    try {
      final content = await File(path).readAsString();
      final extension = p.extension(path).toLowerCase();
      if (extension == '.ahk') {
        _commands = parseAhk(content);
        _textCtrl.text = ScriptEngine.formatScript(_commands);
      } else {
        final text =
            extension == '.json' ? scriptTextFromJson(content) : content;
        _textCtrl.text = text;
        _commands = ScriptEngine.parseScript(text);
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('导入失败'),
          content: Text('无法解析文件: $e'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _export() async {
    final commands =
        _graphical ? _commands : ScriptEngine.parseScript(_textCtrl.text);
    final name = _nameCtrl.text.trim();
    await FilePicker.platform.saveFile(
      dialogTitle: '导出脚本',
      fileName: '${name.isEmpty ? '未命名' : name}.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
      bytes:
          Uint8List.fromList(utf8.encode(ScriptEngine.formatScript(commands))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.themeMode == 'dark';
    final accent = widget.state.accentColor;

    return Scaffold(
      appBar: AppBar(
        title: Text(
            widget.automation != null
                ? '编辑「${widget.automation!.name}」'
                : '新建'),
        centerTitle: true,
        backgroundColor:
            isDark ? const Color(0xFF1A1A2E) : accent.withValues(alpha: 0.1),
        foregroundColor: isDark ? Colors.white : accent,
        elevation: 0,
        actions: [
          IconButton(icon: const Icon(Icons.save), onPressed: _save),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
                labelText: '名称', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: _settingCard(
                    '重复次数',
                    _repeatCount == 0 ? '无限' : '$_repeatCount',
                    isDark,
                    _showRepeatDialog)),
            const SizedBox(width: 8),
            Expanded(
                child: _settingCard('速度', '${_speed}x', isDark,
                    () => _showSpeedDialog())),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: _settingCard('启用', _enabled ? '开' : '关', isDark, () {
              setState(() => _enabled = !_enabled);
            })),
            const SizedBox(width: 8),
            Expanded(
                child: _settingCard('音效', _soundEnabled ? '开' : '关', isDark, () {
              setState(() => _soundEnabled = !_soundEnabled);
            })),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('图形')),
                ButtonSegment(value: false, label: Text('文本')),
              ],
              selected: {_graphical},
              showSelectedIcon: false,
              onSelectionChanged: (value) => _setGraphical(value.first),
            ),
            const Spacer(),
            TextButton(onPressed: _showSyntax, child: const Text('语法')),
            TextButton(onPressed: _import, child: const Text('导入')),
            TextButton(onPressed: _export, child: const Text('导出')),
          ]),
          const SizedBox(height: 8),
          if (_graphical)
            fluent.FluentTheme(
              data: fluent.FluentThemeData(
                brightness: isDark ? Brightness.dark : Brightness.light,
              ),
              child: ScriptBlockEditor(
                commands: _commands,
                onChanged: (value) => _commands = value,
                macroNames: widget.macroNames,
                scriptNames: widget.scriptNames,
                templateNames: widget.templateNames,
              ),
            )
          else ...[
            TextField(
              controller: _textCtrl,
              maxLines: 12,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              decoration: const InputDecoration(
                hintText: 'click 100 200',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _settingCard(
      String label, String value, bool isDark, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Card(
        color: isDark ? const Color(0xFF22223A) : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.outline)),
            const SizedBox(height: 2),
            Text(value,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : Colors.black87)),
          ]),
        ),
      ),
    );
  }

  void _showSyntax() {
    final isDark = widget.state.themeMode == 'dark';
    final accent = widget.state.accentColor;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('语法'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: ScriptSyntaxReference(
              titleColor: accent,
              codeColor: isDark ? Colors.white : Colors.black87,
              descColor: Theme.of(context).colorScheme.outline,
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  void _showRepeatDialog() {
    final ctrl = TextEditingController(
        text: _repeatCount == 0 ? '' : _repeatCount.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重复次数'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: '0 = 无限'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () {
              setState(() => _repeatCount = int.tryParse(ctrl.text) ?? 1);
              Navigator.pop(ctx);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _showSpeedDialog() {
    double speed = _speed;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('播放速度'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DebouncedDoubleField(
              value: speed,
              min: 0.1,
              max: 10.0,
              decimals: 1,
              suffix: 'x',
              width: 110,
              isDark: Theme.of(ctx).brightness == Brightness.dark,
              onChanged: (v) => setDialogState(() => speed = v),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            TextButton(
              onPressed: () {
                setState(() => _speed = speed);
                Navigator.pop(ctx);
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  void _save() {
    final commands =
        _graphical ? _commands : ScriptEngine.parseScript(_textCtrl.text);
    if (commands.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final name = _nameCtrl.text.trim();
    final config = (widget.automation?.config ?? ExecutionConfig.defaults)
        .copyWith(
            repeatCount: _repeatCount,
            speed: _speed,
            soundEnabled: _soundEnabled);
    if (widget.automation == null) {
      widget.state.addAutomation(ScriptModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name.isEmpty ? '未命名' : name,
        commands: commands,
        enabled: _enabled,
        config: config,
      ));
    } else {
      final a = widget.automation!;
      a.name = name.isEmpty ? '未命名' : name;
      a.commands = commands;
      a.enabled = _enabled;
      a.config = config;
      widget.state.updateAutomation(a);
    }
    Navigator.pop(context);
  }
}
