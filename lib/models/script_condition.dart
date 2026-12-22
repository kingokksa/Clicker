class ScriptCondition {
  final String type;
  final bool negate;
  final String target;
  final int x;
  final int y;
  final int w;
  final int h;
  final int color;
  final double threshold;
  final int tolerance;
  final String op;
  final String value;

  const ScriptCondition({
    required this.type,
    this.negate = false,
    this.target = '',
    this.x = 0,
    this.y = 0,
    this.w = 0,
    this.h = 0,
    this.color = 0,
    this.threshold = 0.8,
    this.tolerance = 40,
    this.op = '==',
    this.value = '',
  });

  static const String image = 'image';
  static const String colorType = 'color';
  static const String ocr = 'ocr';
  static const String variable = 'var';

  static const List<String> operators = ['==', '!=', '>=', '<=', '>', '<'];
  static const Set<String> _namedKeys = {'threshold', 'tolerance'};

  Map<String, dynamic> toJson() => {
        'type': type,
        if (negate) 'negate': true,
        if (target.isNotEmpty) 'target': target,
        if (type == colorType || type == ocr) ...{
          'x': x,
          'y': y,
        },
        if (type == ocr) ...{
          'w': w,
          'h': h,
        },
        if (type == colorType) 'color': color,
        if (type == image && threshold != 0.8) 'threshold': threshold,
        if (type == colorType && tolerance != 40) 'tolerance': tolerance,
        if (type == variable) ...{
          'op': op,
          'value': value,
        },
      };

  factory ScriptCondition.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? variable;
    return ScriptCondition(
      type: type,
      negate: json['negate'] == true,
      target: json['target'] as String? ?? '',
      x: (json['x'] as num?)?.toInt() ?? 0,
      y: (json['y'] as num?)?.toInt() ?? 0,
      w: (json['w'] as num?)?.toInt() ?? 0,
      h: (json['h'] as num?)?.toInt() ?? 0,
      color: (json['color'] as num?)?.toInt() ?? 0,
      threshold: (json['threshold'] as num?)?.toDouble() ?? 0.8,
      tolerance: (json['tolerance'] as num?)?.toInt() ?? 40,
      op: json['op'] as String? ?? '==',
      value: json['value'] as String? ?? '',
    );
  }

  ScriptCondition copyWith({
    bool? negate,
    String? target,
    int? x,
    int? y,
    int? w,
    int? h,
    int? color,
    double? threshold,
    int? tolerance,
    String? op,
    String? value,
  }) =>
      ScriptCondition(
        type: type,
        negate: negate ?? this.negate,
        target: target ?? this.target,
        x: x ?? this.x,
        y: y ?? this.y,
        w: w ?? this.w,
        h: h ?? this.h,
        color: color ?? this.color,
        threshold: threshold ?? this.threshold,
        tolerance: tolerance ?? this.tolerance,
        op: op ?? this.op,
        value: value ?? this.value,
      );

  static String formatColor(int argb) =>
      '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static int? parseColor(String text) {
    final raw = text.startsWith('#') ? text.substring(1) : text;
    if (raw.length != 6 && raw.length != 8) return null;
    final value = int.tryParse(raw, radix: 16);
    if (value == null) return null;
    return raw.length == 6 ? 0xFF000000 | value : value;
  }

  String format() {
    switch (type) {
      case image:
        final name = target.contains(' ') ? '"$target"' : target;
        final head = '${negate ? '找不到图像' : '找到图像'} $name';
        return threshold == 0.8 ? head : '$head threshold $threshold';
      case colorType:
        final head = '${negate ? '颜色不匹配' : '颜色匹配'} $x $y ${formatColor(color)}';
        return tolerance == 40 ? head : '$head tolerance $tolerance';
      case ocr:
        final head = 'OCR $x $y $w $h ${negate ? '不等于' : '包含'}';
        return target.contains(' ') ? '$head "$target"' : '$head $target';
      default:
        final name = target.contains(' ') ? '"$target"' : target;
        final val = value.contains(' ') ? '"$value"' : value;
        return '$name $op $val';
    }
  }

  String describe() {
    switch (type) {
      case image:
        return '${negate ? '找不到图像' : '找到图像'}「$target」';
      case colorType:
        return '${negate ? '颜色不匹配' : '颜色匹配'} ($x, $y) ${formatColor(color)}';
      case ocr:
        return 'OCR ($x, $y, $w, $h) ${negate ? '不等于' : '包含'}「$target」';
      default:
        return '$target $op $value';
    }
  }

  static (ScriptCondition, int)? parse(
    List<String> tokens,
    int start, {
    Set<String> stopAt = const {},
  }) {
    if (start >= tokens.length) return null;
    final head = tokens[start].toLowerCase();

    if (head == '找到图像' || head == '找不到图像') {
      final negate = head == '找不到图像';
      var end = start + 1;
      final names = <String>[];
      var threshold = 0.8;
      while (end < tokens.length) {
        final token = tokens[end];
        if (stopAt.contains(token.toLowerCase())) break;
        final lower = token.toLowerCase();
        if (_namedKeys.contains(lower)) {
          if (lower == 'threshold' && end + 1 < tokens.length) {
            threshold = double.tryParse(tokens[end + 1]) ?? 0.8;
            end += 2;
            continue;
          }
          end++;
          continue;
        }
        names.add(token);
        end++;
      }
      if (names.isEmpty) return null;
      return (
        ScriptCondition(
          type: image,
          negate: negate,
          target: _unquote(names.join(' ')),
          threshold: threshold,
        ),
        end,
      );
    }

    if (head == '颜色匹配' || head == '颜色不匹配') {
      final negate = head == '颜色不匹配';
      if (start + 3 >= tokens.length) return null;
      final x = int.tryParse(tokens[start + 1]);
      final y = int.tryParse(tokens[start + 2]);
      final color = parseColor(tokens[start + 3]);
      if (x == null || y == null || color == null) return null;
      var end = start + 4;
      var tolerance = 40;
      if (end < tokens.length && tokens[end].toLowerCase() == 'tolerance') {
        tolerance = int.tryParse(end + 1 < tokens.length ? tokens[end + 1] : '') ?? 40;
        end += 2;
      }
      return (
        ScriptCondition(
          type: colorType,
          negate: negate,
          x: x,
          y: y,
          color: color,
          tolerance: tolerance,
        ),
        end,
      );
    }

    if (head == 'ocr') {
      if (start + 5 >= tokens.length) return null;
      final x = int.tryParse(tokens[start + 1]);
      final y = int.tryParse(tokens[start + 2]);
      final w = int.tryParse(tokens[start + 3]);
      final h = int.tryParse(tokens[start + 4]);
      if (x == null || y == null || w == null || h == null) return null;
      final mode = tokens[start + 5].toLowerCase();
      if (mode != '包含' && mode != '不等于') return null;
      final text = <String>[];
      var end = start + 6;
      while (end < tokens.length) {
        if (stopAt.contains(tokens[end].toLowerCase())) break;
        text.add(tokens[end]);
        end++;
      }
      if (text.isEmpty) return null;
      return (
        ScriptCondition(
          type: ocr,
          negate: mode == '不等于',
          x: x,
          y: y,
          w: w,
          h: h,
          target: _unquote(text.join(' ')),
        ),
        end,
      );
    }

    if (start + 2 < tokens.length) {
      final opIndex = start + 1;
      final op = tokens[opIndex];
      if (operators.contains(op)) {
        final value = <String>[];
        var end = opIndex + 1;
        while (end < tokens.length) {
          if (stopAt.contains(tokens[end].toLowerCase())) break;
          value.add(tokens[end]);
          end++;
        }
        return (
          ScriptCondition(
            type: variable,
            target: _unquote(tokens[start]),
            op: op,
            value: _unquote(value.join(' ')),
          ),
          end,
        );
      }
    }

    return null;
  }

  static String _unquote(String text) {
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      return text.substring(1, text.length - 1);
    }
    return text;
  }
}
