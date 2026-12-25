import 'dart:async';
import 'dart:io';

import 'screen_overlay_service.dart';
import 'vision_plugin.dart';
import 'vision_service.dart';

class VisionOverlayService {
  VisionOverlayService._();
  static final VisionOverlayService instance = VisionOverlayService._();

  bool enabled = false;
  Timer? _clearTimer;

  Future<void> showMatches(List<MatchResult> matches, {String label = ''}) async {
    if (!enabled || !Platform.isWindows) return;
    if (!ScreenOverlayService.instance.canShowDetection) return;
    if (matches.isEmpty) return;
    final origin = await VisionService.instance.captureOrigin();
    final boxes = matches
        .map((m) => <String, dynamic>{
              'x': m.x + origin.$1,
              'y': m.y + origin.$2,
              'w': m.width,
              'h': m.height,
              'confidence': m.score,
              'class_id': 0,
              'class_name': label.isEmpty ? 'match' : label,
            })
        .toList();
    await ScreenOverlayService.instance.showDetectionBoxes(boxes);
    _scheduleClear();
  }

  Future<void> showOcrLines(List<OcrLine> lines, {int classId = 1}) async {
    if (!enabled || !Platform.isWindows) return;
    if (!ScreenOverlayService.instance.canShowDetection) return;
    if (lines.isEmpty) return;
    final origin = await VisionService.instance.captureOrigin();
    final boxes = lines
        .where((l) => l.width > 0 && l.height > 0)
        .map((l) => <String, dynamic>{
              'x': l.x + origin.$1,
              'y': l.y + origin.$2,
              'w': l.width,
              'h': l.height,
              'confidence': 1.0,
              'class_id': classId,
              'class_name': l.text,
            })
        .toList();
    if (boxes.isEmpty) return;
    await ScreenOverlayService.instance.showDetectionBoxes(boxes);
    _scheduleClear();
  }

  void _scheduleClear() {
    _clearTimer?.cancel();
    _clearTimer = Timer(const Duration(milliseconds: 1500), () {
      ScreenOverlayService.instance.hideDetectionBoxes();
    });
  }
}
