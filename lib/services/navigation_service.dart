import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'plugin/plugin_api.dart';
import 'exclusion_region_service.dart';
import 'image_import_service.dart';
import 'local_storage.dart';
import 'vision_service.dart';

enum NavigationStatus { idle, following, searching }

class NavigationConfig {
  double hueMin;
  double hueMax;
  int satMin;
  int valMin;
  int minArea;
  int maxArea;
  int minWidth;
  int maxWidth;
  double gain;
  double maxTurn;
  double deadzoneRatio;
  double forwardRatio;
  double regionTopRatio;
  double regionBottomRatio;
  double regionLeftRatio;
  String forwardKey;
  int intervalMs;
  bool stopOnUserInput;
  String? templatePath;
  double templateThreshold;
  int captureX;
  int captureY;
  int captureW;
  int captureH;
  int lostFramesToStop;
  double arriveDistance;
  int ocrIntervalMs;
  int questX;
  int questY;
  int questW;
  int questH;
  int minimapX;
  int minimapY;
  int minimapW;
  int minimapH;
  double minimapGain;
  int minimapMinArea;
  double searchSweep;
  int searchTimeoutMs;
  bool avoidEnabled;
  double stuckThreshold;
  int stuckFrames;
  int detourMs;
  int avoidMaxRetries;
  double pidKi;
  double pidKd;
  String detourJumpKey;
  String detourBackKey;
  String deathKeywords;
  int sigIntervalMs;

  NavigationConfig({
    this.hueMin = 35,
    this.hueMax = 62,
    this.satMin = 110,
    this.valMin = 150,
    this.minArea = 12,
    this.maxArea = 40000,
    this.minWidth = 3,
    this.maxWidth = 400,
    this.gain = 0.6,
    this.maxTurn = 300,
    this.deadzoneRatio = 0.03,
    this.forwardRatio = 0.35,
    this.regionTopRatio = 0.10,
    this.regionBottomRatio = 0.75,
    this.regionLeftRatio = 0.15,
    this.forwardKey = 'w',
    this.intervalMs = 100,
    this.stopOnUserInput = true,
    this.templatePath,
    this.templateThreshold = 0.75,
    this.captureX = 0,
    this.captureY = 0,
    this.captureW = 0,
    this.captureH = 0,
    this.lostFramesToStop = 40,
    this.arriveDistance = 0,
    this.ocrIntervalMs = 500,
    this.questX = 0,
    this.questY = 0,
    this.questW = 0,
    this.questH = 0,
    this.minimapX = 52,
    this.minimapY = 25,
    this.minimapW = 200,
    this.minimapH = 200,
    this.minimapGain = 0.5,
    this.minimapMinArea = 30,
    this.searchSweep = 4000,
    this.searchTimeoutMs = 15000,
    this.avoidEnabled = true,
    this.stuckThreshold = 6,
    this.stuckFrames = 5,
    this.detourMs = 600,
    this.avoidMaxRetries = 4,
    this.pidKi = 0,
    this.pidKd = 0,
    this.detourJumpKey = '',
    this.detourBackKey = '',
    this.deathKeywords = '',
    this.sigIntervalMs = 200,
  });

  Map<String, dynamic> toJson() => {
        'hueMin': hueMin,
        'hueMax': hueMax,
        'satMin': satMin,
        'valMin': valMin,
        'minArea': minArea,
        'maxArea': maxArea,
        'minWidth': minWidth,
        'maxWidth': maxWidth,
        'gain': gain,
        'maxTurn': maxTurn,
        'deadzoneRatio': deadzoneRatio,
        'forwardRatio': forwardRatio,
        'regionTopRatio': regionTopRatio,
        'regionBottomRatio': regionBottomRatio,
        'regionLeftRatio': regionLeftRatio,
        'forwardKey': forwardKey,
        'intervalMs': intervalMs,
        'stopOnUserInput': stopOnUserInput,
        'templatePath': templatePath,
        'templateThreshold': templateThreshold,
        'captureX': captureX,
        'captureY': captureY,
        'captureW': captureW,
        'captureH': captureH,
        'lostFramesToStop': lostFramesToStop,
        'arriveDistance': arriveDistance,
        'ocrIntervalMs': ocrIntervalMs,
        'questX': questX,
        'questY': questY,
        'questW': questW,
        'questH': questH,
        'minimapX': minimapX,
        'minimapY': minimapY,
        'minimapW': minimapW,
        'minimapH': minimapH,
        'minimapGain': minimapGain,
        'minimapMinArea': minimapMinArea,
        'searchSweep': searchSweep,
        'searchTimeoutMs': searchTimeoutMs,
        'avoidEnabled': avoidEnabled,
        'stuckThreshold': stuckThreshold,
        'stuckFrames': stuckFrames,
        'detourMs': detourMs,
        'avoidMaxRetries': avoidMaxRetries,
        'pidKi': pidKi,
        'pidKd': pidKd,
        'detourJumpKey': detourJumpKey,
        'detourBackKey': detourBackKey,
        'deathKeywords': deathKeywords,
        'sigIntervalMs': sigIntervalMs,
      };

