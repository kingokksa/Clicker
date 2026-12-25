
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:window_manager/window_manager.dart';
import 'app_paths.dart';

class UpdateService extends ChangeNotifier {
  static final UpdateService instance = UpdateService._();
  UpdateService._();

  static const _owner = 'kingokksa';
  static const _repo = 'Clicker';
  static const _releasesUrl = 'https://api.github.com/repos/$_owner/$_repo/releases/latest';

  String _currentVersion = '';
  String _latestVersion = '';
  String _downloadUrl = '';
  String _checksumUrl = '';
  String _releaseNotes = '';
  bool _checking = false;
  bool _downloading = false;
  double _downloadProgress = 0;
  String _updateError = '';
  bool _updateAvailable = false;

  String get currentVersion => _currentVersion;
  String get latestVersion => _latestVersion;
  String get releaseNotes => _releaseNotes;
  String get downloadUrl => _downloadUrl;
  bool get checking => _checking;
  bool get downloading => _downloading;
  double get downloadProgress => _downloadProgress;
  String get updateError => _updateError;
  bool get updateAvailable => _updateAvailable;

  void setCurrentVersion(String version) {
    _currentVersion = version.replaceAll('+', '-build-');
  }

  Future<void> checkForUpdates() async {
    if (_checking) return;
    _checking = true;
    _updateError = '';
    notifyListeners();

    try {
      final response = await http.get(
        Uri.parse(_releasesUrl),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        _updateError = '无法连接到更新服务器 (${response.statusCode})';
        _checking = false;
        notifyListeners();
        return;
      }

      final json = jsonDecode(response.body) as Map<String, dynamic>;
      _latestVersion = (json['tag_name'] as String?)?.replaceFirst(RegExp(r'^v'), '') ?? '';
      _releaseNotes = (json['body'] as String?) ?? '';

      final assets = json['assets'] as List<dynamic>? ?? [];
      String? targetUrl;
      if (Platform.isAndroid) {
        final info = await PackageInfo.fromPlatform();
        final lite = info.packageName.endsWith('.lite');
        final flavor = lite ? 'lite' : 'full';
        for (final asset in assets) {
          final name = (asset['name'] as String?)?.toLowerCase() ?? '';
          if (name.endsWith('.apk') &&
              name.contains('android') &&
              name.contains(flavor)) {
            targetUrl = asset['browser_download_url'] as String?;
            break;
          }
        }
        if (targetUrl == null) {
          for (final asset in assets) {
            final name = (asset['name'] as String?)?.toLowerCase() ?? '';
            if (name.endsWith('.apk') && name.contains('android')) {
              targetUrl = asset['browser_download_url'] as String?;
              break;
            }
          }
        }
      } else {
        for (final asset in assets) {
          final name = (asset['name'] as String?)?.toLowerCase() ?? '';
          if (name.endsWith('.zip') &&
              (name.contains('win') || name.contains('windows'))) {
            targetUrl = asset['browser_download_url'] as String?;
            break;
          }
        }
        if (targetUrl == null) {
          for (final asset in assets) {
            final name = (asset['name'] as String?) ?? '';
            if (name.endsWith('.zip')) {
              targetUrl = asset['browser_download_url'] as String?;
              break;
            }
          }
        }
      }
      _downloadUrl = targetUrl ?? '';
      _checksumUrl = '';
      for (final asset in assets) {
        final name = (asset['name'] as String?)?.toLowerCase() ?? '';
        if (name.contains('checksum') || name.contains('sha256')) {
          _checksumUrl = asset['browser_download_url'] as String? ?? '';
          break;
        }
      }

      _updateAvailable = _latestVersion.isNotEmpty &&
          _compareVersions(_latestVersion, _currentVersion) > 0;

      if (_downloadUrl.isEmpty && _updateAvailable) {
        _updateError = Platform.isAndroid ? '未找到 Android 更新包' : '未找到 Windows 更新包';
      }
    } catch (e) {
      _updateError = '检查更新失败: $e';
    }

    _checking = false;
    notifyListeners();
  }

