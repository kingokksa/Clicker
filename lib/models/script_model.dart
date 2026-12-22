import 'execution_config.dart';

class ScriptCommand {
  final String action;
  final Map<String, dynamic> params;

  const ScriptCommand(this.action, this.params);

  Map<String, dynamic> toJson() => {'action': action, ...params};

  factory ScriptCommand.fromJson(Map<String, dynamic> json) {
    final copy = Map<String, dynamic>.from(json)..remove('action');
    return ScriptCommand(json['action'] as String? ?? 'delay', copy);
  }
}

class ScriptModel {
  final String id;
  String name;
  List<ScriptCommand> commands;
  bool enabled;
  DateTime createdAt;
  ExecutionConfig config;

  ScriptModel({
    required this.id,
    required this.name,
    required this.commands,
    this.enabled = true,
    DateTime? createdAt,
    this.config = ExecutionConfig.defaults,
  }) : createdAt = createdAt ?? DateTime.now();

  double get speed => config.speed;
  int get repeatCount => config.repeatCount;
  String? get hotkey => config.hotkey;
  bool get backgroundMode => config.backgroundMode;
  bool get soundEnabled => config.soundEnabled;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'commands': commands.map((c) => c.toJson()).toList(),
    'enabled': enabled,
    'createdAt': createdAt.toIso8601String(),
    'config': config.toJson(),
  };

  factory ScriptModel.fromJson(Map<String, dynamic> json) {
    final rawConfig = json['config'];
    return ScriptModel(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      commands: (json['commands'] as List<dynamic>?)
          ?.map((c) => ScriptCommand.fromJson(c as Map<String, dynamic>))
          .toList() ?? [],
      enabled: json['enabled'] ?? true,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
      config: rawConfig is Map
          ? ExecutionConfig.fromJson(rawConfig.cast<String, dynamic>())
          : ExecutionConfig.defaults,
    );
  }

  ScriptModel copyWith({
    String? name,
    List<ScriptCommand>? commands,
    bool? enabled,
    ExecutionConfig? config,
  }) {
    return ScriptModel(
      id: id,
      name: name ?? this.name,
      commands: commands ?? List.from(this.commands),
      enabled: enabled ?? this.enabled,
      createdAt: createdAt,
      config: config ?? this.config,
    );
  }
}
