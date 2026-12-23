enum ActionKind {
  click,
  mouseDown,
  mouseUp,
  move,
  moveBy,
  drag,
  swipe,
  longPress,
  scroll,
  keyPress,
  keyRelease,
  keyTap,
  type,
  delay,
  repeat,
  ifCond,
  whileCond,
  waitUntil,
  breakLoop,
  continueLoop,
  setVar,
  addVar,
  log,
  startClicker,
  stopClicker,
  playMacro,
  playScript,
  stopAll,
  assertCond,
  clickImage,
  clickText,
  clickElement,
  funcDef,
  callFunc,
  returnFunc,
  calcVar,
}

class AutomationAction {
  final ActionKind kind;
  final Map<String, dynamic> params;
  final int? atMs;
  final List<AutomationAction> body;
  final List<AutomationAction> altBody;

  const AutomationAction(
    this.kind, {
    this.params = const {},
    this.atMs,
    this.body = const [],
    this.altBody = const [],
  });

  int intParam(String key, [int fallback = 0]) {
    final value = params[key];
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  double doubleParam(String key, [double fallback = 0]) {
    final value = params[key];
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  String stringParam(String key, [String fallback = '']) {
    final value = params[key];
    return value is String ? value : fallback;
  }

  String get button => stringParam('button', 'left');
  String get key => stringParam('key');
  int get x => intParam('x', -1);
  int get y => intParam('y', -1);
  int get ms => intParam('ms');

  AutomationAction withAt(int? atMs) => AutomationAction(kind,
      params: params, atMs: atMs, body: body, altBody: altBody);

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        if (params.isNotEmpty) 'params': params,
        if (atMs != null) 'atMs': atMs,
        if (body.isNotEmpty) 'body': body.map((a) => a.toJson()).toList(),
        if (altBody.isNotEmpty)
          'altBody': altBody.map((a) => a.toJson()).toList(),
      };

  factory AutomationAction.fromJson(Map<String, dynamic> json) {
    final rawParams = json['params'];
    return AutomationAction(
      ActionKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => ActionKind.delay,
      ),
      params: rawParams is Map
          ? rawParams.map((k, v) => MapEntry(k.toString(), v))
          : const {},
      atMs: json['atMs'] as int?,
      body: (json['body'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => AutomationAction.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      altBody: (json['altBody'] as List<dynamic>?)
              ?.whereType<Map>()
              .map((e) => AutomationAction.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
    );
  }
}
