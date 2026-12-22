import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../models/clicker_config.dart';

class SoundService {
  SoundService._();

  static void _systemBeep() {
    if (!Platform.isWindows) return;
    final user32 = DynamicLibrary.open('user32.dll');
    final messageBeep =
        user32.lookupFunction<Int32 Function(Int32), int Function(int)>('MessageBeep');
    messageBeep(0);
  }

  static void _playWavFile(String path) {
    if (!Platform.isWindows) return;
    final winmm = DynamicLibrary.open('winmm.dll');
    final playSound = winmm.lookupFunction<
        Int32 Function(Pointer<Utf16> pszSound, IntPtr hmod, Uint32 fdwSound),
        int Function(Pointer<Utf16> pszSound, int hmod, int fdwSound)>('PlaySoundW');
    final pathPtr = path.toNativeUtf16();
    try {
      playSound(pathPtr, 0, 0x00020000 | 0x0001 | 0x0002);
    } finally {
      calloc.free(pathPtr);
    }
  }

  static Future<void> play(SoundConfig config, {required bool isStart}) async {
    final enabled = isStart ? config.startEnabled : config.endEnabled;
    if (!enabled) return;
    final path = isStart ? config.startPath : config.endPath;
    if (path.isEmpty) {
      _systemBeep();
      return;
    }
    try {
      if (await File(path).exists()) {
        _playWavFile(path);
      } else {
        _systemBeep();
      }
    } catch (_) {
      _systemBeep();
    }
  }

  static Future<void> playFor(
    ClickerConfig? config, {
    required bool isStart,
    required bool enabled,
  }) {
    if (!enabled || config == null || !config.soundFeedbackEnabled) {
      return Future.value();
    }
    return play(config.soundFeedbackMacro, isStart: isStart);
  }
}
