import 'package:fluent_ui/fluent_ui.dart';
import 'package:provider/provider.dart';

import '../../services/app_state.dart';
import '../../services/trigger_service.dart';
import '../../services/vision_service.dart';
import '../../widgets/background_window_selector.dart';
import '../../widgets/coord_picker.dart';

class TriggerPage extends StatelessWidget {
  const TriggerPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final svc = state.triggerService;
    final accent = FluentTheme.of(context).accentColor;
    final subColor = FluentTheme.of(context).resources.textFillColorSecondary;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) => ScaffoldPage.scrollable(
      padding: const EdgeInsets.all(20),
      children: [
        Row(children: [
          Icon(FluentIcons.play, size: 20, color: accent),
          const SizedBox(width: 10),
          const Text('触发器',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const Spacer(),
          Button(
            onPressed: () => _editRule(context, svc, null),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(FluentIcons.add, size: 14),
              SizedBox(width: 6),
              Text('新建'),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        Text('满足触发条件时自动执行动作', style: TextStyle(fontSize: 13, color: subColor)),
        const SizedBox(height: 10),
        const BackgroundWindowSelector(),
        const SizedBox(height: 16),
        if (svc.rules.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text('还没有触发器',
                  style: TextStyle(fontSize: 13, color: subColor)),
            ),
          ),
        for (final rule in svc.rules)
          Card(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rule.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14)),
                      const SizedBox(height: 4),
                      Text('${rule.triggerLabel} → ${rule.actionLabel}',
                          style: TextStyle(fontSize: 12, color: subColor)),
                    ]),
              ),
              if (isVisionTrigger(rule.triggerType))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text('图像识别页管理',
                      style: TextStyle(fontSize: 11, color: subColor)),
                ),
              IconButton(
                icon: const Icon(FluentIcons.edit, size: 14),
                onPressed: isVisionTrigger(rule.triggerType)
                    ? null
                    : () => _editRule(context, svc, rule),
              ),
              IconButton(
                icon: const Icon(FluentIcons.delete, size: 14),
                onPressed: () => svc.remove(rule.id),
              ),
              ToggleSwitch(
                checked: rule.enabled,
                onChanged: (v) {
                  rule.enabled = v;
                  svc.save();
                },
              ),
            ]),
          ),
      ],
    ),
    );
  }

  Future<void> _editRule(
      BuildContext context, TriggerService svc, TriggerRule? rule) async {
    final result = await showDialog<TriggerRule>(
      context: context,
      builder: (ctx) => _RuleDialog(rule: rule),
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

class _RuleDialog extends StatefulWidget {
  final TriggerRule? rule;
  const _RuleDialog({this.rule});

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late String _triggerType;
  late String _actionType;
  late final TextEditingController _name;
  final Map<String, TextEditingController> _fields = {};
  final List<Map<String, dynamic>> _conditions = [];
  int? _tx, _ty, _tw, _th, _ax, _ay;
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
    _tx = rule == null ? null : (trigger['x'] as num?)?.toInt();
    _ty = rule == null ? null : (trigger['y'] as num?)?.toInt();
    _tw = rule == null ? null : (trigger['w'] as num?)?.toInt();
    _th = rule == null ? null : (trigger['h'] as num?)?.toInt();
    _ax = rule == null ? null : (action['x'] as num?)?.toInt();
    _ay = rule == null ? null : (action['y'] as num?)?.toInt();
    final defaults = <String, String>{
      'seconds': '${trigger['seconds'] ?? 5}',
      't_name': '${trigger['name'] ?? ''}',
      'threshold': '${trigger['threshold'] ?? 0.8}',
      'hex': '${trigger['hex'] ?? '#FF0000'}',
      'tolerance': '${trigger['tolerance'] ?? 40}',
      'target': '${trigger['target'] ?? ''}',
      'title': '${trigger['title'] ?? ''}',
      'path': '${trigger['path'] ?? ''}',
      'hotkey': '${trigger['hotkey'] ?? ''}',
      'a_name': '${action['name'] ?? ''}',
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
        trigger['x'] = _tx ?? 0;
        trigger['y'] = _ty ?? 0;
        trigger['tolerance'] = _int('tolerance');
        break;
      case 'ocr':
        trigger['target'] = _text('target');
        trigger['x'] = _tx ?? 0;
        trigger['y'] = _ty ?? 0;
        trigger['w'] = _tw ?? 0;
        trigger['h'] = _th ?? 0;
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
        action['x'] = _ax ?? 0;
        action['y'] = _ay ?? 0;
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
    final name = _name.text.trim().isEmpty ? '未命名触发器' : _name.text.trim();
    Navigator.pop(
      context,
      TriggerRule(
        id: widget.rule?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        enabled: widget.rule?.enabled ?? true,
        triggerType: _triggerType,
        trigger: trigger,
        actionType: _actionType,
        action: action,
      ),
    );
  }

  Widget _field(String label, String key, {String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(
              width: 90,
              child: Text(label, style: const TextStyle(fontSize: 13))),
          Expanded(
            child: TextBox(
              controller: _fields[key],
              placeholder: hint ?? '',
            ),
          ),
        ]),
      );

  Widget _pointField(String label, int? x, int? y, ValueChanged<(int, int)> onPicked) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13))),
          CoordPickerButton(
            x: x,
            y: y,
            pickPoint: () => VisionService.instance.pickCapturePoint(),
            onPoint: onPicked,
            placeholder: '点击选取位置',
          ),
        ]),
      );

  Widget _areaField(String label, int? x, int? y, int? w, int? h, ValueChanged<(int, int, int, int)> onPicked) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13))),
          CoordPickerButton(
            region: true,
            x: x,
            y: y,
            w: w,
            h: h,
            pickArea: () => VisionService.instance.pickCaptureArea(),
            onArea: onPicked,
            placeholder: '框选区域',
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: Text(widget.rule == null ? '新建触发器' : '编辑触发器'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  const SizedBox(width: 90, child: Text('名称', style: TextStyle(fontSize: 13))),
                  Expanded(child: TextBox(controller: _name, placeholder: '触发器名称')),
                ]),
              ),
              Row(children: [
                const SizedBox(width: 90, child: Text('触发条件', style: TextStyle(fontSize: 13))),
                Expanded(
                  child: ComboBox<String>(
                    value: _triggerType,
                    items: [
                      for (final t in _triggerTypes)
                        ComboBoxItem(value: t, child: Text(_triggerLabel(t))),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _triggerType = v);
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              if (_triggerType == 'group') ..._groupEditor(),
              if (_triggerType == 'interval') _field('间隔秒', 'seconds'),
              if (_triggerType == 'image') ...[
                _field('模板名', 't_name'),
                _field('阈值', 'threshold'),
              ],
              if (_triggerType == 'color') ...[
                _field('颜色', 'hex', hint: '#FF0000'),
                _pointField('位置', _tx, _ty, (p) => setState(() {
                  _tx = p.$1;
                  _ty = p.$2;
                })),
                _field('容差', 'tolerance'),
              ],
              if (_triggerType == 'ocr') ...[
                _field('文字', 'target'),
                _areaField('区域', _tx, _ty, _tw, _th, (sel) => setState(() {
                  final (sx, sy, sx2, sy2) = sel;
                  _tx = sx < sx2 ? sx : sx2;
                  _ty = sy < sy2 ? sy : sy2;
                  _tw = (sx2 - sx).abs();
                  _th = (sy2 - sy).abs();
                })),
              ],
              if (_triggerType == 'window') _field('标题包含', 'title'),
              if (_triggerType == 'file') _field('文件路径', 'path'),
              if (_triggerType == 'hotkey') _field('热键', 'hotkey', hint: 'Ctrl+Alt+K'),
              const SizedBox(height: 8),
              Row(children: [
                const SizedBox(width: 90, child: Text('动作', style: TextStyle(fontSize: 13))),
                Expanded(
                  child: ComboBox<String>(
                    value: _actionType,
                    items: [
                      for (final t in _actionTypes)
                        ComboBoxItem(value: t, child: Text(_actionLabel(t))),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _actionType = v);
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              if (_actionType == 'run_automation') _field('自动化名', 'a_name'),
              if (_actionType == 'click') ...[
                _pointField('位置', _ax, _ay, (p) => setState(() {
                  _ax = p.$1;
                  _ay = p.$2;
                })),
              ],
              if (_actionType == 'key') _field('按键', 'key', hint: 'enter'),
              if (_actionType == 'http') ...[
                _field('地址', 'url'),
                _field('方法', 'method', hint: 'GET'),
              ],
              if (_actionType == 'log') _field('内容', 'message'),
            ],
          ),
        ),
      ),
      actions: [
        Button(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }

  List<Widget> _groupEditor() {
    return [
      Row(children: [
        const SizedBox(width: 90, child: Text('组合方式', style: TextStyle(fontSize: 13))),
        Expanded(
          child: ComboBox<String>(
            value: _logic,
            items: const [
              ComboBoxItem(value: 'and', child: Text('全部满足')),
              ComboBoxItem(value: 'or', child: Text('任一满足')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _logic = v);
            },
          ),
        ),
      ]),
      const SizedBox(height: 6),
      for (var i = 0; i < _conditions.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            Expanded(
              child: Text(
                '${i + 1}. ${_conditionSummary(_conditions[i])}',
                style: const TextStyle(fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              icon: const Icon(FluentIcons.delete, size: 13),
              onPressed: () => setState(() => _conditions.removeAt(i)),
            ),
          ]),
        ),
      Button(
        onPressed: () async {
          final added = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (ctx) => const _ConditionDialog(),
          );
          if (added != null) setState(() => _conditions.add(added));
        },
        child: const Text('添加条件'),
      ),
      const SizedBox(height: 8),
    ];
  }

  String _conditionSummary(Map<String, dynamic> c) {
    final negate = c['negate'] == true ? '非 ' : '';
    switch (c['type']) {
      case 'image':
        return '$negate出现图像 ${c['name'] ?? ''}';
      case 'color':
        return '$negate颜色 ${c['hex'] ?? ''} @${c['x'] ?? 0},${c['y'] ?? 0}';
      case 'ocr':
        return '$negate识别到 ${c['target'] ?? ''}';
      case 'window':
        return '$negate窗口 ${c['title'] ?? ''}';
      case 'file':
        return '$negate文件 ${c['path'] ?? ''}';
      default:
        return '${c['type'] ?? ''}';
    }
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
}

class _ConditionDialog extends StatefulWidget {
  const _ConditionDialog();

  @override
  State<_ConditionDialog> createState() => _ConditionDialogState();
}

class _ConditionDialogState extends State<_ConditionDialog> {
  String _type = 'image';
  bool _negate = false;
  int? _x, _y, _w, _h;
  final Map<String, TextEditingController> _fields = {
    'name': TextEditingController(),
    'hex': TextEditingController(text: '#FF0000'),
    'tolerance': TextEditingController(text: '40'),
    'target': TextEditingController(),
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
        out['x'] = _x ?? 0;
        out['y'] = _y ?? 0;
        out['tolerance'] = _int('tolerance');
        break;
      case 'ocr':
        out['target'] = _text('target');
        out['x'] = _x ?? 0;
        out['y'] = _y ?? 0;
        out['w'] = _w ?? 0;
        out['h'] = _h ?? 0;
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
        child: Row(children: [
          SizedBox(
              width: 80, child: Text(label, style: const TextStyle(fontSize: 13))),
          Expanded(child: TextBox(controller: _fields[key])),
        ]),
      );

  Widget _pointField(String label, int? x, int? y, ValueChanged<(int, int)> onPicked) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 80, child: Text(label, style: const TextStyle(fontSize: 13))),
          CoordPickerButton(
            x: x,
            y: y,
            pickPoint: () => VisionService.instance.pickCapturePoint(),
            onPoint: onPicked,
            placeholder: '点击选取位置',
          ),
        ]),
      );

  Widget _areaField(String label, int? x, int? y, int? w, int? h, ValueChanged<(int, int, int, int)> onPicked) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 80, child: Text(label, style: const TextStyle(fontSize: 13))),
          CoordPickerButton(
            region: true,
            x: x,
            y: y,
            w: w,
            h: h,
            pickArea: () => VisionService.instance.pickCaptureArea(),
            onArea: onPicked,
            placeholder: '框选区域',
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: const Text('添加条件'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const SizedBox(width: 80, child: Text('条件', style: TextStyle(fontSize: 13))),
                Expanded(
                  child: ComboBox<String>(
                    value: _type,
                    items: const [
                      ComboBoxItem(value: 'image', child: Text('出现图像')),
                      ComboBoxItem(value: 'color', child: Text('颜色匹配')),
                      ComboBoxItem(value: 'ocr', child: Text('识别到文字')),
                      ComboBoxItem(value: 'window', child: Text('窗口出现')),
                      ComboBoxItem(value: 'file', child: Text('文件存在')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _type = v);
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                const SizedBox(width: 80, child: Text('取反', style: TextStyle(fontSize: 13))),
                ToggleSwitch(
                  checked: _negate,
                  onChanged: (v) => setState(() => _negate = v),
                ),
              ]),
              const SizedBox(height: 8),
              if (_type == 'image') _field('模板名', 'name'),
              if (_type == 'color') ...[
                _field('颜色', 'hex'),
                _pointField('位置', _x, _y, (p) => setState(() {
                  _x = p.$1;
                  _y = p.$2;
                })),
                _field('容差', 'tolerance'),
              ],
              if (_type == 'ocr') ...[
                _field('文字', 'target'),
                _areaField('区域', _x, _y, _w, _h, (sel) => setState(() {
                  final (sx, sy, sx2, sy2) = sel;
                  _x = sx < sx2 ? sx : sx2;
                  _y = sy < sy2 ? sy : sy2;
                  _w = (sx2 - sx).abs();
                  _h = (sy2 - sy).abs();
                })),
              ],
              if (_type == 'window') _field('标题', 'title'),
              if (_type == 'file') _field('路径', 'path'),
            ],
          ),
        ),
      ),
      actions: [
        Button(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('添加')),
      ],
    );
  }
}
