import 'package:fluent_ui/fluent_ui.dart';

import '../models/script_condition.dart';
import '../models/script_model.dart';
import '../services/vision_service.dart';
import 'coord_picker.dart';

class _Node {
  static int _nextId = 0;

  final int id = _nextId++;
  String action;
  Map<String, dynamic> params;
  List<_Node> body;
  List<_Node> altBody;

  _Node(this.action, this.params, this.body, this.altBody);

  static List<_Node> listOf(Object? raw) {
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => from(ScriptCommand.fromJson(e.cast<String, dynamic>())))
        .toList();
  }

  static _Node from(ScriptCommand command) {
    final params = Map<String, dynamic>.from(command.params)
      ..remove('body')
      ..remove('altBody');
    return _Node(
      command.action,
      params,
      listOf(command.params['body']),
      listOf(command.params['altBody']),
    );
  }

  static List<_Node> fromCommands(List<ScriptCommand> commands) =>
      commands.map(from).toList();

  ScriptCommand toCommand() => ScriptCommand(action, {
        ...params,
        if (body.isNotEmpty)
          'body': body.map((n) => n.toCommand().toJson()).toList(),
        if (altBody.isNotEmpty)
          'altBody': altBody.map((n) => n.toCommand().toJson()).toList(),
      });

  static List<ScriptCommand> toCommands(List<_Node> nodes) =>
      nodes.map((n) => n.toCommand()).toList();

  bool get isBlock =>
      action == 'repeat_block' ||
      action == 'if_block' ||
      action == 'while_block' ||
      action == 'func_block';
}

const Map<String, String> _labels = {
  'click': '点击',
  'mousedown': '按下',
  'mouseup': '松开',
  'move': '移动到',
  'moveby': '相对移动',
  'drag': '拖拽',
  'swipe': '滑动',
  'longpress': '长按',
  'scroll': '滚轮',
  'key': '按键',
  'keydown': '按下键',
  'keyup': '松开键',
  'type': '输入文本',
  'delay': '等待',
  'repeat_block': '重复',
  'if_block': '如果',
  'while_block': '当',
  'wait_until': '等待条件',
  'break': '跳出循环',
  'continue': '跳过本次',
  'set': '设置变量',
  'add': '变量累加',
  'log': '输出日志',
  'start_clicker': '启动连点器',
  'stop_clicker': '停止连点器',
  'play_macro': '运行宏',
  'play_script': '运行脚本',
  'stop_all': '全部停止',
  'assert': '断言',
  'click_image': '点击图像',
  'click_text': '点击文字',
  'click_element': '点击控件',
  'func_block': '函数',
  'call': '调用函数',
  'return': '返回',
  'calc': '计算变量',
};

const List<String> _addableActions = [
  'click',
  'mousedown',
  'mouseup',
  'move',
  'moveby',
  'drag',
  'swipe',
  'longpress',
  'scroll',
  'key',
  'keydown',
  'keyup',
  'type',
  'delay',
  'if_block',
  'while_block',
  'wait_until',
  'repeat_block',
  'break',
  'continue',
  'set',
  'add',
  'log',
  'start_clicker',
  'stop_clicker',
  'play_macro',
  'play_script',
  'stop_all',
  'assert',
  'click_image',
  'click_text',
  'click_element',
  'func_block',
  'call',
  'return',
  'calc',
];

const List<String> _buttons = ['left', 'right', 'middle'];

class ScriptBlockEditor extends StatefulWidget {
  final List<ScriptCommand> commands;
  final ValueChanged<List<ScriptCommand>> onChanged;
  final List<String> macroNames;
  final List<String> scriptNames;
  final List<String> templateNames;

  const ScriptBlockEditor({
    super.key,
    required this.commands,
    required this.onChanged,
    this.macroNames = const [],
    this.scriptNames = const [],
    this.templateNames = const [],
  });

  @override
  State<ScriptBlockEditor> createState() => _ScriptBlockEditorState();
}

class _ScriptBlockEditorState extends State<ScriptBlockEditor> {
  late List<_Node> _nodes;
  final Map<String, TextEditingController> _controllers = {};