  Future<bool> openDownloadPage() async {
    if (_downloadUrl.isEmpty) return false;
    try {
      if (Platform.isAndroid) {
        const channel = MethodChannel('com.clicker.pro/platform');
        await channel.invokeMethod('openUrl', {'url': _downloadUrl});
        return true;
      }
      if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', _downloadUrl]);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> _verifyChecksum(
      String filePath, String downloadUrl, String checksumUrl) async {
    try {
      http.Response? response;
      for (final candidate in _candidateUrls(checksumUrl)) {
        try {
          final res = await http
              .get(Uri.parse(candidate))
              .timeout(const Duration(seconds: 15));
          if (res.statusCode == 200) {
            response = res;
            break;
          }
        } catch (_) {}
      }
      if (response == null || response.statusCode != 200) return false;
      final fileName = Uri.parse(downloadUrl).pathSegments.last;
      String? expected;
      for (final line in const LineSplitter().convert(response.body)) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length < 2) continue;
        final name = parts.last.replaceAll('*', '');
        if (name == fileName) {
          expected = parts.first.toLowerCase();
          break;
        }
      }
      if (expected == null) return false;
      final bytes = await File(filePath).readAsBytes();
      final actual = crypto.sha256.convert(bytes).toString();
      return actual == expected;
    } catch (_) {
      return false;
    }
  }

  List<String> _candidateUrls(String url) {
    const mirrors = [
      'https://ghfast.top/',
      'https://gh-proxy.com/',
      'https://ghproxy.net/',
    ];
    return [
      url,
      for (final m in mirrors) if (url.startsWith('https://github.com/')) '$m$url',
    ];
  }

  Future<bool> _downloadWithFallback(String url, String partPath) async {
    final candidates = _candidateUrls(url);
    final partFile = File(partPath);
    for (final candidate in candidates) {
      try {
        final result = await _downloadOnce(candidate, partFile);
        if (result) return true;
      } catch (_) {}
    }
    return false;
  }

  Future<bool> _downloadOnce(String url, File partFile) async {
    int existing = 0;
    if (await partFile.exists()) {
      existing = await partFile.length();
    }
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      if (existing > 0) {
        request.headers['Range'] = 'bytes=$existing-';
      }
      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 && response.statusCode != 206) {
        _updateError = '下载失败 (${response.statusCode})';
        return false;
      }
      var downloaded = response.statusCode == 206 ? existing : 0;
      final contentLength = response.contentLength ?? 0;
      final total = contentLength > 0 ? downloaded + contentLength : 0;
      final sink = partFile.openWrite(
        mode: response.statusCode == 206 ? FileMode.append : FileMode.write,
      );
      var lastNotify = DateTime.now();
      await for (final chunk in response.stream) {
        sink.add(chunk);
        downloaded += chunk.length;
        if (total > 0) {
          _downloadProgress = downloaded / total;
        }
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds >= 100) {
          lastNotify = now;
          notifyListeners();
        }
      }
      await sink.close();
      return true;
    } finally {
      client.close();
    }
  }

  Future<bool> downloadAndInstall() async {
    if (!Platform.isWindows) return false;
    if (_downloading || _downloadUrl.isEmpty) return false;
    _downloading = true;
    _downloadProgress = 0;
    _updateError = '';
    notifyListeners();

    try {
      final appDir = await AppPaths.getAppDir();
      final tempDir = await AppPaths.getTempDir();
      final zipPath = '$tempDir${Platform.pathSeparator}update.zip';
      final partPath = '$zipPath.part';
      final extractDir = '$tempDir${Platform.pathSeparator}update_extract';

      final ok = await _downloadWithFallback(_downloadUrl, partPath);
      if (!ok) {
        _updateError = _updateError.isEmpty ? '下载失败' : _updateError;
        _downloading = false;
        notifyListeners();
        return false;
      }
      try {
        final partFile = File(partPath);
        if (await partFile.exists()) {
          await partFile.rename(zipPath);
        }
      } catch (_) {}

      if (_checksumUrl.isNotEmpty) {
        final valid = await _verifyChecksum(zipPath, _downloadUrl, _checksumUrl);
        if (!valid) {
          _updateError = '更新包校验失败';
          _downloading = false;
          notifyListeners();
          try {
            await File(zipPath).delete();
          } catch (_) {}
          return false;
        }
      }

      _downloadProgress = 1.0;
      notifyListeners();

      final extractDirObj = Directory(extractDir);
      if (await extractDirObj.exists()) {
        await extractDirObj.delete(recursive: true);
      }
      await extractDirObj.create(recursive: true);

      final bytes = await File(zipPath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final file in archive) {
        final filePath = '$extractDir${Platform.pathSeparator}${file.name}';
        if (file.isFile) {
          await File(filePath).create(recursive: true);
          await File(filePath).writeAsBytes(file.content as List<int>);
        } else {
          await Directory(filePath).create(recursive: true);
        }
      }

      String sourceDir = extractDir;
      final topItems = Directory(extractDir).listSync();
      if (topItems.length == 1 && topItems.first is Directory) {
        sourceDir = topItems.first.path;
      }

      final scriptPath = '$tempDir${Platform.pathSeparator}apply_update.bat';
      final vbsPath = '$tempDir${Platform.pathSeparator}apply_update.vbs';
      final exeName = Platform.resolvedExecutable.split(Platform.pathSeparator).last;
      final exePath = '$appDir\\$exeName';

      final script = '''@echo off
chcp 65001 >nul
set WAITED=0
:waitloop
tasklist /fi "imagename eq $exeName" 2>nul | find "$exeName" >nul
if not errorlevel 1 (
  set /a WAITED+=1
  if %WAITED% GEQ 30 (
    taskkill /f /im "$exeName" >nul 2>&1
    timeout /t 2 /nobreak >nul
    goto copyfiles
  )
  timeout /t 1 /nobreak >nul
  goto waitloop
)

:copyfiles
rd /s /q "$tempDir\\update_backup" 2>nul
xcopy "$appDir\\*" "$tempDir\\update_backup\\" /e /y /q >nul 2>nul
xcopy "$sourceDir\\*" "$appDir\\" /e /y /q >nul 2>nul
if errorlevel 1 (
  xcopy "$tempDir\\update_backup\\*" "$appDir\\" /e /y /q >nul 2>nul
  goto cleanup
)
rd /s /q "$tempDir\\update_backup" 2>nul
:cleanup
rd /s /q "$extractDir" 2>nul
del "$zipPath" 2>nul
del "$vbsPath" 2>nul
start "" /d "$appDir" "$exePath"
(goto) 2>nul & del "%~f0"
''';
      final vbs = 'Set sh = CreateObject("WScript.Shell")\r\n'
          'sh.Run """$scriptPath""", 0, False\r\n';
      final vbsBytes = <int>[0xFF, 0xFE];
      for (final unit in vbs.codeUnits) {
        vbsBytes.add(unit & 0xFF);
        vbsBytes.add((unit >> 8) & 0xFF);
      }
      await File(vbsPath).writeAsBytes(vbsBytes);
      await File(scriptPath).writeAsString(script);

      try {
        await windowManager.close();
      } catch (_) {
      }

      await Future.delayed(const Duration(milliseconds: 500));

      final systemRoot = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      await Process.start(
        '$systemRoot\\System32\\wscript.exe',
        ['//nologo', vbsPath],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );

      exit(0);
    } catch (e) {
      _updateError = '更新失败: $e';
      _downloading = false;
      notifyListeners();
      return false;
    }
  }

  int _compareVersions(String a, String b) {
    final partsA = a.split(RegExp(r'[.\-]')).where((s) => s.isNotEmpty).toList();
    final partsB = b.split(RegExp(r'[.\-]')).where((s) => s.isNotEmpty).toList();
    for (var i = 0; i < partsA.length && i < partsB.length; i++) {
      final numA = int.tryParse(partsA[i]) ?? 0;
      final numB = int.tryParse(partsB[i]) ?? 0;
      if (numA != numB) return numA - numB;
    }
    return partsA.length - partsB.length;
  }
}
