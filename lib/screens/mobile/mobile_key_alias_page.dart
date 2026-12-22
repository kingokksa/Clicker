import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/key_alias.dart';
import '../../services/key_alias_service.dart';
import '../../services/mobile_app_state.dart';

class MobileKeyAliasPage extends StatefulWidget {
  const MobileKeyAliasPage({super.key});

  @override
  State<MobileKeyAliasPage> createState() => _MobileKeyAliasPageState();
}

class _MobileKeyAliasPageState extends State<MobileKeyAliasPage> {
  final KeyAliasService _svc = KeyAliasService.instance;

  @override
  void initState() {
    super.initState();
    _svc.ensureLoaded();
  }

  Future<void> _addAlias() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => const _AliasEditDialog(),
    );
    if (result == null) return;
    await _svc.addAlias(result.$1, result.$2);
  }

  Future<void> _editAlias(int index) async {
    final current = _svc.aliases[index];
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => _AliasEditDialog(initial: current),
    );
    if (result == null) return;
    await _svc.updateAlias(index, name: result.$1, key: result.$2);
  }

  Future<void> _newProfile() async {
    final ctrl = TextEditingController(text: '方案 ${_svc.profiles.length + 1}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建方案'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '方案名称'),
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
    await _svc.addProfile(name);
  }

  Future<void> _renameProfile() async {
    final current = _svc.activeProfile;
    if (current == null) return;
    final ctrl = TextEditingController(text: current.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名方案'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '方案名称'),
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
    await _svc.renameProfile(_svc.activeIndex, name);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<MobileAppState>();
    final isDark = state.themeMode == 'dark';
    final accent = state.accentColor;
    final cardColor = isDark ? const Color(0xFF22223A) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark
        ? Theme.of(context).colorScheme.outline
        : Colors.black54;

    return ListenableBuilder(
      listenable: _svc,
      builder: (context, _) {
        final profiles = _svc.profiles;
        final aliases = _svc.aliases;
        return Scaffold(
          appBar: AppBar(
            title: const Text('按键别名'),
            centerTitle: true,
            backgroundColor: isDark
                ? const Color(0xFF1A1A2E)
                : accent.withValues(alpha: 0.1),
            foregroundColor: isDark ? Colors.white : accent,
            elevation: 0,
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
            children: [
              Card(
                color: cardColor,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(children: [
                    Expanded(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: _svc.activeIndex,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (var i = 0; i < profiles.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(
                                profiles[i].name,
                                style:
                                    TextStyle(color: textColor, fontSize: 14),
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) _svc.setActive(v);
                        },
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.edit, size: 18, color: accent),
                      onPressed: _renameProfile,
                      tooltip: '重命名方案',
                    ),
                    IconButton(
                      icon: Icon(Icons.add, size: 18, color: accent),
                      onPressed: _newProfile,
                      tooltip: '新建方案',
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: profiles.length > 1
                            ? Theme.of(context).colorScheme.error
                            : subColor,
                      ),
                      onPressed: profiles.length > 1
                          ? () => _svc.removeProfile(_svc.activeIndex)
                          : null,
                      tooltip: '删除方案',
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              if (aliases.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: Text('暂无别名',
                        style: TextStyle(fontSize: 13, color: subColor)),
                  ),
                )
              else
                Card(
                  color: cardColor,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  child: Column(children: [
                    for (var i = 0; i < aliases.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      ListTile(
                        title: Text(
                          '$keyAliasPrefix${aliases[i].name}',
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              color: textColor),
                        ),
                        subtitle: Text(
                          keySpecLabel(aliases[i].key),
                          style: TextStyle(fontSize: 12, color: subColor),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(Icons.edit, size: 18, color: accent),
                              onPressed: () => _editAlias(i),
                              tooltip: '编辑',
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              onPressed: () => _svc.removeAlias(i),
                              tooltip: '删除',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: _addAlias,
            backgroundColor: accent,
            child: const Icon(Icons.add, color: Colors.white),
          ),
        );
      },
    );
  }
}

class _AliasEditDialog extends StatefulWidget {
  final KeyAlias? initial;
  const _AliasEditDialog({this.initial});

  @override
  State<_AliasEditDialog> createState() => _AliasEditDialogState();
}

class _AliasEditDialogState extends State<_AliasEditDialog> {
  late final TextEditingController _nameCtrl;
  late int _categoryIndex;
  late String _key;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initial?.name ?? '');
    _key = widget.initial?.key ?? 'space';
    _categoryIndex = keySpecCategories
        .indexWhere((c) => c.$2.contains(_key))
        .clamp(0, keySpecCategories.length - 1);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final category = keySpecCategories[_categoryIndex];
    return AlertDialog(
      title: Text(widget.initial == null ? '添加别名' : '编辑别名'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '别名', labelText: '名称'),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _categoryIndex,
          decoration: const InputDecoration(labelText: '类别'),
          items: [
            for (var i = 0; i < keySpecCategories.length; i++)
              DropdownMenuItem(
                value: i,
                child: Text(keySpecCategories[i].$1),
              ),
          ],
          onChanged: (v) {
            if (v == null) return;
            setState(() {
              _categoryIndex = v;
              _key = keySpecCategories[v].$2.first;
            });
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue:
              category.$2.contains(_key) ? _key : category.$2.first,
          decoration: const InputDecoration(labelText: '按键'),
          items: [
            for (final k in category.$2)
              DropdownMenuItem(value: k, child: Text(keySpecLabel(k))),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _key = v);
          },
        ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        TextButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(context, (name, _key));
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}
