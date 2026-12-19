import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// İngilizce (ya da başka dildeki) altyazı satırlarını Türkçeye çevirir.
/// Ücretsiz Google Translate uç noktasını kullanır; aynı satır tekrar gelirse
/// ağa gitmeden önbellekten verir.
class AiTranslator {
  final Map<String, String> _cache = {};
  final Map<String, Future<String>> _inflight = {};
  int failures = 0;

  /// Üst üste çok hata olursa (ağ yok / sınır aşıldı) çeviriyi bırakır.
  bool get broken => failures >= 6;

  Future<String> translate(String text) {
    final t = text.trim();
    if (t.isEmpty) return Future.value('');
    final c = _cache[t];
    if (c != null) return Future.value(c);
    return _inflight.putIfAbsent(t, () async {
      try {
        final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': 'tr',
          'dt': 't',
          'q': t,
        });
        final res = await http.get(uri).timeout(const Duration(seconds: 6));
        if (res.statusCode != 200) throw Exception('çeviri ${res.statusCode}');
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        final sb = StringBuffer();
        for (final seg in (data[0] as List)) {
          if (seg is List && seg.isNotEmpty && seg[0] != null) sb.write(seg[0]);
        }
        final out = sb.toString().trim();
        failures = 0;
        if (out.isNotEmpty) _cache[t] = out;
        return out.isEmpty ? t : out;
      } catch (_) {
        failures++;
        return t;
      } finally {
        _inflight.remove(t);
      }
    });
  }
}

String trackLabel(String? title, String? language, String id) {
  const langs = {
    'tr': 'Türkçe', 'tur': 'Türkçe', 'en': 'İngilizce', 'eng': 'İngilizce',
    'de': 'Almanca', 'ger': 'Almanca', 'deu': 'Almanca', 'fr': 'Fransızca',
    'fre': 'Fransızca', 'fra': 'Fransızca', 'es': 'İspanyolca', 'spa': 'İspanyolca',
    'it': 'İtalyanca', 'ita': 'İtalyanca', 'ru': 'Rusça', 'rus': 'Rusça',
    'ar': 'Arapça', 'ara': 'Arapça', 'ja': 'Japonca', 'jpn': 'Japonca',
    'ko': 'Korece', 'kor': 'Korece',
  };
  final l = language == null ? null : langs[language.toLowerCase()];
  final t = (title ?? '').trim();
  if (l != null && t.isNotEmpty && !t.toLowerCase().contains(l.toLowerCase())) {
    return '$l · $t';
  }
  if (l != null) return l;
  if (t.isNotEmpty) return t;
  if (language != null && language.isNotEmpty) return language;
  return 'Parça $id';
}

bool isEnglishTrack(String? title, String? language) {
  final l = (language ?? '').toLowerCase();
  final t = (title ?? '').toLowerCase();
  return l == 'en' || l == 'eng' || t.contains('english') || t.contains('ingiliz');
}