  @override
  void initState() {
    super.initState();
    _nodes = _Node.fromCommands(widget.commands);
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(String id, String text) {
    var controller = _controllers[id];
    if (controller == null) {
      controller = TextEditingController(text: text);
      _controllers[id] = controller;
    }
    return controller;
  }

  TextEditingController _controller(_Node node, String key) =>
      _controllerFor('${node.id}:$key', '${node.params[key] ?? ''}');

  void _emit() => widget.onChanged(_Node.toCommands(_nodes));

  void _add(List<_Node> target, String action) {
    setState(() {
      target.add(_defaultNode(action));
    });
    _emit();
  }

  static _Node _defaultNode(String action) {
    switch (action) {
      case 'click':
      case 'mousedown':
      case 'mouseup':
        return _Node(action, {'x': 0, 'y': 0, 'button': 'left'}, [], []);
      case 'move':
        return _Node(action, {'x': 0, 'y': 0}, [], []);
      case 'moveby':
        return _Node(action, {'dx': 0, 'dy': 0}, [], []);
      case 'drag':
      case 'swipe':
        return _Node(action, {
          'x': 0,
          'y': 0,
          'endX': 0,
          'endY': 0,
          'durationMs': action == 'drag' ? 300 : 200,
        }, [], []);
      case 'longpress':
        return _Node(action, {'x': 0, 'y': 0, 'durationMs': 1000}, [], []);
      case 'scroll':
        return _Node(action, {'dx': 0, 'dy': 0}, [], []);
      case 'key':
      case 'keydown':
      case 'keyup':
        return _Node(action, {'key': 'enter'}, [], []);
      case 'type':
        return _Node(action, {'text': '', 'delayMs': 30}, [], []);
      case 'delay':
        return _Node(action, {'ms': 100}, [], []);
      case 'repeat_block':
        return _Node(action, {'count': 3}, [], []);
      case 'if_block':
        return _Node(action, {
          'condition': const ScriptCondition(
            type: ScriptCondition.variable,
            target: 'count',
            op: '>=',
            value: '1',
          ).toJson(),
        }, [], []);
      case 'while_block':
        return _Node(action, {
          'condition': const ScriptCondition(
            type: ScriptCondition.variable,
            target: 'count',
            op: '>',
            value: '0',
          ).toJson(),
        }, [], []);
      case 'wait_until':
        return _Node(action, {
          'condition': const ScriptCondition(
            type: ScriptCondition.variable,
            target: 'count',
            op: '>=',
            value: '1',
          ).toJson(),
          'timeoutMs': 10000,
          'intervalMs': 200,
        }, [], []);
      case 'set':
        return _Node(action, {'name': 'count', 'value': '0'}, [], []);
      case 'add':
        return _Node(action, {'name': 'count', 'delta': 1}, [], []);
      case 'log':
        return _Node(action, {'message': ''}, [], []);
      case 'play_macro':
      case 'play_script':
        return _Node(action, {'target': ''}, [], []);
      case 'assert':
        return _Node(action, {
          'condition': const ScriptCondition(
            type: ScriptCondition.variable,
            target: 'count',
            op: '>=',
            value: '1',
          ).toJson(),
          'message': '',
        }, [], []);
      case 'click_image':
        return _Node(action, {
          'name': '',
          'timeoutMs': 5000,
          'threshold': 0,
          'offsetX': 0,
          'offsetY': 0,
        }, [], []);
      case 'click_text':
        return _Node(action, {'text': '', 'timeoutMs': 5000}, [], []);
      case 'click_element':
        return _Node(action, {'name': '', 'timeoutMs': 5000}, [], []);
      case 'func_block':
        return _Node(action, {'name': 'myFunc', 'params': ''}, [], []);
      case 'call':
        return _Node(action, {'name': 'myFunc', 'args': ''}, [], []);
      case 'return':
        return _Node(action, {'value': ''}, [], []);
      case 'calc':
        return _Node(action, {'name': 'result', 'expr': 'count + 1'}, [], []);
      default:
        return _Node(action, {}, [], []);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _level(_nodes, null),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: Button(
            onPressed: () => _pickAction(context, (action) => _add(_nodes, action)),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(FluentIcons.add, size: 14),
                SizedBox(width: 6),
                Text('添加动作'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickAction(
    BuildContext context,
    ValueChanged<String> onPicked,
  ) async {
    final theme = FluentTheme.of(context);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => FluentTheme(
        data: theme,
        child: ContentDialog(
        title: const Text('选择动作'),
        content: SizedBox(
          width: 420,
          height: 420,
          child: ListView(
            children: [
              for (final action in _addableActions)
                ListTile(
                  title: Text(_labels[action] ?? action),
                  onPressed: () => Navigator.pop(context, action),
                ),
            ],
          ),
        ),
        actions: [
          Button(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
        ),
      ),
    );
    if (action != null) onPicked(action);
  }

  Widget _level(List<_Node> nodes, _Node? parent) {
    if (nodes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          '空',
          style: TextStyle(
            fontSize: 12,
            color: FluentTheme.of(context).resources.textFillColorTertiary,
          ),
        ),
      );
    }
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: nodes.length,
      onReorderItem: (oldIndex, newIndex) {
        setState(() {
          final node = nodes.removeAt(oldIndex);
          nodes.insert(newIndex, node);
        });
        _emit();
      },
      itemBuilder: (context, index) {
        final node = nodes[index];
        return Column(
          key: ObjectKey(node),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(node, nodes, index, parent),
            if (node.isBlock)
              Padding(
                padding: const EdgeInsets.only(left: 18),
                child: _blockBody(node, nodes, index),
              ),
          ],
        );
      },
    );
  }

  Widget _blockBody(_Node node, List<_Node> siblings, int index) {
    final children = <Widget>[
      _level(node.body, node),
      if (node.action == 'repeat_block')
        _structureFooter(
          '结束',
          onAdd: () => _pickAction(context, (action) => _add(node.body, action)),
        )
      else ...[
        if (node.altBody.isNotEmpty) ...[
          _structureLabel(node.action == 'if_block' ? '否则' : ''),
          _level(node.altBody, node),
        ],
        _structureFooter(
          '结束',
          onAdd: () => _pickAction(context, (action) => _add(node.body, action)),
          onAddElse: node.action == 'if_block'
              ? () {
                  setState(() {
                    node.altBody.add(_defaultNode('delay'));
                  });
                  _emit();
                }
              : null,
        ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _structureLabel(String text) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: FluentTheme.of(context).resources.textFillColorSecondary,
          ),
        ),
      );

  Widget _structureFooter(
    String text, {
    VoidCallback? onAdd,
    VoidCallback? onAddElse,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: FluentTheme.of(context).resources.textFillColorSecondary,
            ),
          ),
          const Spacer(),
          if (onAddElse != null)
            _miniButton('加否则', onAddElse),
          if (onAdd != null) ...[
            const SizedBox(width: 6),
            _miniButton('加动作', onAdd),
          ],
        ],
      ),
    );
  }

  Widget _miniButton(String text, VoidCallback onPressed) => Button(
        onPressed: onPressed,
        child: Text(text, style: const TextStyle(fontSize: 11)),
      );

  Widget _row(
    _Node node,
    List<_Node> siblings,
    int index,
    _Node? parent,
  ) {
    final theme = FluentTheme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: theme.resources.cardBackgroundFillColorSecondary,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: theme.resources.controlStrokeColorDefault),
      ),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(
                  FluentIcons.gripper_dots_vertical,
                  size: 12,
                  color: theme.resources.textFillColorTertiary,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 76,
            child: Text(
              _labels[node.action] ?? node.action,
              style: const TextStyle(fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(child: _params(node)),
          _rowMenu(node, siblings, index, parent),
        ],
      ),
    );
  }

  Widget _rowMenu(
    _Node node,
    List<_Node> siblings,
    int index,
    _Node? parent,
  ) {
    return DropDownButton(
      buttonBuilder: (context, onOpen) => IconButton(
        onPressed: onOpen,
        iconButtonMode: IconButtonMode.tiny,
        icon: Icon(
          FluentIcons.more,
          size: 12,
          color: FluentTheme.of(context).resources.textFillColorTertiary,
        ),
      ),
      items: [
        MenuFlyoutItem(
          text: const Text('上移'),
          onPressed: index > 0
              ? () {
                  setState(() {
                    final n = siblings.removeAt(index);
                    siblings.insert(index - 1, n);
                  });
                  _emit();
                }
              : null,
        ),
        MenuFlyoutItem(
          text: const Text('下移'),
          onPressed: index < siblings.length - 1
              ? () {
                  setState(() {
                    final n = siblings.removeAt(index);
                    siblings.insert(index + 1, n);
                  });
                  _emit();
                }
              : null,
        ),
        MenuFlyoutItem(
          text: const Text('缩进'),
          onPressed: index > 0 && siblings[index - 1].isBlock
              ? () {
                  setState(() {
                    final n = siblings.removeAt(index);
                    siblings[index - 1].body.add(n);
                  });
                  _emit();
                }
              : null,
        ),
        MenuFlyoutItem(
          text: const Text('取消缩进'),
          onPressed: parent != null
              ? () {
                  setState(() {
                    siblings.removeAt(index);
                    parent.body.add(node);
                  });
                  _emit();
                }
              : null,
        ),
        if (node.action == 'if_block')
          MenuFlyoutItem(
            text: const Text('复制到否则分支'),
            onPressed: () {
              setState(() {
                if (node.altBody.isEmpty) {
                  node.altBody.add(_defaultNode('delay'));
                }
              });
              _emit();
            },
          ),
        MenuFlyoutItem(
          text: const Text('删除'),
          onPressed: () {
            setState(() => siblings.removeAt(index));
            _emit();
          },
        ),
      ],
    );
  }

  Widget _params(_Node node) {
    final p = node.params;
    switch (node.action) {
      case 'click':
        return _wrap([
          _pointPicker(node, 'x', 'y', '选取位置'),
          _button(node),
          _num(node, 'holdMs', '按住ms'),
          _check(node, 'doubleClick', '双击'),
        ]);
      case 'mousedown':
      case 'mouseup':
        return _wrap([
          _pointPicker(node, 'x', 'y', '选取位置'),
          _button(node),
        ]);
      case 'move':
        return _wrap([_pointPicker(node, 'x', 'y', '选取位置')]);
      case 'moveby':
        return _wrap([_num(node, 'dx', 'dX'), _num(node, 'dy', 'dY')]);
      case 'drag':
      case 'swipe':
        return _wrap([
          _pointPicker(node, 'x', 'y', '选取起点'),
          _pointPicker(node, 'endX', 'endY', '选取终点'),
          _num(node, 'durationMs', '时长ms'),
        ]);
      case 'longpress':
        return _wrap([
          _pointPicker(node, 'x', 'y', '选取位置'),
          _num(node, 'durationMs', '时长ms'),
        ]);
      case 'scroll':
        return _wrap([_num(node, 'dx', 'dX'), _num(node, 'dy', 'dY')]);
      case 'key':
      case 'keydown':
      case 'keyup':
        return _wrap([_text(node, 'key', '键名', width: 120)]);
      case 'type':
        return _wrap([
          _text(node, 'text', '文本', width: 220),
          _num(node, 'delayMs', '间隔ms'),
        ]);
      case 'delay':
        return _wrap([_num(node, 'ms', '毫秒')]);
      case 'repeat_block':
        return _wrap([_num(node, 'count', '次数')]);
      case 'if_block':
      case 'while_block':
        return _condition(node, (p['condition'] as Map?)?.cast<String, dynamic>());
      case 'wait_until':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _condition(node, (p['condition'] as Map?)?.cast<String, dynamic>()),
            const SizedBox(height: 4),
            _wrap([
              _num(node, 'timeoutMs', '超时ms'),
              _num(node, 'intervalMs', '间隔ms'),
            ]),
          ],
        );
      case 'set':
        return _wrap([
          _text(node, 'name', '变量', width: 100),
          _text(node, 'value', '值', width: 160),
        ]);
      case 'add':
        return _wrap([
          _text(node, 'name', '变量', width: 100),
          _text(node, 'delta', '增量', width: 80),
        ]);
      case 'log':
        return _wrap([_text(node, 'message', '内容', width: 240)]);
      case 'play_macro':
        return _wrap([
          _target(node, widget.macroNames),
        ]);
      case 'play_script':
        return _wrap([
          _target(node, widget.scriptNames),
        ]);
      case 'assert':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _condition(node, (p['condition'] as Map?)?.cast<String, dynamic>()),
            const SizedBox(height: 4),
            _wrap([_text(node, 'message', '失败提示', width: 200)]),
          ],
        );
      case 'click_image':
        return _wrap([
          _text(node, 'name', '模板名', width: 140),
          _num(node, 'timeoutMs', '超时ms'),
          _num(node, 'offsetX', '偏移X'),
          _num(node, 'offsetY', '偏移Y'),
        ]);
      case 'click_text':
        return _wrap([
          _text(node, 'text', '文字', width: 160),
          _num(node, 'timeoutMs', '超时ms'),
        ]);
      case 'click_element':
        return _wrap([
          _text(node, 'name', '控件名', width: 160),
          _num(node, 'timeoutMs', '超时ms'),
        ]);
      case 'func_block':
        return _wrap([
          _text(node, 'name', '函数名', width: 120),
          _text(node, 'params', '参数（空格分隔）', width: 200),
        ]);
      case 'call':
        return _wrap([
          _text(node, 'name', '函数名', width: 120),
          _text(node, 'args', '参数', width: 200),
        ]);
      case 'return':
        return _wrap([_text(node, 'value', '返回值', width: 200)]);
      case 'calc':
        return _wrap([
          _text(node, 'name', '变量', width: 100),
          _text(node, 'expr', '表达式', width: 220),
        ]);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _wrap(List<Widget> children) => Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      );

  Widget _pointPicker(_Node node, String xKey, String yKey, String placeholder) {
    final x = (node.params[xKey] as num?)?.toInt();
    final y = (node.params[yKey] as num?)?.toInt();
    return CoordPickerButton(
      x: x,
      y: y,
      pickPoint: () => VisionService.instance.pickCapturePoint(),
      onPoint: (p) {
        setState(() {
          node.params[xKey] = p.$1;
          node.params[yKey] = p.$2;
        });
        _emit();
      },
      placeholder: placeholder,
      dense: true,
    );
  }

  Widget _num(_Node node, String key, String hint) {
    return SizedBox(
      width: key == 'x' || key == 'y' || key == 'dx' || key == 'dy' ? 64 : 78,
      child: TextBox(
        controller: _controller(node, key),
        placeholder: hint,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        style: const TextStyle(fontSize: 12),
        onChanged: (value) {
          final parsed = num.tryParse(value.trim());
          node.params[key] = parsed ?? value.trim();
          _emit();
        },
      ),
    );
  }

  Widget _text(_Node node, String key, String hint, {double width = 120}) {
    return SizedBox(
      width: width,
      child: TextBox(
        controller: _controller(node, key),
        placeholder: hint,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        style: const TextStyle(fontSize: 12),
        onChanged: (value) {
          node.params[key] = value;
          _emit();
        },
      ),
    );
  }

  Widget _check(_Node node, String key, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          checked: node.params[key] == true,
          onChanged: (value) {
            setState(() {
              if (value == true) {
                node.params[key] = true;
              } else {
                node.params.remove(key);
              }
            });
            _emit();
          },
        ),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _button(_Node node) {
    final current = '${node.params['button'] ?? 'left'}';
    return SizedBox(
      width: 84,
      child: ComboBox<String>(
        value: _buttons.contains(current) ? current : 'left',
        isExpanded: true,
        items: [
          for (final b in _buttons)
            ComboBoxItem(
              value: b,
              child: Text(
                switch (b) {
                  'right' => '右键',
                  'middle' => '中键',
                  _ => '左键',
                },
                style: const TextStyle(fontSize: 12),
              ),
            ),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() => node.params['button'] = value);
          _emit();
        },
      ),
    );
  }

  Widget _target(_Node node, List<String> options) {
    final current = '${node.params['target'] ?? ''}';
    return SizedBox(
      width: 180,
      child: ComboBox<String>(
        value: options.contains(current) ? current : null,
        isExpanded: true,
        placeholder: Text(
          current.isEmpty ? '未选择' : current,
          style: const TextStyle(fontSize: 12),
        ),
        items: [
          for (final name in options)
            ComboBoxItem(
              value: name,
              child: Text(name, style: const TextStyle(fontSize: 12)),
            ),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() => node.params['target'] = value);
          _emit();
        },
      ),
    );
  }

  Widget _condition(_Node node, Map<String, dynamic>? raw) {
    final condition =
        raw == null ? null : ScriptCondition.fromJson(raw);
    final kind = condition == null
        ? 'var'
        : condition.type == ScriptCondition.image
            ? (condition.negate ? 'image_not' : 'image')
            : condition.type == ScriptCondition.colorType
                ? (condition.negate ? 'color_not' : 'color')
                : condition.type == ScriptCondition.ocr
                    ? (condition.negate ? 'ocr_not' : 'ocr')
                    : 'var';

    void update(ScriptCondition next) {
      setState(() => node.params['condition'] = next.toJson());
      _emit();
    }

    final current = condition ?? const ScriptCondition(type: 'var');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 132,
          child: ComboBox<String>(
            value: kind,
            isExpanded: true,
            items: const [
              ComboBoxItem(value: 'image', child: Text('找到图像', style: TextStyle(fontSize: 12))),
              ComboBoxItem(value: 'image_not', child: Text('找不到图像', style: TextStyle(fontSize: 12))),
              ComboBoxItem(value: 'color', child: Text('颜色匹配', style: TextStyle(fontSize: 12))),
              ComboBoxItem(value: 'color_not', child: Text('颜色不匹配', style: TextStyle(fontSize: 12))),
              ComboBoxItem(value: 'ocr', child: Text('OCR 包含', style: TextStyle(fontSize: 12))),
              ComboBoxItem(value: 'ocr_not', child: Text('OCR 不包含', style: TextStyle(fontSize: 12))),
              ComboBoxItem(value: 'var', child: Text('变量比较', style: TextStyle(fontSize: 12))),
            ],
            onChanged: (value) {
              if (value == null) return;
              switch (value) {
                case 'image':
                case 'image_not':
                  update(ScriptCondition(
                    type: ScriptCondition.image,
                    negate: value == 'image_not',
                    target: current.type == ScriptCondition.image
                        ? current.target
                        : (widget.templateNames.isNotEmpty
                            ? widget.templateNames.first
                            : ''),
                  ));
                  break;
                case 'color':
                case 'color_not':
                  update(ScriptCondition(
                    type: ScriptCondition.colorType,
                    negate: value == 'color_not',
                    x: current.x,
                    y: current.y,
                    color: current.color == 0 ? 0xFFFF0000 : current.color,
                    tolerance: current.tolerance,
                  ));
                  break;
                case 'ocr':
                case 'ocr_not':
                  update(ScriptCondition(
                    type: ScriptCondition.ocr,
                    negate: value == 'ocr_not',
                    target: current.type == ScriptCondition.ocr ? current.target : '',
                    x: current.x,
                    y: current.y,
                    w: current.w == 0 ? 200 : current.w,
                    h: current.h == 0 ? 50 : current.h,
                  ));
                  break;
                default:
                  update(ScriptCondition(
                    type: ScriptCondition.variable,
                    target: current.type == ScriptCondition.variable
                        ? current.target
                        : 'count',
                    op: current.op,
                    value: current.value,
                  ));
              }
            },
          ),
        ),
        const SizedBox(height: 4),
        _wrap(_conditionFields(node, current, update)),
      ],
    );
  }

  List<Widget> _conditionFields(
    _Node node,
    ScriptCondition condition,
    ValueChanged<ScriptCondition> update,
  ) {
    String id(String field) => '${node.id}:cond:${condition.type}:$field';
    switch (condition.type) {
      case ScriptCondition.image:
        return [
          _conditionTarget(
            id('target'),
            condition,
            update,
            widget.templateNames,
            '模板',
          ),
          _conditionNumber(
            id('threshold'),
            condition.threshold,
            '阈值',
            70,
            (value) => update(condition.copyWith(threshold: value)),
          ),
        ];
      case ScriptCondition.colorType:
        return [
          CoordPickerButton(
            x: condition.x,
            y: condition.y,
            pickPoint: () => VisionService.instance.pickCapturePoint(),
            onPoint: (p) => update(condition.copyWith(x: p.$1, y: p.$2)),
            placeholder: '选取位置',
            dense: true,
          ),
          _conditionText(
            id('color'),
            ScriptCondition.formatColor(condition.color),
            '#RRGGBB',
            100,
            (value) {
              final parsed = ScriptCondition.parseColor(value);
              if (parsed != null) update(condition.copyWith(color: parsed));
            },
          ),
          _conditionNumber(
              id('tolerance'),
              condition.tolerance.toDouble(),
              '容差',
              70,
              (value) =>
                  update(condition.copyWith(tolerance: value.round()))),
        ];
      case ScriptCondition.ocr:
        return [
          CoordPickerButton(
            region: true,
            x: condition.x,
            y: condition.y,
            w: condition.w,
            h: condition.h,
            pickArea: () => VisionService.instance.pickCaptureArea(),
            onArea: (sel) {
              final (sx, sy, sx2, sy2) = sel;
              update(condition.copyWith(
                x: sx < sx2 ? sx : sx2,
                y: sy < sy2 ? sy : sy2,
                w: (sx2 - sx).abs(),
                h: (sy2 - sy).abs(),
              ));
            },
            placeholder: '框选区域',
            dense: true,
          ),
          _conditionText(id('target'), condition.target, '文本', 160,
              (value) => update(condition.copyWith(target: value))),
        ];
      default:
        return [
          _conditionText(id('target'), condition.target, '变量', 100,
              (value) => update(condition.copyWith(target: value))),
          SizedBox(
            width: 70,
            child: ComboBox<String>(
              value: ScriptCondition.operators.contains(condition.op)
                  ? condition.op
                  : '==',
              isExpanded: true,
              items: [
                for (final op in ScriptCondition.operators)
                  ComboBoxItem(
                    value: op,
                    child: Text(op, style: const TextStyle(fontSize: 12)),
                  ),
              ],
              onChanged: (value) {
                if (value != null) update(condition.copyWith(op: value));
              },
            ),
          ),
          _conditionText(id('value'), condition.value, '值', 120,
              (value) => update(condition.copyWith(value: value))),
        ];
    }
  }

  Widget _conditionTarget(
    String id,
    ScriptCondition condition,
    ValueChanged<ScriptCondition> update,
    List<String> options,
    String hint,
  ) {
    if (options.isEmpty) {
      return SizedBox(
        width: 160,
        child: TextBox(
          controller: _controllerFor(id, condition.target),
          placeholder: hint,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          style: const TextStyle(fontSize: 12),
          onChanged: (value) => update(condition.copyWith(target: value)),
        ),
      );
    }
    return SizedBox(
      width: 160,
      child: ComboBox<String>(
        value: options.contains(condition.target) ? condition.target : null,
        isExpanded: true,
        placeholder: Text(
          condition.target.isEmpty ? '未选择' : condition.target,
          style: const TextStyle(fontSize: 12),
        ),
        items: [
          for (final name in options)
            ComboBoxItem(
              value: name,
              child: Text(name, style: const TextStyle(fontSize: 12)),
            ),
        ],
        onChanged: (value) {
          if (value != null) update(condition.copyWith(target: value));
        },
      ),
    );
  }

  Widget _conditionNumber(
    String id,
    double value,
    String hint,
    double width,
    ValueChanged<double> onChanged,
  ) {
    return SizedBox(
      width: width,
      child: TextBox(
        controller: _controllerFor(
          id,
          value == value.roundToDouble()
              ? value.round().toString()
              : value.toString(),
        ),
        placeholder: hint,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        style: const TextStyle(fontSize: 12),
        onChanged: (text) {
          final parsed = double.tryParse(text.trim());
          if (parsed != null) onChanged(parsed);
        },
      ),
    );
  }

  Widget _conditionText(
    String id,
    String value,
    String hint,
    double width,
    ValueChanged<String> onChanged,
  ) {
    return SizedBox(
      width: width,
      child: TextBox(
        controller: _controllerFor(id, value),
        placeholder: hint,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        style: const TextStyle(fontSize: 12),
        onChanged: onChanged,
      ),
    );
  }
}
