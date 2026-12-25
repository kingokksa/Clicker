import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/mobile_app_state.dart';
import '../../services/trigger_service.dart';

class MobileTriggerPage extends StatelessWidget {
  const MobileTriggerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<MobileAppState>();
    final svc = state.triggerService;
    final accent = state.accentColor;
    return Scaffold(
      appBar: AppBar(
        title: const Text('触发器'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => _editRule(context, svc, null),
          ),
        ],
      ),
      body: svc.rules.isEmpty
          ? Center(
              child: Text('还没有触发器',
                  style: TextStyle(color: Theme.of(context).colorScheme.outline)),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final rule in svc.rules)
                  Card(
                    elevation: 0,
                    child: ListTile(
                      title: Text(rule.name),
                      subtitle: Text(
                          '${rule.triggerLabel} → ${rule.actionLabel}'
                          '${isVisionTrigger(rule.triggerType) ? ' · 图像识别页管理' : ''}',
                          style: const TextStyle(fontSize: 12)),
                      onTap: isVisionTrigger(rule.triggerType)
                          ? null
                          : () => _editRule(context, svc, rule),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Switch(
                          value: rule.enabled,
                          activeThumbColor: accent,
                          onChanged: (v) {
                            rule.enabled = v;
                            svc.save();
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => svc.remove(rule.id),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
    );
  }

  Future<void> _editRule(
      BuildContext context, TriggerService svc, TriggerRule? rule) async {
    final result = await showDialog<TriggerRule>(
      context: context,
      builder: (ctx) => _MobileRuleDialog(rule: rule),
    );
    if (result == null) return;
    if (rule == null) {
      await svc.add(result);
    } else {
      rule
        ..name = result.name
        ..triggerType = result.triggerType
        ..trigger = result.trigger
        ..actionType = result.actionType
        ..action = result.action;
      await svc.save();
    }
  }
}

const _triggerTypes = [
  'interval',
  'image',
  'color',
  'ocr',
  'window',
  'file',
  'hotkey',
  'group',
];
const _actionTypes = ['run_automation', 'click', 'key', 'http', 'log'];

class _MobileRuleDialog extends StatefulWidget {
  final TriggerRule? rule;
  const _MobileRuleDialog({this.rule});

  @override
  State<_MobileRuleDialog> createState() => _MobileRuleDialogState();
}

class _MobileRuleDialogState extends State<_MobileRuleDialog> {
  late String _triggerType;
  late String _actionType;
  late final TextEditingController _name;
  final Map<String, TextEditingController> _fields = {};
  final List<Map<String, dynamic>> _conditions = [];
  String _logic = 'and';

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _triggerType = rule?.triggerType ?? 'interval';
    _actionType = rule?.actionType ?? 'run_automation';
    _name = TextEditingController(text: rule?.name ?? '');
    final trigger = rule?.trigger ?? const <String, dynamic>{};
    final action = rule?.action ?? const <String, dynamic>{};
    final defaults = <String, String>{
      'seconds': '${trigger['seconds'] ?? 5}',
      't_name': '${trigger['name'] ?? ''}',
      'threshold': '${trigger['threshold'] ?? 0.8}',
      'x': '${trigger['x'] ?? 0}',
      'y': '${trigger['y'] ?? 0}',
      'hex': '${trigger['hex'] ?? '#FF0000'}',
      'tolerance': '${trigger['tolerance'] ?? 40}',
      'target': '${trigger['target'] ?? ''}',
      'w': '${trigger['w'] ?? 0}',
      'h': '${trigger['h'] ?? 0}',
      'title': '${trigger['title'] ?? ''}',
      'path': '${trigger['path'] ?? ''}',
      'hotkey': '${trigger['hotkey'] ?? ''}',
      'a_name': '${action['name'] ?? ''}',
      'a_x': '${action['x'] ?? 0}',
      'a_y': '${action['y'] ?? 0}',
      'key': '${action['key'] ?? ''}',
      'url': '${action['url'] ?? ''}',
      'method': '${action['method'] ?? 'GET'}',
      'message': '${action['message'] ?? ''}',
    };
    defaults.forEach((k, v) => _fields[k] = TextEditingController(text: v));
    _logic = (trigger['logic'] as String?) ?? 'and';
    final rawConditions = trigger['conditions'];
    if (rawConditions is List) {
      for (final item in rawConditions) {
        if (item is Map) _conditions.add(item.cast<String, dynamic>());
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _text(String key) => _fields[key]!.text.trim();
  int _int(String key) => int.tryParse(_text(key)) ?? 0;
  double _double(String key) => double.tryParse(_text(key)) ?? 0;

  void _save() {
    final trigger = <String, dynamic>{};
    switch (_triggerType) {
      case 'group':
        trigger['logic'] = _logic;
        trigger['conditions'] = _conditions;
        break;
      case 'interval':
        trigger['seconds'] = _int('seconds') <= 0 ? 5 : _int('seconds');
        break;
      case 'image':
        trigger['name'] = _text('t_name');
        trigger['threshold'] = _double('threshold');
        break;
      case 'color':
        trigger['hex'] = _text('hex');
        trigger['x'] = _int('x');
        trigger['y'] = _int('y');
        trigger['tolerance'] = _int('tolerance');
        break;
      case 'ocr':
        trigger['target'] = _text('target');
        trigger['x'] = _int('x');
        trigger['y'] = _int('y');
        trigger['w'] = _int('w');
        trigger['h'] = _int('h');
        break;
      case 'window':
        trigger['title'] = _text('title');
        break;
      case 'file':
        trigger['path'] = _text('path');
        break;
      case 'hotkey':
        trigger['hotkey'] = _text('hotkey');
        break;
    }
    final action = <String, dynamic>{};
    switch (_actionType) {
      case 'run_automation':
        action['name'] = _text('a_name');
        break;
      case 'click':
        action['x'] = _int('a_x');
        action['y'] = _int('a_y');
        break;
      case 'key':
        action['key'] = _text('key');
        break;
      case 'http':
        action['url'] = _text('url');
        action['method'] = _text('method').isEmpty ? 'GET' : _text('method').toUpperCase();
        break;
      case 'log':
        action['message'] = _text('message');
        break;
    }
    Navigator.pop(
      context,
      TriggerRule(
        id: widget.rule?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: _name.text.trim().isEmpty ? '未命名触发器' : _name.text.trim(),
        enabled: widget.rule?.enabled ?? true,
        triggerType: _triggerType,
        trigger: trigger,
        actionType: _actionType,
        action: action,
      ),
    );
  }

  List<Widget> _groupEditor() {
    return [
      DropdownButtonFormField<String>(
        initialValue: _logic,
        decoration: const InputDecoration(labelText: '组合方式', isDense: true),
        items: const [
          DropdownMenuItem(value: 'and', child: Text('全部满足')),
          DropdownMenuItem(value: 'or', child: Text('任一满足')),
        ],
        onChanged: (v) {
          if (v != null) setState(() => _logic = v);
        },
      ),
      const SizedBox(height: 8),
      for (var i = 0; i < _conditions.length; i++)
        Row(children: [
          Expanded(
            child: Text(
              '${i + 1}. ${_summary(_conditions[i])}',
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            onPressed: () => setState(() => _conditions.removeAt(i)),
          ),
        ]),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () async {
            final added = await showDialog<Map<String, dynamic>>(
              context: context,
              builder: (ctx) => const _MobileConditionDialog(),
            );
            if (added != null) setState(() => _conditions.add(added));
          },
          child: const Text('添加条件'),
        ),
      ),
    ];
  }

  String _triggerLabel(String t) => switch (t) {
        'interval' => '定时',
        'image' => '出现图像',
        'color' => '颜色匹配',
        'ocr' => '识别到文字',
        'window' => '窗口出现',
        'file' => '文件存在',
        'hotkey' => '热键',
        'group' => '组合条件',
        _ => t,
      };

  String _actionLabel(String t) => switch (t) {
        'run_automation' => '运行自动化',
        'click' => '点击',
        'key' => '按键',
        'http' => '发送请求',
        'log' => '写日志',
        _ => t,
      };

  String _summary(Map<String, dynamic> c) {
    final negate = c['negate'] == true ? '非 ' : '';
    switch (c['type']) {
      case 'image':
        return '$negate图像 ${c['name'] ?? ''}';
      case 'color':
        return '$negate颜色 ${c['hex'] ?? ''}';
      case 'ocr':
        return '$negate文字 ${c['target'] ?? ''}';
      case 'window':
        return '$negate窗口 ${c['title'] ?? ''}';
      case 'file':
        return '$negate文件 ${c['path'] ?? ''}';
      default:
        return '${c['type'] ?? ''}';
    }
  }

  Widget _field(String label, String key) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: _fields[key],
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.rule == null ? '新建触发器' : '编辑触发器'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: '名称', isDense: true),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _triggerType,
              decoration: const InputDecoration(labelText: '触发条件', isDense: true),
              items: [
                for (final t in _triggerTypes)
                  DropdownMenuItem(value: t, child: Text(_triggerLabel(t))),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _triggerType = v);
              },
            ),
            const SizedBox(height: 8),
            if (_triggerType == 'group') ..._groupEditor(),
            if (_triggerType == 'interval') _field('间隔秒', 'seconds'),
            if (_triggerType == 'image') ...[
              _field('模板名', 't_name'),
              _field('阈值', 'threshold'),
            ],
            if (_triggerType == 'color') ...[
              _field('颜色', 'hex'),
              _field('X', 'x'),
              _field('Y', 'y'),
              _field('容差', 'tolerance'),
            ],
            if (_triggerType == 'ocr') ...[
              _field('文字', 'target'),
              _field('X', 'x'),
              _field('Y', 'y'),
              _field('宽', 'w'),
              _field('高', 'h'),
            ],
            if (_triggerType == 'window') _field('标题包含', 'title'),
            if (_triggerType == 'file') _field('文件路径', 'path'),
            if (_triggerType == 'hotkey') _field('热键', 'hotkey'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _actionType,
              decoration: const InputDecoration(labelText: '动作', isDense: true),
              items: [
                for (final t in _actionTypes)
                  DropdownMenuItem(value: t, child: Text(_actionLabel(t))),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _actionType = v);
              },
            ),
            const SizedBox(height: 8),
            if (_actionType == 'run_automation') _field('自动化名', 'a_name'),
            if (_actionType == 'click') ...[
              _field('X', 'a_x'),
              _field('Y', 'a_y'),
            ],
            if (_actionType == 'key') _field('按键', 'key'),
            if (_actionType == 'http') ...[
              _field('地址', 'url'),
              _field('方法', 'method'),
            ],
            if (_actionType == 'log') _field('内容', 'message'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

class _MobileConditionDialog extends StatefulWidget {
  const _MobileConditionDialog();

  @override
  State<_MobileConditionDialog> createState() => _MobileConditionDialogState();
}

class _MobileConditionDialogState extends State<_MobileConditionDialog> {
  String _type = 'image';
  bool _negate = false;
  final Map<String, TextEditingController> _fields = {
    'name': TextEditingController(),
    'hex': TextEditingController(text: '#FF0000'),
    'x': TextEditingController(text: '0'),
    'y': TextEditingController(text: '0'),
    'tolerance': TextEditingController(text: '40'),
    'target': TextEditingController(),
    'w': TextEditingController(text: '0'),
    'h': TextEditingController(text: '0'),
    'title': TextEditingController(),
    'path': TextEditingController(),
  };

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _text(String key) => _fields[key]!.text.trim();
  int _int(String key) => int.tryParse(_text(key)) ?? 0;

  void _save() {
    final out = <String, dynamic>{'type': _type};
    if (_negate) out['negate'] = true;
    switch (_type) {
      case 'image':
        out['name'] = _text('name');
        break;
      case 'color':
        out['hex'] = _text('hex');
        out['x'] = _int('x');
        out['y'] = _int('y');
        out['tolerance'] = _int('tolerance');
        break;
      case 'ocr':
        out['target'] = _text('target');
        out['x'] = _int('x');
        out['y'] = _int('y');
        out['w'] = _int('w');
        out['h'] = _int('h');
        break;
      case 'window':
        out['title'] = _text('title');
        break;
      case 'file':
        out['path'] = _text('path');
        break;
    }
    Navigator.pop(context, out);
  }

  Widget _field(String label, String key) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: _fields[key],
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加条件'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: '条件', isDense: true),
              items: const [
                DropdownMenuItem(value: 'image', child: Text('出现图像')),
                DropdownMenuItem(value: 'color', child: Text('颜色匹配')),
                DropdownMenuItem(value: 'ocr', child: Text('识别到文字')),
                DropdownMenuItem(value: 'window', child: Text('窗口出现')),
                DropdownMenuItem(value: 'file', child: Text('文件存在')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _type = v);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('取反', style: TextStyle(fontSize: 13)),
              value: _negate,
              onChanged: (v) => setState(() => _negate = v),
            ),
            if (_type == 'image') _field('模板名', 'name'),
            if (_type == 'color') ...[
              _field('颜色', 'hex'),
              _field('X', 'x'),
              _field('Y', 'y'),
              _field('容差', 'tolerance'),
            ],
            if (_type == 'ocr') ...[
              _field('文字', 'target'),
              _field('X', 'x'),
              _field('Y', 'y'),
              _field('宽', 'w'),
              _field('高', 'h'),
            ],
            if (_type == 'window') _field('标题', 'title'),
            if (_type == 'file') _field('路径', 'path'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _save, child: const Text('添加')),
      ],
    );
  }
}
