import 'package:flutter/widgets.dart';

const List<({String title, List<({String syntax, String desc})> items})>
    _groups = [
  (
    title: '鼠标',
    items: [
      (syntax: 'click x y [按键]', desc: '点击，按键默认 left'),
      (syntax: 'mousedown x y [按键]', desc: '按下不放'),
      (syntax: 'mouseup x y [按键]', desc: '抬起'),
      (syntax: 'move x y', desc: '移动到坐标'),
      (syntax: 'moveby dx dy', desc: '相对当前位置移动'),
      (syntax: 'drag x1 y1 x2 y2 [时长]', desc: '拖拽'),
      (syntax: 'swipe x1 y1 x2 y2 [时长]', desc: '滑动'),
      (syntax: 'longpress x y [时长]', desc: '长按'),
      (syntax: 'scroll dx dy', desc: '滚轮，正值向下'),
    ],
  ),
  (
    title: '键盘',
    items: [
      (syntax: 'key 键名', desc: '按一次'),
      (syntax: 'keydown 键名', desc: '按下不放'),
      (syntax: 'keyup 键名', desc: '抬起'),
      (syntax: 'type 文本 [延迟]', desc: '输入文字，延迟为每字毫秒'),
    ],
  ),
  (
    title: '流程',
    items: [
      (syntax: 'delay 毫秒', desc: '等待'),
      (syntax: 'repeat 次数', desc: '重复到 end，0 表示无限'),
      (syntax: 'if 条件', desc: '条件成立走下一段，可用 else / elseif'),
      (syntax: 'while 条件', desc: '条件成立时反复执行到 end'),
      (syntax: 'wait_until 条件', desc: '等条件成立，可选 timeout / interval'),
      (syntax: 'break', desc: '跳出当前循环'),
      (syntax: 'continue', desc: '跳过本轮剩余步骤'),
      (syntax: 'set 变量 值', desc: '赋值'),
      (syntax: 'add 变量 增量', desc: '累加，文字则拼接'),
      (syntax: 'log 文本', desc: '写一行日志'),
      (syntax: 'assert 条件 [message 文本]', desc: '条件不成立时报错停止'),
      (syntax: 'func 名称 [参数...]', desc: '定义函数，到 end 结束'),
      (syntax: 'call 名称 [参数...]', desc: '调用函数，返回值写入 result'),
      (syntax: 'return [值]', desc: '结束函数并返回值'),
      (syntax: 'calc 变量 表达式', desc: '四则运算与字符串拼接'),
      (syntax: 'set 变量 =表达式', desc: '等号开头时按表达式求值'),
      (syntax: 'end', desc: '结束最近的块'),
    ],
  ),
  (
    title: '条件',
    items: [
      (syntax: '找到图像 名称', desc: '屏幕上找到模板'),
      (syntax: '找不到图像 名称', desc: '屏幕上没有模板'),
      (syntax: '颜色匹配 x y #RRGGBB', desc: '该点颜色接近指定值'),
      (syntax: '颜色不匹配 x y #RRGGBB', desc: '该点颜色远离指定值'),
      (syntax: 'OCR x y w h 包含 文本', desc: '区域内识别到文字'),
      (syntax: '变量 运算符 值', desc: '运算符 == != > < >= <='),
    ],
  ),
  (
    title: '其他',
    items: [
      (syntax: 'start_clicker', desc: '启动连点'),
      (syntax: 'stop_clicker', desc: '停止连点'),
      (syntax: 'click_image 名称 [timeout 毫秒] [offset dx dy]', desc: '找到模板并点击中心'),
      (syntax: 'click_text 文字 [timeout 毫秒]', desc: '识别到文字后点击'),
      (syntax: 'click_element 名称 [timeout 毫秒]', desc: '按控件名查找并点击（Windows）'),
      (syntax: 'play_macro 名称', desc: '运行另一个自动化'),
      (syntax: 'play_script 名称', desc: '运行另一个自动化'),
      (syntax: 'stop_all', desc: '停止全部运行'),
    ],
  ),
];

class ScriptSyntaxReference extends StatelessWidget {
  const ScriptSyntaxReference({
    super.key,
    required this.titleColor,
    required this.codeColor,
    required this.descColor,
  });

  final Color titleColor;
  final Color codeColor;
  final Color descColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in _groups) ...[
          Text(
            group.title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 6),
          for (final entry in group.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 196,
                    child: Text(
                      entry.syntax,
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 12,
                        color: codeColor,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      entry.desc,
                      style: TextStyle(fontSize: 12, color: descColor),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}