  factory NavigationConfig.fromJson(Map<String, dynamic> json) {
    final base = NavigationConfig();
    double num0(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    int int0(Object? v, int fallback) => v is num ? v.toInt() : fallback;
    return NavigationConfig(
      hueMin: num0(json['hueMin'], base.hueMin),
      hueMax: num0(json['hueMax'], base.hueMax),
      satMin: int0(json['satMin'], base.satMin),
      valMin: int0(json['valMin'], base.valMin),
      minArea: int0(json['minArea'], base.minArea),
      maxArea: int0(json['maxArea'], base.maxArea),
      minWidth: int0(json['minWidth'], base.minWidth),
      maxWidth: int0(json['maxWidth'], base.maxWidth),
      gain: num0(json['gain'], base.gain),
      maxTurn: num0(json['maxTurn'], base.maxTurn),
      deadzoneRatio: num0(json['deadzoneRatio'], base.deadzoneRatio),
      forwardRatio: num0(json['forwardRatio'], base.forwardRatio),
      regionTopRatio: num0(json['regionTopRatio'], base.regionTopRatio),
      regionBottomRatio: num0(json['regionBottomRatio'], base.regionBottomRatio),
      regionLeftRatio: num0(json['regionLeftRatio'], base.regionLeftRatio),
      forwardKey: json['forwardKey'] as String? ?? base.forwardKey,
      intervalMs: int0(json['intervalMs'], base.intervalMs),
      stopOnUserInput: json['stopOnUserInput'] as bool? ?? base.stopOnUserInput,
      templatePath: json['templatePath'] as String?,
      templateThreshold: num0(json['templateThreshold'], base.templateThreshold),
      captureX: int0(json['captureX'], base.captureX),
      captureY: int0(json['captureY'], base.captureY),
      captureW: int0(json['captureW'], base.captureW),
      captureH: int0(json['captureH'], base.captureH),
      lostFramesToStop: int0(json['lostFramesToStop'], base.lostFramesToStop),
      arriveDistance: num0(json['arriveDistance'], base.arriveDistance),
      ocrIntervalMs: int0(json['ocrIntervalMs'], base.ocrIntervalMs),
      questX: int0(json['questX'], base.questX),
      questY: int0(json['questY'], base.questY),
      questW: int0(json['questW'], base.questW),
      questH: int0(json['questH'], base.questH),
      minimapX: int0(json['minimapX'], base.minimapX),
      minimapY: int0(json['minimapY'], base.minimapY),
      minimapW: int0(json['minimapW'], base.minimapW),
      minimapH: int0(json['minimapH'], base.minimapH),
      minimapGain: num0(json['minimapGain'], base.minimapGain),
      minimapMinArea: int0(json['minimapMinArea'], base.minimapMinArea),
      searchSweep: num0(json['searchSweep'], base.searchSweep),
      searchTimeoutMs: int0(json['searchTimeoutMs'], base.searchTimeoutMs),
      avoidEnabled: json['avoidEnabled'] as bool? ?? base.avoidEnabled,
      stuckThreshold: num0(json['stuckThreshold'], base.stuckThreshold),
      stuckFrames: int0(json['stuckFrames'], base.stuckFrames),
      detourMs: int0(json['detourMs'], base.detourMs),
      avoidMaxRetries: int0(json['avoidMaxRetries'], base.avoidMaxRetries),
      pidKi: num0(json['pidKi'], base.pidKi),
      pidKd: num0(json['pidKd'], base.pidKd),
      detourJumpKey: json['detourJumpKey'] as String? ?? base.detourJumpKey,
      detourBackKey: json['detourBackKey'] as String? ?? base.detourBackKey,
      deathKeywords: json['deathKeywords'] as String? ?? base.deathKeywords,
      sigIntervalMs: int0(json['sigIntervalMs'], base.sigIntervalMs),
    );
  }
}

class NavigationService {
  NavigationService(this._input);

