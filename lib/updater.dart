import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Derleme numarası; GitHub'daki derleme sırasında yazılır (yerelde 0).
const int kBuild = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);

/// Windows güncelleme kanalı: 'win' (ana sürüm) ya da 'wintest' (deneme).
const String kWinChannel =
    String.fromEnvironment('WIN_CHANNEL', defaultValue: 'win');

const _api =
    'https://api.github.com/repos/PilliPisi/iptv-oynatici/releases/latest';

String? _abi() {
  final v = Platform.version;
  if (v.contains('android_arm64')) return 'arm64-v8a';
  if (v.contains('android_arm')) return 'armeabi-v7a';
  if (v.contains('android_x64')) return 'x86_64';
  return null;
}

/// Yeni sürüm var mı diye bakar; varsa "Güncelle" penceresi gösterir (yalnızca Android).
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  void say(String t) {
    if (manual && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
  }

  if (!Platform.isAndroid && !Platform.isWindows) {
    say('Otomatik güncelleme şimdilik yalnızca Android ve Windows\'ta var.');
    return;
  }
  if (kBuild == 0) {
    say('Bu sürümde güncelleme kontrolü yok.');
    return;
  }
  String why = '';
  try {
    int n = 0;
    String? url;
    final abi = _abi();
    if (Platform.isWindows) {
      try {
        final r = await http
            .get(
                Uri.parse(
                    'https://api.github.com/repos/PilliPisi/iptv-oynatici/releases?per_page=40'),
                headers: {'Accept': 'application/vnd.github+json'})
            .timeout(const Duration(seconds: 25));
        if (r.statusCode == 200) {
          for (final rel in (jsonDecode(r.body) as List)) {
            final tag = (rel['tag_name'] as String? ?? '');
            if (!tag.startsWith('$kWinChannel-')) continue;
            final ver = int.tryParse(tag.substring(kWinChannel.length + 1)) ?? 0;
            if (ver <= n) continue;
            for (final a in (rel['assets'] as List? ?? const [])) {
              if ((a['name'] as String? ?? '').endsWith('.zip')) {
                n = ver;
                url = a['browser_download_url'] as String?;
              }
            }
          }
        } else {
          why = 'api ${r.statusCode}';
        }
      } catch (e) {
        why = 'api ${e.runtimeType}';
      }
    }
    // 1) GitHub API; 2) olmazsa sürüm sayfasının yönlendirmesi (sınırı yok).
    if (!Platform.isWindows) try {
      final r = await http
          .get(Uri.parse(_api),
              headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 25));
      if (r.statusCode == 200) {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        n = int.tryParse((j['tag_name'] as String? ?? '')
                .replaceAll(RegExp(r'\D'), '')) ??
            0;
        for (final a in (j['assets'] as List? ?? const [])) {
          final name = (a['name'] as String? ?? '');
          if (name.endsWith('.apk') && (abi == null || name.contains(abi))) {
            url = a['browser_download_url'] as String?;
            break;
          }
        }
      } else {
        why = 'api ${r.statusCode}';
      }
    } catch (e) {
      why = 'api ${e.runtimeType}';
    }
    if (n == 0 && !Platform.isWindows) {
      final c = http.Client();
      try {
        final req = http.Request('GET',
            Uri.parse('https://github.com/PilliPisi/iptv-oynatici/releases/latest'))
          ..followRedirects = false;
        final res = await c.send(req).timeout(const Duration(seconds: 25));
        final loc = res.headers['location'] ?? '';
        n = int.tryParse(loc.split('/').last.replaceAll(RegExp(r'\D'), '')) ??
            0;
        if (n > 0) {
          url = 'https://github.com/PilliPisi/iptv-oynatici/releases/download/'
              'build-$n/app-${abi ?? 'armeabi-v7a'}-release.apk';
        } else {
          why += ' | sayfa ${res.statusCode}';
        }
      } finally {
        c.close();
      }
    }
    if (n == 0) {
      say('Güncelleme kontrol edilemedi ($why).');
      return;
    }
    if (n <= kBuild) {
      say('Uygulama güncel (sürüm $kBuild).');
      return;
    }
    if (url == null) {
      say('Bu cihaza uygun güncelleme dosyası bulunamadı.');
      return;
    }
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Yeni sürüm hazır'),
        content: const Text('Uygulamayı şimdi güncelleyelim mi?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Sonra')),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Güncelle')),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(url: url!),
    );
  } catch (e) {
    say('Güncelleme kontrol edilemedi (${e.runtimeType}${why.isEmpty ? '' : ' | $why'}).');
  }
}

