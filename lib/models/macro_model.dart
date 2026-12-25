
import 'dart:convert';

import 'execution_config.dart';

enum MacroEventType {
  mouseDown,
  mouseUp,
  click,
  keyPress,
  keyRelease,
  scroll,
  wait,
  drag,
  swipe,
  mouseMove,
  mouseMoveBy,
  startClicker,
  stopClicker,
  runScript,
}

class MacroEvent {
  final MacroEventType type;
  final int timestampMs;
  final int holdMs;
  final int waitMs;
  final String? button;
  final int? x;
  final int? y;
  final String? key;
  final double? scrollDx;
  final double? scrollDy;
  final int? endX;
  final int? endY;
  final int? durationMs;
  final String? targetId;

  const MacroEvent({
    required this.type,
    required this.timestampMs,
    this.holdMs = 0,
    this.waitMs = 0,
    this.button,
    this.x,
    this.y,
    this.key,
    this.scrollDx,
    this.scrollDy,
    this.endX,
    this.endY,
    this.durationMs,
    this.targetId,
  });

  factory MacroEvent.fromJson(Map<String, dynamic> json) {
    return MacroEvent(
      type: MacroEventType.values.firstWhere((e) => e.name == json['type']),
      timestampMs: json['timestampMs'] ?? 0,
      holdMs: json['holdMs'] ?? 0,
      waitMs: json['waitMs'] ?? 0,
      button: json['button'],
      x: json['x'],
      y: json['y'],
      key: json['key'],
      scrollDx: (json['scrollDx'] as num?)?.toDouble(),
      scrollDy: (json['scrollDy'] as num?)?.toDouble(),
      endX: json['endX'],
      endY: json['endY'],
      durationMs: json['durationMs'],
      targetId: json['targetId'],
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'timestampMs': timestampMs,
        if (holdMs > 0) 'holdMs': holdMs,
        if (waitMs > 0) 'waitMs': waitMs,
        if (button != null) 'button': button,
        if (x != null) 'x': x,
        if (y != null) 'y': y,
        if (key != null) 'key': key,
        if (scrollDx != null) 'scrollDx': scrollDx,
        if (scrollDy != null) 'scrollDy': scrollDy,
        if (endX != null) 'endX': endX,
        if (endY != null) 'endY': endY,
        if (durationMs != null) 'durationMs': durationMs,
        if (targetId != null) 'targetId': targetId,
      };

  MacroEvent copyWith({
    MacroEventType? type,
    int? timestampMs,
    int? holdMs,
    int? waitMs,
    Object? button = _notProvided,
    int? x,
    int? y,
    Object? key = _notProvided,
    double? scrollDx,
    double? scrollDy,
    int? endX,
    int? endY,
    int? durationMs,
    Object? targetId = _notProvided,
  }) {
    return MacroEvent(
      type: type ?? this.type,
      timestampMs: timestampMs ?? this.timestampMs,
      holdMs: holdMs ?? this.holdMs,
      waitMs: waitMs ?? this.waitMs,
      button: button == _notProvided ? this.button : button as String?,
      x: x ?? this.x,
      y: y ?? this.y,
      key: key == _notProvided ? this.key : key as String?,
      scrollDx: scrollDx ?? this.scrollDx,
      scrollDy: scrollDy ?? this.scrollDy,
      endX: endX ?? this.endX,
      endY: endY ?? this.endY,
      durationMs: durationMs ?? this.durationMs,
      targetId: targetId == _notProvided ? this.targetId : targetId as String?,
    );
  }

  static const _notProvided = Object();
}

class MacroModel {
  String id;
  String name;
  List<MacroEvent> events;
  int repeatCount;
  double speed;
  DateTime createdAt;
  String? hotkey;
  bool backgroundMode;
  int backgroundTargetHwnd;
  int backgroundTargetX;
  int backgroundTargetY;
  String backgroundTargetWindowTitle;
  bool soundEnabled;
  bool enabled;
  int screenWidth;
  int screenHeight;

  MacroModel({
    required this.id,
    this.name = '未命名宏',
    List<MacroEvent>? events,
    this.repeatCount = 1,
    this.speed = 1.0,
    DateTime? createdAt,
    this.hotkey,
    this.backgroundMode = false,
    this.backgroundTargetHwnd = 0,
    this.backgroundTargetX = 0,
    this.backgroundTargetY = 0,
    this.backgroundTargetWindowTitle = '',
    this.soundEnabled = true,
    this.enabled = true,
    this.screenWidth = 0,
    this.screenHeight = 0,
  })  : events = events ?? [],
        createdAt = createdAt ?? DateTime.now();