  static const _configKey = 'navigation_config';
  static const _profilesKey = 'navigation_profiles';
  static const _activeProfileKey = 'navigation_profile_active';

  final PluginHostServices _input;
  final VisionService _vision = VisionService.instance;

  NavigationConfig config = NavigationConfig();

  Timer? _timer;
  bool _busy = false;
  bool _forwardDown = false;
  bool _ocrBusy = false;
  double? _bestDistance;
  DateTime? _guardUntil;
  TemplateData? _template;
  NavigationStatus _status = NavigationStatus.idle;
  String _message = '';
  int _originX = 0;
  int _originY = 0;
  int _viewW = 0;
  int _viewH = 0;
  int _lostFrames = 0;
  int _searchDir = 1;
  double _searchAccum = 0;
  DateTime? _searchStart;
  DateTime? _lastOcr;
  double? _lastDistance;
  String _debug = '';
  Uint8List? _lastSig;
  DateTime? _lastSigAt;
  int _stuckCount = 0;
  int _progressFrames = 0;
  double _lastTargetDx = 0;
  DateTime? _detourUntil;
  String _detourKey = 'a';
  int _detourTries = 0;
  bool _detourBackDown = false;
  double _integral = 0;
  double _prevError = 0;
  int _lastTurnAtMs = 0;
  final Map<String, Map<String, dynamic>> _profiles = {};
  String? _activeProfile;
  final int _scanStep = 60;

  void Function(NavigationStatus status, String message)? onChanged;

  bool get isRunning => _timer != null;
  NavigationStatus get status => _status;
  String get message => _message;
  bool get forwardDown => _forwardDown;
  double? get lastDistance => _lastDistance;
  String get debugInfo => _debug;

  List<String> get profileNames {
    final names = _profiles.keys.toList();
    names.sort();
    return names;
  }

  String? get activeProfile => _activeProfile;

