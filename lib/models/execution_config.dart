class ExecutionConfig {
  final double speed;
  final int repeatCount;
  final String? hotkey;
  final bool backgroundMode;
  final int backgroundTargetHwnd;
  final int backgroundTargetX;
  final int backgroundTargetY;
  final String backgroundTargetWindowTitle;
  final bool soundEnabled;

  const ExecutionConfig({
    this.speed = 1.0,
    this.repeatCount = 1,
    this.hotkey,
    this.backgroundMode = false,
    this.backgroundTargetHwnd = 0,
    this.backgroundTargetX = 0,
    this.backgroundTargetY = 0,
    this.backgroundTargetWindowTitle = '',
    this.soundEnabled = true,
  });

  static const ExecutionConfig defaults = ExecutionConfig();

  double get safeSpeed {
    if (speed.isNaN) return 1.0;
    return speed.clamp(0.1, 10.0);
  }

  ExecutionConfig copyWith({
    double? speed,
    int? repeatCount,
    Object? hotkey = _notProvided,
    bool? backgroundMode,
    int? backgroundTargetHwnd,
    int? backgroundTargetX,
    int? backgroundTargetY,
    String? backgroundTargetWindowTitle,
    bool? soundEnabled,
  }) {
    return ExecutionConfig(
      speed: speed ?? this.speed,
      repeatCount: repeatCount ?? this.repeatCount,
      hotkey: hotkey == _notProvided ? this.hotkey : hotkey as String?,
      backgroundMode: backgroundMode ?? this.backgroundMode,
      backgroundTargetHwnd: backgroundTargetHwnd ?? this.backgroundTargetHwnd,
      backgroundTargetX: backgroundTargetX ?? this.backgroundTargetX,
      backgroundTargetY: backgroundTargetY ?? this.backgroundTargetY,
      backgroundTargetWindowTitle:
          backgroundTargetWindowTitle ?? this.backgroundTargetWindowTitle,
      soundEnabled: soundEnabled ?? this.soundEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'speed': speed,
        'repeatCount': repeatCount,
        if (hotkey != null) 'hotkey': hotkey,
        'backgroundMode': backgroundMode,
        'backgroundTargetHwnd': backgroundTargetHwnd,
        'backgroundTargetX': backgroundTargetX,
        'backgroundTargetY': backgroundTargetY,
        'backgroundTargetWindowTitle': backgroundTargetWindowTitle,
        if (!soundEnabled) 'soundEnabled': soundEnabled,
      };

  factory ExecutionConfig.fromJson(Map<String, dynamic> json) => ExecutionConfig(
        speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
        repeatCount: json['repeatCount'] ?? 1,
        hotkey: json['hotkey'] as String?,
        backgroundMode: json['backgroundMode'] ?? false,
        backgroundTargetHwnd: json['backgroundTargetHwnd'] ?? 0,
        backgroundTargetX: json['backgroundTargetX'] ?? 0,
        backgroundTargetY: json['backgroundTargetY'] ?? 0,
        backgroundTargetWindowTitle: json['backgroundTargetWindowTitle'] ?? '',
        soundEnabled: json['soundEnabled'] ?? true,
      );

  static const _notProvided = Object();
}
