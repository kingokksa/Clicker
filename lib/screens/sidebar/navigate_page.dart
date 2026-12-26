import 'package:file_picker/file_picker.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/hotkey_config.dart';
import '../../services/app_state.dart';
import '../../services/image_import_service.dart';
import '../../services/navigation_service.dart';
import '../../services/plugins/navigate_plugin.dart';
import '../../services/screen_monitor_service.dart';
import '../../services/vision_service.dart';
import '../../widgets/debounced_double_box.dart';
import '../../widgets/debounced_text_box.dart';
import '../../widgets/exclusion_region_panel.dart';

class NavigatePage extends StatelessWidget {
  const NavigatePage({super.key});

  @override
  Widget build(BuildContext context) {
    final plugin = NavigatePlugin.instance;
    if (plugin == null) {
      return ScaffoldPage.scrollable(children: const []);
    }
    return ValueListenableBuilder<int>(
      valueListenable: plugin.tick,
      builder: (context, _, __) => _buildPage(context, plugin),
    );
  }

  Widget _buildPage(BuildContext context, NavigatePlugin plugin) {
    final nav = plugin.service;
    final cfg = nav.config;
    final subColor = FluentTheme.of(context).resources.textFillColorSecondary;
    final accent = FluentTheme.of(context).accentColor;
    final running = nav.isRunning;

    Future<void> update(void Function(NavigationConfig c) mutate) async {
      mutate(nav.config);
      await nav.saveConfig();
      plugin.tick.value++;
    }

    return ScaffoldPage.scrollable(
      padding: const EdgeInsets.all(20),
      children: [
        Row(children: [
          Icon(FluentIcons.explore_content, size: 20, color: accent),
          const SizedBox(width: 10),
          const Text('自动寻路', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const Spacer(),
          Tooltip(
            message: '录制键鼠操作，停止后到自动化页保存为路线',
            child: Button(
              onPressed: () => context.read<AppState>().startRecording(),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(FluentIcons.record2, size: 14),
                SizedBox(width: 6),
                Text('录制路线'),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Button(
            onPressed: () {
              if (running) {
                nav.stop();
              } else {
                nav.start();
              }
            },
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(running ? FluentIcons.stop : FluentIcons.play, size: 14),
              const SizedBox(width: 6),
              Text(running ? '停止' : '开始'),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            SizedBox(width: 96, child: Text('配置方案', style: TextStyle(fontSize: 13, color: subColor))),
            SizedBox(
              width: 200,
              child: ComboBox<String>(
                value: nav.activeProfile,
                placeholder: const Text('未保存'),
                items: [
                  for (final name in nav.profileNames)
                    ComboBoxItem(value: name, child: Text(name)),
                ],
                onChanged: (v) {
                  if (v != null) {
                    nav.applyProfile(v);
                    plugin.tick.value++;
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Button(onPressed: () => _saveAs(context, plugin), child: const Text('另存为')),
            const SizedBox(width: 6),
            Button(
              onPressed: nav.activeProfile == null
                  ? null
                  : () {
                      nav.deleteProfile(nav.activeProfile!);
                      plugin.tick.value++;
                    },
              child: const Text('删除'),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            SizedBox(width: 96, child: Text('快捷键', style: TextStyle(fontSize: 13, color: subColor))),
            Text(plugin.hotkey, style: const TextStyle(fontSize: 13)),
            const Spacer(),
            Button(onPressed: () => _pickHotkey(context, plugin), child: const Text('设置')),
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(nav.message, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
              '色相 ${cfg.hueMin.round()} ~ ${cfg.hueMax.round()}   间隔 ${cfg.intervalMs}ms   增益 ${cfg.gain.toStringAsFixed(2)}'
              '${nav.lastDistance == null ? '' : '   距离 ${nav.lastDistance!.toStringAsFixed(1)}m'}',
              style: TextStyle(fontSize: 12, color: subColor)),
            if (nav.debugInfo.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(nav.debugInfo, style: TextStyle(fontSize: 12, color: subColor)),
            ],
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            const Text('捕获区域', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(width: 12),
            Text(
              cfg.captureW > 0 ? '${cfg.captureW} x ${cfg.captureH}' : '全屏',
              style: TextStyle(fontSize: 13, color: subColor),
            ),
            const Spacer(),
            Button(onPressed: () => _pickCapture(context, plugin), child: const Text('选择')),
            const SizedBox(width: 6),
            Button(
              onPressed: () => update((c) {
                c.captureX = 0;
                c.captureY = 0;
                c.captureW = 0;
                c.captureH = 0;
              }),
              child: const Text('全屏'),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        const ExclusionRegionCard(),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('目标颜色', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const Spacer(),
              Button(
                onPressed: () => _pickMarker(context, plugin),
                child: const Text('选择标记'),
              ),
            ]),
            const SizedBox(height: 12),
            _numberRow(context, '色相下限', cfg.hueMin, 0, 360, 72,
              (v) => update((c) => c.hueMin = v)),
            _numberRow(context, '色相上限', cfg.hueMax, 0, 360, 72,
              (v) => update((c) => c.hueMax = v)),
            _numberRow(context, '饱和度', cfg.satMin.toDouble(), 0, 255, 51,
              (v) => update((c) => c.satMin = v.round())),
            _numberRow(context, '明度', cfg.valMin.toDouble(), 0, 255, 51,
              (v) => update((c) => c.valMin = v.round())),
            const SizedBox(height: 4),
            Row(children: [
              SizedBox(width: 96, child: Text('模板兜底', style: TextStyle(fontSize: 13, color: subColor))),
              Expanded(
                child: Text(
                  cfg.templatePath == null ? '未设置' : cfg.templatePath!.split(RegExp(r'[\\/]')).last,
                  style: TextStyle(fontSize: 12, color: subColor),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Button(onPressed: () => _pickTemplate(context, plugin), child: const Text('选择')),
              const SizedBox(width: 6),
              Button(
                onPressed: () => update((c) => c.templatePath = null),
                child: const Text('清除'),
              ),
            ]),
            if (cfg.templatePath != null)
              _numberRow(context, '匹配阈值', cfg.templateThreshold, 0.5, 0.99, 49,
                (v) => update((c) => c.templateThreshold = v)),
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('小地图', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              Text(
                cfg.minimapW > 0 ? '${cfg.minimapW} x ${cfg.minimapH}' : '未设置',
                style: TextStyle(fontSize: 13, color: subColor),
              ),
              const Spacer(),
              Button(onPressed: () => _pickMinimap(context, plugin), child: const Text('选择')),
              const SizedBox(width: 6),
              Button(
                onPressed: () => update((c) {
                  c.minimapX = 0;
                  c.minimapY = 0;
                  c.minimapW = 0;
                  c.minimapH = 0;
                }),
                child: const Text('关闭'),
              ),
            ]),
            _numberRow(context, '转向增益', cfg.minimapGain, 0.05, 2.0, 39,
              (v) => update((c) => c.minimapGain = v)),
            _numberRow(context, '最小面积', cfg.minimapMinArea.toDouble(), 5, 200, 39,
              (v) => update((c) => c.minimapMinArea = v.round())),
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('跟随', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            _numberRow(context, '转向增益', cfg.gain, 0.05, 3.0, 59,
              (v) => update((c) => c.gain = v)),
            _numberRow(context, '死区', cfg.deadzoneRatio, 0.0, 0.15, 15,
              (v) => update((c) => c.deadzoneRatio = v)),
            _numberRow(context, '前进视野', cfg.forwardRatio, 0.05, 0.6, 11,
              (v) => update((c) => c.forwardRatio = v)),
            _numberRow(context, '左侧留白', cfg.regionLeftRatio, 0, 0.5, 50,
              (v) => update((c) => c.regionLeftRatio = v)),
            _numberRow(context, '顶部留白', cfg.regionTopRatio, 0, 0.5, 50,
              (v) => update((c) => c.regionTopRatio = v)),
            _numberRow(context, '底部截止', cfg.regionBottomRatio, 0.3, 1.0, 70,
              (v) => update((c) => c.regionBottomRatio = v)),
            const SizedBox(height: 4),
            Row(children: [
              SizedBox(width: 96, child: Text('前进键', style: TextStyle(fontSize: 13, color: subColor))),
              Wrap(spacing: 6, children: [
                for (final key in const ['w', 'a', 's', 'd'])
                  _chip(context, key.toUpperCase(), cfg.forwardKey == key,
                    () => update((c) => c.forwardKey = key)),
              ]),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              SizedBox(width: 96, child: Text('间隔', style: TextStyle(fontSize: 13, color: subColor))),
              SizedBox(
                width: 90,
                child: DebouncedTextBox(
                  value: cfg.intervalMs,
                  min: 30,
                  max: 2000,
                  onChanged: (v) => update((c) => c.intervalMs = v),
                ),
              ),
              const SizedBox(width: 6),
              const Text('ms', style: TextStyle(fontSize: 12)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              SizedBox(width: 96, child: Text('用户输入停止', style: TextStyle(fontSize: 13, color: subColor))),
              ToggleSwitch(
                checked: cfg.stopOnUserInput,
                onChanged: (v) => update((c) => c.stopOnUserInput = v),
              ),
            ]),
            _numberRow(context, '单帧最大旋转', cfg.maxTurn, 20, 800, 78,
              (v) => update((c) => c.maxTurn = v)),
            _numberRow(context, '积分系数', cfg.pidKi, 0, 0.5, 50,
              (v) => update((c) => c.pidKi = v)),
            _numberRow(context, '微分系数', cfg.pidKd, 0, 0.5, 50,
              (v) => update((c) => c.pidKd = v)),
            _numberRow(context, '搜索范围', cfg.searchSweep, 100, 3000, 58,
              (v) => update((c) => c.searchSweep = v)),
            Row(children: [
              SizedBox(width: 96, child: Text('搜索超时', style: TextStyle(fontSize: 13, color: subColor))),
              SizedBox(
                width: 90,
                child: DebouncedTextBox(
                  value: cfg.searchTimeoutMs,
                  min: 1000,
                  max: 120000,
                  onChanged: (v) => update((c) => c.searchTimeoutMs = v),
                ),
              ),
              const SizedBox(width: 6),
              const Text('ms', style: TextStyle(fontSize: 12)),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('避障', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const Spacer(),
              ToggleSwitch(
                checked: cfg.avoidEnabled,
                onChanged: (v) => update((c) => c.avoidEnabled = v),
              ),
            ]),
            const SizedBox(height: 8),
            _numberRow(context, '灵敏度', 31 - cfg.stuckThreshold, 1, 30, 29,
              (v) => update((c) => c.stuckThreshold = 31 - v)),
            _numberRow(context, '判定次数', cfg.stuckFrames.toDouble(), 2, 20, 18,
              (v) => update((c) => c.stuckFrames = v.round())),
            _numberRow(context, '绕行时长', cfg.detourMs.toDouble(), 200, 2000, 18,
              (v) => update((c) => c.detourMs = v.round())),
            Row(children: [
              SizedBox(width: 96, child: Text('最大尝试', style: TextStyle(fontSize: 13, color: subColor))),
              const Spacer(),
              SizedBox(
                width: 90,
                child: DebouncedTextBox(
                  value: cfg.avoidMaxRetries,
                  min: 0,
                  max: 20,
                  onChanged: (v) => update((c) => c.avoidMaxRetries = v),
                ),
              ),
              const SizedBox(width: 6),
              Text(cfg.avoidMaxRetries == 0 ? '不限' : '次', style: const TextStyle(fontSize: 12)),
            ]),
            const SizedBox(height: 4),
            _numberRow(context, '检测间隔', cfg.sigIntervalMs.toDouble(), 50, 1000, 95,
              (v) => update((c) => c.sigIntervalMs = v.round())),
            Row(children: [
              SizedBox(width: 96, child: Text('跳跃键', style: TextStyle(fontSize: 13, color: subColor))),
              Wrap(spacing: 6, children: [
                for (final key in const ['', 'space', 'ctrl'])
                  _chip(context, key.isEmpty ? '关闭' : key.toUpperCase(), cfg.detourJumpKey == key,
                    () => update((c) => c.detourJumpKey = key)),
              ]),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              SizedBox(width: 96, child: Text('后退键', style: TextStyle(fontSize: 13, color: subColor))),
              Wrap(spacing: 6, children: [
                for (final key in const ['', 's', 'x', 'c'])
                  _chip(context, key.isEmpty ? '关闭' : key.toUpperCase(), cfg.detourBackKey == key,
                    () => update((c) => c.detourBackKey = key)),
              ]),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        Card(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('到达判定', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Text('距离 0 关闭', style: TextStyle(fontSize: 12, color: subColor)),
            ]),
            const SizedBox(height: 12),
            _numberRow(context, '到达距离', cfg.arriveDistance, 0, 50, 50,
              (v) => update((c) => c.arriveDistance = v)),
            _numberRow(context, '识别间隔', cfg.ocrIntervalMs.toDouble(), 100, 5000, 49,
              (v) => update((c) => c.ocrIntervalMs = v.round())),
            Row(children: [
              SizedBox(width: 96, child: Text('异常关键词', style: TextStyle(fontSize: 13, color: subColor))),
              _TextSetting(
                value: cfg.deathKeywords,
                onChanged: (v) => update((c) => c.deathKeywords = v),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 96),
              child: Text('识别到这些词时停止，多个用逗号分隔',
                  style: TextStyle(fontSize: 12, color: subColor)),
            ),
            Row(children: [
              SizedBox(width: 96, child: Text('丢失帧数', style: TextStyle(fontSize: 13, color: subColor))),
              SizedBox(
                width: 90,
                child: DebouncedTextBox(
                  value: cfg.lostFramesToStop,
                  min: 0,
                  max: 600,
                  onChanged: (v) => update((c) => c.lostFramesToStop = v),
                ),
              ),
              const SizedBox(width: 8),
              Text('0 关闭', style: TextStyle(fontSize: 12, color: subColor)),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              const Text('任务栏距离', style: TextStyle(fontSize: 13)),
              const SizedBox(width: 12),
              Text(
                cfg.questW > 0 ? '${cfg.questW} x ${cfg.questH}' : '自动',
                style: TextStyle(fontSize: 13, color: subColor),
              ),
              const Spacer(),
              Button(onPressed: () => _pickQuest(context, plugin), child: const Text('选择')),
            ]),
          ]),
        ),
      ],
    );
  }

  Widget _numberRow(BuildContext context, String label, double value, double min, double max, int divisions, ValueChanged<double> onChanged) {
    final subColor = FluentTheme.of(context).resources.textFillColorSecondary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        SizedBox(
          width: 96,
          child: Text(label, style: TextStyle(fontSize: 13, color: subColor)),
        ),
        const Spacer(),
        DebouncedDoubleBox(
          value: value.clamp(min, max),
          min: min,
          max: max,
          decimals: max <= 3.0 ? 2 : 0,
          width: 90,
          onChanged: onChanged,
        ),
      ]),
    );
  }

  Widget _chip(BuildContext context, String label, bool selected, VoidCallback onTap) {
    final accent = FluentTheme.of(context).accentColor;
    final unselectedBg = FluentTheme.of(context).resources.controlFillColorDefault;
    final unselectedBorder = FluentTheme.of(context).resources.controlStrokeColorDefault;
    final unselectedText = FluentTheme.of(context).resources.textFillColorSecondary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.15) : unselectedBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? accent : unselectedBorder),
          ),
          child: Text(label, style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: selected ? accent : unselectedText,
          )),
        ),
      ),
    );
  }

  Future<void> _saveAs(BuildContext context, NavigatePlugin plugin) async {
    final nav = plugin.service;
    final controller = TextEditingController(text: nav.activeProfile ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => ContentDialog(
        title: const Text('保存方案'),
        content: SizedBox(
          width: 300,
          child: TextBox(controller: controller, placeholder: '方案名'),
        ),
        actions: [
          Button(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              Navigator.pop(ctx, text.isEmpty ? null : text);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name == null) return;
    await nav.saveProfileAs(name);
    plugin.tick.value++;
  }

  Future<void> _pickHotkey(BuildContext context, NavigatePlugin plugin) async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => _HotkeyDialog(initial: plugin.hotkey),
    );
    if (result == null) return;
    await plugin.setHotkey(result);
  }

  Future<void> _pickTemplate(BuildContext context, NavigatePlugin plugin) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ImageImportService.extensions,
    );
    final path = result?.files.single.path;
    if (path == null) return;
    plugin.service.config.templatePath = path;
    await plugin.service.saveConfig();
    plugin.tick.value++;
  }

  Future<(int, int, int, int)?> _selectArea() async {
    final area = await VisionService.instance.pickCaptureArea();
    if (area == null) return null;
    final (x1, y1, x2, y2) = area;
    final x = x1 < x2 ? x1 : x2;
    final y = y1 < y2 ? y1 : y2;
    final w = (x2 - x1).abs();
    final h = (y2 - y1).abs();
    if (w < 2 || h < 2) return null;
    return (x, y, w, h);
  }

  Future<void> _pickCapture(BuildContext context, NavigatePlugin plugin) async {
    final area = await _selectArea();
    if (area == null) return;
    final c = plugin.service.config;
    c.captureX = area.$1;
    c.captureY = area.$2;
    c.captureW = area.$3;
    c.captureH = area.$4;
    await plugin.service.saveConfig();
    plugin.tick.value++;
  }

  Future<void> _pickMinimap(BuildContext context, NavigatePlugin plugin) async {
    final area = await _selectArea();
    if (area == null) return;
    final c = plugin.service.config;
    c.minimapX = area.$1;
    c.minimapY = area.$2;
    c.minimapW = area.$3;
    c.minimapH = area.$4;
    await plugin.service.saveConfig();
    plugin.tick.value++;
  }

  Future<void> _pickQuest(BuildContext context, NavigatePlugin plugin) async {
    final area = await _selectArea();
    if (area == null) return;
    final c = plugin.service.config;
    c.questX = area.$1;
    c.questY = area.$2;
    c.questW = area.$3;
    c.questH = area.$4;
    await plugin.service.saveConfig();
    plugin.tick.value++;
  }

  Future<void> _pickMarker(BuildContext context, NavigatePlugin plugin) async {
    final area = await _selectArea();
    if (area == null) return;
    final (x, y, w, h) = area;
    Color? best;
    var bestSat = -1.0;
    for (var i = 1; i <= 3; i++) {
      for (var j = 1; j <= 3; j++) {
        final c = await ScreenMonitorService().getPixelColor(x + w * i ~/ 4, y + h * j ~/ 4);
        if (c == null) continue;
        final s = _satOf(c);
        if (s > bestSat) {
          bestSat = s;
          best = c;
        }
      }
    }
    if (best == null) return;
    final hue = _hueOf(best);
    final hueMin = (hue - 14).clamp(0, 360).toDouble();
    final hueMax = (hue + 14).clamp(0, 360).toDouble();
    final clusters = await VisionService.instance.findColorClusters(
      regionX: x,
      regionY: y,
      regionW: w,
      regionH: h,
      hueMin: hueMin,
      hueMax: hueMax,
      satMin: 90,
      valMin: 110,
      minArea: 2,
      maxArea: 400000,
      minWidth: 1,
      maxWidth: 4000,
      maxResults: 8,
    );
    var areaValue = w * h;
    var widthValue = w;
    if (clusters.isNotEmpty) {
      var big = clusters.first;
      for (final c in clusters) {
        if (c.area > big.area) big = c;
      }
      areaValue = big.area;
      widthValue = big.width;
    }
    final cfg = plugin.service.config;
    cfg.hueMin = hueMin;
    cfg.hueMax = hueMax;
    cfg.satMin = 90;
    cfg.valMin = 110;
    cfg.minArea = (areaValue * 0.25).round().clamp(2, 200000);
    cfg.maxArea = (areaValue * 8).round().clamp(4, 200000);
    cfg.minWidth = (widthValue * 0.4).round().clamp(1, 4000);
    cfg.maxWidth = (widthValue * 2.5).round().clamp(2, 4000);
    await plugin.service.saveConfig();
    plugin.tick.value++;
  }

  double _satOf(Color c) {
    final r = c.r * 255;
    final g = c.g * 255;
    final b = c.b * 255;
    final maxV = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final minV = r < g ? (r < b ? r : b) : (g < b ? g : b);
    if (maxV == 0) return 0;
    return (maxV - minV) / maxV;
  }

  double _hueOf(Color c) {
    final r = c.r * 255;
    final g = c.g * 255;
    final b = c.b * 255;
    final maxV = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final minV = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final d = maxV - minV;
    if (d == 0) return 0;
    double h;
    if (maxV == r) {
      h = ((g - b) / d) % 6;
    } else if (maxV == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h *= 60;
    if (h < 0) h += 360;
    return h;
  }
}

class _HotkeyDialog extends StatefulWidget {
  const _HotkeyDialog({required this.initial});

  final String initial;

  @override
  State<_HotkeyDialog> createState() => _HotkeyDialogState();
}

class _HotkeyDialogState extends State<_HotkeyDialog> {
  final Set<String> _mods = {};
  String _key = '';

  String get _combo {
    if (_key.isEmpty) return '';
    final ordered = HotkeyConfig.modifiers.where(_mods.contains).toList();
    return HotkeyConfig.buildHotkey(ordered, _key);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final k = event.logicalKey;
    String? mod;
    if (k == LogicalKeyboardKey.altLeft || k == LogicalKeyboardKey.altRight) {
      mod = 'Alt';
    } else if (k == LogicalKeyboardKey.controlLeft || k == LogicalKeyboardKey.controlRight) {
      mod = 'Ctrl';
    } else if (k == LogicalKeyboardKey.shiftLeft || k == LogicalKeyboardKey.shiftRight) {
      mod = 'Shift';
    } else if (k == LogicalKeyboardKey.metaLeft || k == LogicalKeyboardKey.metaRight) {
      mod = 'Win';
    }
    if (mod != null) {
      setState(() => _mods.add(mod!));
      return KeyEventResult.handled;
    }
    final label = _keyName(k);
    if (label != null) setState(() => _key = label);
    return KeyEventResult.handled;
  }

  String? _keyName(LogicalKeyboardKey k) {
    final label = k.keyLabel;
    if (label.length == 1 && RegExp(r'[A-Za-z0-9]').hasMatch(label)) {
      return label.toUpperCase();
    }
    const map = {
      'Arrow Up': 'Up',
      'Arrow Down': 'Down',
      'Arrow Left': 'Left',
      'Arrow Right': 'Right',
      'Page Up': 'PageUp',
      'Page Down': 'PageDown',
    };
    if (map.containsKey(label)) return map[label];
    const named = {
      'Space', 'Enter', 'Tab', 'Escape', 'Backspace', 'Delete', 'Insert', 'Home', 'End',
    };
    if (named.contains(label)) return label;
    if (RegExp(r'^F\d{1,2}$').hasMatch(label)) return label;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final subColor = FluentTheme.of(context).resources.textFillColorSecondary;
    return ContentDialog(
      title: const Text('设置快捷键'),
      content: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: SizedBox(
          width: 280,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 24),
            alignment: Alignment.center,
            child: Text(
              _combo.isEmpty ? (widget.initial.isEmpty ? '按下组合键' : widget.initial) : _combo,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: _combo.isEmpty ? subColor : null,
              ),
            ),
          ),
        ),
      ),
      actions: [
        Button(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _combo.isEmpty ? null : () => Navigator.pop(context, _combo),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _TextSetting extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const _TextSetting({required this.value, required this.onChanged});

  @override
  State<_TextSetting> createState() => _TextSettingState();
}

class _TextSettingState extends State<_TextSetting> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _TextSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _controller.text != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: TextBox(
        controller: _controller,
        onChanged: (v) => widget.onChanged(v.trim()),
      ),
    );
  }
}