  int get totalDurationMs {
    if (events.isEmpty) return 0;
    return events.last.timestampMs;
  }

  ExecutionConfig get executionConfig => ExecutionConfig(
        speed: speed,
        repeatCount: repeatCount,
        hotkey: hotkey,
        backgroundMode: backgroundMode,
        backgroundTargetHwnd: backgroundTargetHwnd,
        backgroundTargetX: backgroundTargetX,
        backgroundTargetY: backgroundTargetY,
        backgroundTargetWindowTitle: backgroundTargetWindowTitle,
        soundEnabled: soundEnabled,
      );

  MacroModel withExecutionConfig(ExecutionConfig config) => copyWith(
        speed: config.speed,
        repeatCount: config.repeatCount,
        hotkey: config.hotkey,
        backgroundMode: config.backgroundMode,
        backgroundTargetHwnd: config.backgroundTargetHwnd,
        backgroundTargetX: config.backgroundTargetX,
        backgroundTargetY: config.backgroundTargetY,
        backgroundTargetWindowTitle: config.backgroundTargetWindowTitle,
        soundEnabled: config.soundEnabled,
      );

  factory MacroModel.fromJson(Map<String, dynamic> json) {
    return MacroModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '未命名宏',
      events: (json['events'] as List<dynamic>?)
              ?.map((e) => MacroEvent.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      repeatCount: json['repeatCount'] ?? 1,
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
      hotkey: json['hotkey'] as String?,
      backgroundMode: json['backgroundMode'] ?? false,
      backgroundTargetHwnd: json['backgroundTargetHwnd'] ?? 0,
      backgroundTargetX: json['backgroundTargetX'] ?? 0,
      backgroundTargetY: json['backgroundTargetY'] ?? 0,
      backgroundTargetWindowTitle: json['backgroundTargetWindowTitle'] ?? '',
      soundEnabled: json['soundEnabled'] ?? true,
      enabled: json['enabled'] ?? true,
      screenWidth: json['screenWidth'] ?? 0,
      screenHeight: json['screenHeight'] ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'events': events.map((e) => e.toJson()).toList(),
        'repeatCount': repeatCount,
        'speed': speed,
        'createdAt': createdAt.toIso8601String(),
        if (hotkey != null) 'hotkey': hotkey,
        'backgroundMode': backgroundMode,
        'backgroundTargetHwnd': backgroundTargetHwnd,
        'backgroundTargetX': backgroundTargetX,
        'backgroundTargetY': backgroundTargetY,
        'backgroundTargetWindowTitle': backgroundTargetWindowTitle,
        if (!soundEnabled) 'soundEnabled': soundEnabled,
        if (!enabled) 'enabled': enabled,
        if (screenWidth > 0) 'screenWidth': screenWidth,
        if (screenHeight > 0) 'screenHeight': screenHeight,
      };

  String toJsonString() => jsonEncode(toJson());

  factory MacroModel.fromJsonString(String jsonStr) {
    return MacroModel.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
  }

  MacroModel copyWith({
    String? name,
    List<MacroEvent>? events,
    int? repeatCount,
    double? speed,
    Object? hotkey = _notProvided,
    bool? backgroundMode,
    int? backgroundTargetHwnd,
    int? backgroundTargetX,
    int? backgroundTargetY,
    String? backgroundTargetWindowTitle,
    bool? soundEnabled,
    bool? enabled,
    int? screenWidth,
    int? screenHeight,
  }) {
    return MacroModel(
      id: id,
      name: name ?? this.name,
      events: events ?? List.from(this.events),
      repeatCount: repeatCount ?? this.repeatCount,
      speed: speed ?? this.speed,
      createdAt: createdAt,
      hotkey: hotkey == _notProvided ? this.hotkey : hotkey as String?,
      backgroundMode: backgroundMode ?? this.backgroundMode,
      backgroundTargetHwnd: backgroundTargetHwnd ?? this.backgroundTargetHwnd,
      backgroundTargetX: backgroundTargetX ?? this.backgroundTargetX,
      backgroundTargetY: backgroundTargetY ?? this.backgroundTargetY,
      backgroundTargetWindowTitle: backgroundTargetWindowTitle ?? this.backgroundTargetWindowTitle,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      enabled: enabled ?? this.enabled,
      screenWidth: screenWidth ?? this.screenWidth,
      screenHeight: screenHeight ?? this.screenHeight,
    );
  }

  static const _notProvided = Object();
}