class _UpdateDialog extends StatefulWidget {
  final String url;
  const _UpdateDialog({required this.url});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  static const _ch = MethodChannel('aybk/install');
  String _text = 'İndiriliyor… %0';
  bool _fail = false;
  bool _done = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  void _set(String t, {bool fail = false, bool done = false}) {
    if (!mounted || _closed) return;
    setState(() {
      _text = t;
      _fail = fail;
      _done = done;
    });
  }

  /// Windows: uygulama kapanır, bir betik yeni dosyaları yerine koyup uygulamayı yeniden açar.
  Future<void> _applyWindows(String zip) async {
    final exe = Platform.resolvedExecutable;
    final dir = File(exe).parent.path;
    String q(String x) => x.replaceAll("'", "''");
    final bat = File('${Directory.systemTemp.path}\\aybk_update.bat');
    await bat.writeAsString('@echo off\r\n'
        'ping 127.0.0.1 -n 4 >nul\r\n'
        'powershell -NoProfile -ExecutionPolicy Bypass -Command '
        '"Expand-Archive -LiteralPath \'${q(zip)}\' -DestinationPath \'${q(dir)}\' -Force"\r\n'
        'start "" "$exe"\r\n');
    _set('Güncelleme kuruluyor. Uygulama kapanıp yeniden açılacak…',
        done: true);
    await Process.start('cmd.exe', ['/c', bat.path],
        mode: ProcessStartMode.detached);
    await Future.delayed(const Duration(milliseconds: 800));
    exit(0);
  }

  Future<void> _run() async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
          '${dir.path}/${Platform.isWindows ? 'aybk-guncelleme.zip' : 'aybk-guncelleme.apk'}');
      if (await file.exists()) await file.delete();
      final client = http.Client();
      try {
        final res = await client.send(http.Request('GET', Uri.parse(widget.url)));
        if (res.statusCode != 200) throw 'http ${res.statusCode}';
        final total = res.contentLength ?? 0;
        var got = 0;
        var lastPct = -1;
        final sink = file.openWrite();
        await for (final chunk in res.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) {
            final pct = got * 100 ~/ total;
            if (pct != lastPct) {
              lastPct = pct;
              _set('İndiriliyor… %$pct');
            }
          }
        }
        await sink.close();
      } finally {
        client.close();
      }
      if (Platform.isWindows) {
        await _applyWindows(file.path);
        return;
      }
      _set('Kurulum hazırlanıyor…');
      final r = await _ch.invokeMethod<String>('install', file.path);
      if (r == 'permission') {
        _set(
            'Önce izin vermen gerek. Açılan ekranda AYBK için "Bu kaynaktan izin ver"i aç, geri dön ve güncelle butonuna tekrar bas.',
            fail: true);
      } else {
        _set('Kurulum penceresi açıldı. Çıkan soruda "Yükle"yi seç.',
            done: true);
      }
    } catch (_) {
      _set('Güncelleme indirilemedi. Biraz sonra tekrar dene.', fail: true);
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Güncelleniyor'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_text),
          if (!_fail && !_done) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
        ],
      ),
      actions: [
        if (_fail || _done)
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('Tamam')),
      ],
    );
  }
}
