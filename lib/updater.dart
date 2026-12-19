import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';

/// Derleme numarası; GitHub'daki derleme sırasında yazılır (yerelde 0).
const int kBuild = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);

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

  if (!Platform.isAndroid) {
    say('Otomatik güncelleme şimdilik yalnızca Android\'de var.');
    return;
  }
  if (kBuild == 0) {
    say('Bu sürümde güncelleme kontrolü yok.');
    return;
  }
  try {
    final r = await http
        .get(Uri.parse(_api),
            headers: {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) {
      say('Güncelleme kontrol edilemedi.');
      return;
    }
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final n = int.tryParse(
            (j['tag_name'] as String? ?? '').replaceAll(RegExp(r'\D'), '')) ??
        0;
    if (n <= kBuild) {
      say('Uygulama güncel.');
      return;
    }
    final abi = _abi();
    String? url;
    for (final a in (j['assets'] as List? ?? const [])) {
      final name = (a['name'] as String? ?? '');
      if (name.endsWith('.apk') && (abi == null || name.contains(abi))) {
        url = a['browser_download_url'] as String?;
        break;
      }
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
  } catch (_) {
    say('Güncelleme kontrol edilemedi.');
  }
}

class _UpdateDialog extends StatefulWidget {
  final String url;
  const _UpdateDialog({required this.url});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  String _text = 'İndiriliyor… %0';
  bool _fail = false;
  bool _done = false;
  StreamSubscription<OtaEvent>? _sub;

  @override
  void initState() {
    super.initState();
    try {
      _sub = OtaUpdate()
          .execute(widget.url, destinationFilename: 'aybk-guncelleme.apk')
          .listen((e) {
        if (!mounted) return;
        final s = e.status.toString();
        setState(() {
          if (s.contains('DOWNLOADING')) {
            _text = 'İndiriliyor… %${e.value ?? 0}';
          } else if (s.contains('INSTALLING')) {
            _text = 'Kurulum penceresi açılıyor. Çıkan soruda "Kur"u seç.';
            _done = true;
          } else if (s.contains('PERMISSION_NOT_GRANTED')) {
            _text =
                'Kurulum izni verilmedi. Ayarlar > Güvenlik ve kısıtlamalar > Bilinmeyen kaynaklar bölümünden AYBK için izin verip tekrar dene.';
            _fail = true;
          } else if (s.contains('ERROR')) {
            _text = 'Güncelleme indirilemedi. Biraz sonra tekrar dene.';
            _fail = true;
          }
        });
      }, onError: (_) {
        if (mounted) {
          setState(() {
            _text = 'Güncelleme indirilemedi. Biraz sonra tekrar dene.';
            _fail = true;
          });
        }
      });
    } catch (_) {
      _text = 'Güncelleme başlatılamadı.';
      _fail = true;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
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