  Future<void> loadConfig() async {
    final raw = LocalStorage.instance.getString(_configKey);
    if (raw != null) {
      try {
        config = NavigationConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    final rawProfiles = LocalStorage.instance.getString(_profilesKey);
    if (rawProfiles != null) {
      try {
        final decoded = jsonDecode(rawProfiles) as Map<String, dynamic>;
        _profiles.clear();
        decoded.forEach((key, value) {
          if (value is Map) _profiles[key] = value.cast<String, dynamic>();
        });
      } catch (_) {}
    }
    _activeProfile = LocalStorage.instance.getString(_activeProfileKey);
  }

  Future<void> saveConfig() async {
    await LocalStorage.instance.setString(_configKey, jsonEncode(config.toJson()));
    final active = _activeProfile;
    if (active != null && _profiles.containsKey(active)) {
      _profiles[active] = config.toJson();
      await _persistProfiles();
    }
  }

  Future<void> applyProfile(String name) async {
    final stored = _profiles[name];
    if (stored == null) return;
    _activeProfile = name;
    config = NavigationConfig.fromJson(stored);
    await LocalStorage.instance.setString(_configKey, jsonEncode(config.toJson()));
    await _persistProfiles();
    onChanged?.call(_status, _message);
  }

  Future<void> saveProfileAs(String name) async {
    _profiles[name] = config.toJson();
    _activeProfile = name;
    await _persistProfiles();
    onChanged?.call(_status, _message);
  }

  Future<void> deleteProfile(String name) async {
    if (_profiles.remove(name) == null) return;
    if (_activeProfile == name) {
      _activeProfile = null;
      await LocalStorage.instance.remove(_activeProfileKey);
    }
    await _persistProfiles();
    onChanged?.call(_status, _message);
  }

  Future<void> _persistProfiles() async {
    await LocalStorage.instance.setString(_profilesKey, jsonEncode(_profiles));
    final active = _activeProfile;
    if (active != null) {
      await LocalStorage.instance.setString(_activeProfileKey, active);
    }
  }

  Future<void> start() async {
    if (isRunning) return;
    final size = await _vision.getScreenSize();
    final scale = await _vision.getScreenScale();
    if (size == null || scale <= 0) {
      _setStatus(NavigationStatus.idle, '无法获取屏幕尺寸');
      return;
    }
    final fullW = (size.width / scale).round();
    final fullH = (size.height / scale).round();
    if (fullW <= 0 || fullH <= 0) {
      _setStatus(NavigationStatus.idle, '无法获取屏幕尺寸');
      return;
    }
    if (config.captureW > 0 && config.captureH > 0) {
      _originX = config.captureX.clamp(0, fullW - 1);
      _originY = config.captureY.clamp(0, fullH - 1);
      _viewW = config.captureW.clamp(1, fullW - _originX);
      _viewH = config.captureH.clamp(1, fullH - _originY);
    } else {
      _originX = 0;
      _originY = 0;
      _viewW = fullW;
      _viewH = fullH;
    }
    final tplPath = config.templatePath;
    if (tplPath != null && tplPath.isNotEmpty) {
      _template = await ImageImportService.instance.fromPath(tplPath);
    } else {
      _template = null;
    }
    _lostFrames = 0;
    _lastOcr = null;
    _bestDistance = null;
    _lastDistance = null;
    _lastSig = null;
    _lastSigAt = null;
    _stuckCount = 0;
    _progressFrames = 0;
    _lastTargetDx = 0;
    _detourUntil = null;
    _detourTries = 0;
    _detourBackDown = false;
    _integral = 0;
    _prevError = 0;
    _lastTurnAtMs = 0;
    _resetSearch();
    _timer = Timer.periodic(
      Duration(milliseconds: config.intervalMs.clamp(30, 2000)),
      (_) => _tick(),
    );
    // 热键自身的按下/抬起会走用户输入上报，加宽限期避免刚启动就被自己的按键停掉
    _guardUntil = DateTime.now().add(const Duration(milliseconds: 700));
    _setStatus(NavigationStatus.searching, '搜索目标');
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _releaseForward();
    if (_detourUntil != null) {
      _detourUntil = null;
      await _input.keyUp(_detourKey);
    }
    if (_detourBackDown) {
      _detourBackDown = false;
      await _input.keyUp(config.detourBackKey);
    }
    _stuckCount = 0;
    _progressFrames = 0;
    _lastSig = null;
    _guardUntil = DateTime.now().add(const Duration(milliseconds: 700));
    _setStatus(NavigationStatus.idle, '已停止');
  }

  void handleUserInput() {
    if (!isRunning || !config.stopOnUserInput) return;
    if (_isGuarded) return;
    unawaited(stop());
  }

  bool get _isGuarded {
    final until = _guardUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  Future<void> toggle() async {
    if (_isGuarded) return;
    if (isRunning) {
      await stop();
    } else {
      await start();
    }
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      await _step();
    } catch (e) {
      _setStatus(_status, '跟随异常: $e');
    } finally {
      _busy = false;
    }
  }

  bool get _minimapEnabled => config.minimapW > 0 && config.minimapH > 0;

  Future<void> _step() async {
    _maybeCheckArrive();
    await _maybeDetour();
    if (!isRunning) return;

    final regionLeft = (_viewW * config.regionLeftRatio).round();
    final regionTop = (_viewH * config.regionTopRatio).round();
    final regionBottom = (_viewH * config.regionBottomRatio).round();
    final regionX = _originX + regionLeft;
    final regionY = _originY + regionTop;
    final regionW = _viewW - regionLeft;
    final regionH = regionBottom - regionTop;
    if (regionW <= 0 || regionH <= 0) return;

    final clusters = await _vision.findColorClusters(
      regionX: regionX,
      regionY: regionY,
      regionW: regionW,
      regionH: regionH,
      hueMin: config.hueMin,
      hueMax: config.hueMax,
      satMin: config.satMin,
      valMin: config.valMin,
      minArea: config.minArea,
      maxArea: config.maxArea,
      minWidth: config.minWidth,
      maxWidth: config.maxWidth,
      maxResults: 8,
    );

    final shaped = clusters
        .where((c) =>
            c.height > 0 &&
            c.area >= 25 &&
            c.width / c.height >= 0.5 &&
            c.width / c.height <= 2.0)
        .toList();
    final pool = shaped.isEmpty ? clusters : shaped;

    final centerX = _originX + _viewW / 2;
    ColorCluster? target;
    var bestDist = double.infinity;
    for (final c in pool) {
      final d = (c.cx - centerX).abs();
      if (d < bestDist) {
        bestDist = d;
        target = c;
      }
    }

    var targetCx = target?.cx;
    targetCx ??= await _findByTemplate(regionX, regionY, regionW, regionH);

    if (targetCx == null) {
      await _handleTargetLost();
      return;
    }

    _lostFrames = 0;
    _resetSearch();

    final dx = targetCx - centerX;
    _lastTargetDx = dx;
    var turn = 0.0;
    if (dx.abs() > _viewW * config.deadzoneRatio) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final dt = _lastTurnAtMs == 0
          ? 100
          : (nowMs - _lastTurnAtMs).clamp(20, 1000);
      _lastTurnAtMs = nowMs;
      _integral = (_integral + dx * dt / 1000).clamp(-_viewW * 10, _viewW * 10);
      final derivative = (dx - _prevError) * 1000 / dt;
      _prevError = dx;
      final rawTurn = dx * config.gain +
          config.pidKi * _integral +
          config.pidKd * derivative;
      turn = rawTurn.clamp(-config.maxTurn, config.maxTurn);
      await _input.moveCursorBy(turn.round(), 0);
    } else {
      _prevError = dx;
    }
    final tops = pool.take(3).map((c) => '${c.cx.round()}:${c.area}').join(' · ');
    final dist = _lastDistance == null ? '--' : _lastDistance!.toStringAsFixed(1);
    _debug =
        '${clusters.length} 簇 → ${pool.length} 命中 · $tops · 偏差 ${dx.round()} · 转向 ${turn.round()} · 距离 ${dist}m';

    final overshoot = _bestDistance != null &&
        _lastDistance != null &&
        _lastDistance! > _bestDistance! + 1.5;
    if (_detourUntil == null &&
        dx.abs() < _viewW * config.forwardRatio &&
        !overshoot) {
      await _ensureForward();
      _setStatus(NavigationStatus.following, '跟随中');
    } else {
      await _releaseForward();
      _setStatus(NavigationStatus.searching,
          _detourUntil != null ? '绕行障碍' : (overshoot ? '已越过目标' : '转向目标'));
    }
  }

  Future<void> _maybeDetour() async {
    if (!config.avoidEnabled) {
      if (_detourUntil != null) {
        _detourUntil = null;
        await _input.keyUp(_detourKey);
        if (_detourBackDown) {
          _detourBackDown = false;
          await _input.keyUp(config.detourBackKey);
        }
      }
      _stuckCount = 0;
      _lastSig = null;
      return;
    }
    final now = DateTime.now();
    final until = _detourUntil;
    if (until != null) {
      if (now.isBefore(until)) return;
      _detourUntil = null;
      _stuckCount = 0;
      _progressFrames = 0;
      _lastSig = null;
      _lastSigAt = null;
      await _input.keyUp(_detourKey);
      if (_detourBackDown) {
        _detourBackDown = false;
        await _input.keyUp(config.detourBackKey);
      }
      return;
    }
    if (!_forwardDown) {
      _lastSig = null;
      _stuckCount = 0;
      _progressFrames = 0;
      return;
    }
    final lastAt = _lastSigAt;
    if (lastAt != null &&
        now.difference(lastAt).inMilliseconds < config.sigIntervalMs) {
      return;
    }
    _lastSigAt = now;
    final x = _originX + (_viewW * 0.30).round();
    final y = _originY + (_viewH * 0.45).round();
    final w = (_viewW * 0.40).round().clamp(20, 1200).toInt();
    final h = (_viewH * 0.35).round().clamp(20, 900).toInt();
    final sig = await _vision.frameSignature(
      x: x,
      y: y,
      w: w,
      h: h,
      cols: 16,
      rows: 12,
    );
    if (sig == null) return;
    final prev = _lastSig;
    _lastSig = sig;
    if (prev == null || prev.length != sig.length) return;
    final ex = ExclusionRegionService.instance;
    var originX = 0;
    var originY = 0;
    if (ex.hasEnabled) {
      final origin = await _vision.captureOrigin();
      originX = origin.$1;
      originY = origin.$2;
    }
    var sum = 0;
    var count = 0;
    for (var r = 0; r < 12; r++) {
      for (var c = 0; c < 16; c++) {
        final i = r * 16 + c;
        if (i >= sig.length || i >= prev.length) continue;
        if (ex.hasEnabled) {
          final sx = originX + x + ((c + 0.5) * w / 16).round();
          final sy = originY + y + ((r + 0.5) * h / 12).round();
          if (ex.containsScreenPoint(sx, sy)) continue;
        }
        sum += (sig[i] - prev[i]).abs();
        count++;
      }
    }
    if (count == 0) return;
    final diff = sum / count;
    if (diff >= config.stuckThreshold) {
      _stuckCount = 0;
      _progressFrames++;
      if (_progressFrames >= 2) _detourTries = 0;
      return;
    }
    _progressFrames = 0;
    _stuckCount++;
    if (_stuckCount < config.stuckFrames) return;
    if (config.avoidMaxRetries > 0 && _detourTries >= config.avoidMaxRetries) {
      _stuckCount = 0;
      await _releaseForward();
      await stop();
      _setStatus(NavigationStatus.idle, '避障失败');
      return;
    }
    final attempt = _detourTries;
    final preferLeft = _lastTargetDx < 0;
    final preferRight = _lastTargetDx > 0;
    final first = preferLeft ? 'a' : (preferRight ? 'd' : 'a');
    _detourKey = attempt.isEven ? first : (first == 'a' ? 'd' : 'a');
    _detourTries++;
    final factor = 1.0 + (attempt ~/ 2) * 0.5;
    final durationMs = (config.detourMs * factor).round().clamp(200, 3000);
    _detourUntil = now.add(Duration(milliseconds: durationMs));
    _stuckCount = 0;
    _progressFrames = 0;
    _lastSig = null;
    _lastSigAt = null;
    await _releaseForward();
    await _input.keyDown(_detourKey);
    if (config.detourJumpKey.isNotEmpty) {
      await _input.keyDown(config.detourJumpKey);
      await _input.keyUp(config.detourJumpKey);
    }
    if (config.detourBackKey.isNotEmpty) {
      _detourBackDown = true;
      await _input.keyDown(config.detourBackKey);
    }
  }

  Future<void> _handleTargetLost() async {
    _debug = '无目标';
    if (_detourUntil != null) {
      _detourUntil = null;
      await _input.keyUp(_detourKey);
    }
    if (_detourBackDown) {
      _detourBackDown = false;
      await _input.keyUp(config.detourBackKey);
    }
    _detourTries = 0;
    _progressFrames = 0;
    final onMinimap = _minimapEnabled ? await _findMinimapTarget() : null;
    if (onMinimap != null) {
      _lostFrames = 0;
      _resetSearch();
      final centerX = config.minimapX + config.minimapW / 2;
      final dx = onMinimap.cx - centerX;
      _lastTargetDx = dx;
      if (dx.abs() > config.minimapW * config.deadzoneRatio) {
        final turn =
            (dx * config.minimapGain).clamp(-config.maxTurn, config.maxTurn);
        await _input.moveCursorBy(turn.round(), 0);
      }
      await _ensureForward();
      _setStatus(NavigationStatus.following, '小地图跟随');
      return;
    }
    _lostFrames++;
    if (config.lostFramesToStop > 0 && _lostFrames >= config.lostFramesToStop) {
      await _releaseForward();
      await stop();
      _setStatus(NavigationStatus.idle, '目标丢失');
      return;
    }

    _searchStart ??= DateTime.now();
    if (DateTime.now().difference(_searchStart!).inMilliseconds > config.searchTimeoutMs) {
      await _releaseForward();
      await stop();
      _setStatus(NavigationStatus.idle, '目标丢失');
      return;
    }

    await _releaseForward();
    await _input.moveCursorBy(_scanStep * _searchDir, 0);
    _searchAccum += _scanStep * _searchDir;
    if (config.searchSweep > 0 && _searchAccum.abs() >= config.searchSweep) {
      _searchDir = -_searchDir;
      _searchAccum = 0;
    }
    _setStatus(NavigationStatus.searching, '旋转搜索');
  }

  Future<ColorCluster?> _findMinimapTarget() async {
    final clusters = await _vision.findColorClusters(
      regionX: config.minimapX,
      regionY: config.minimapY,
      regionW: config.minimapW,
      regionH: config.minimapH,
      hueMin: config.hueMin,
      hueMax: config.hueMax,
      satMin: config.satMin,
      valMin: config.valMin,
      minArea: config.minimapMinArea,
      maxArea: 4000,
      minWidth: 2,
      maxWidth: 120,
      maxResults: 8,
    );
    if (clusters.isEmpty) return null;
    var best = clusters.first;
    for (final c in clusters) {
      if (c.area > best.area) best = c;
    }
    return best;
  }

  void _maybeCheckArrive() {
    if (config.arriveDistance <= 0 || _ocrBusy) return;
    final now = DateTime.now();
    final last = _lastOcr;
    if (last != null && now.difference(last).inMilliseconds < config.ocrIntervalMs) return;
    _lastOcr = now;
    _ocrBusy = true;
    unawaited(_readDistance().then((distance) {
      _ocrBusy = false;
      if (distance == null) return;
      _lastDistance = distance;
      if (_bestDistance == null || distance < _bestDistance!) _bestDistance = distance;
      if (distance <= config.arriveDistance) unawaited(_arrive());
    }).catchError((Object _) {
      _ocrBusy = false;
    }));
  }

  Future<void> _arrive() async {
    await _releaseForward();
    await stop();
    _setStatus(NavigationStatus.idle, '已到达');
  }

  Future<double?> _readDistance() async {
    final int x;
    final int y;
    final int w;
    final int h;
    if (config.questW > 0 && config.questH > 0) {
      x = config.questX;
      y = config.questY;
      w = config.questW;
      h = config.questH;
    } else {
      x = _originX + (_viewW * 0.030).round();
      y = _originY + (_viewH * 0.300).round();
      w = (_viewW * 0.090).round().clamp(20, 600);
      h = (_viewH * 0.050).round().clamp(12, 200);
    }
    final result = await _vision.ocrRegion(x: x, y: y, w: w, h: h);
    final rawText = result?.text ?? '';
    if (config.deathKeywords.trim().isNotEmpty && rawText.isNotEmpty) {
      for (final kw in config.deathKeywords.split(RegExp(r'[,，]'))) {
        final k = kw.trim();
        if (k.isEmpty) continue;
        if (rawText.contains(k)) {
          await stop();
          _setStatus(NavigationStatus.idle, '检测到异常：$k');
          return null;
        }
      }
    }
    final text = rawText.toLowerCase();
    if (text.isEmpty) return null;
    final match = RegExp(r'(\d+(?:[.,]\d+)?)\s*(km|m)\b').firstMatch(text);
    if (match == null) return null;
    var value = double.tryParse(match.group(1)!.replaceAll(',', '.'));
    if (value == null) return null;
    if (match.group(2) == 'km') value *= 1000;
    return value;
  }

  Future<double?> _findByTemplate(int regionX, int regionY, int regionW, int regionH) async {
    final tpl = _template;
    if (tpl == null) return null;
    final match = await _vision.findImage(
      regionX: regionX,
      regionY: regionY,
      regionW: regionW,
      regionH: regionH,
      template: tpl,
      threshold: config.templateThreshold,
    );
    return match?.centerX.toDouble();
  }

  void _resetSearch() {
    _searchDir = 1;
    _searchAccum = 0;
    _searchStart = null;
  }

  Future<void> _ensureForward() async {
    if (_forwardDown) return;
    _forwardDown = true;
    await _input.keyDown(config.forwardKey);
  }

  Future<void> _releaseForward() async {
    if (!_forwardDown) return;
    _forwardDown = false;
    await _input.keyUp(config.forwardKey);
  }

  void _setStatus(NavigationStatus status, String message) {
    _status = status;
    _message = message;
    onChanged?.call(status, message);
  }

  Future<void> dispose() async {
    await stop();
  }
}
