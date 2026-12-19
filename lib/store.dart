import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xtream.dart';

/// İzleme durumu: hiç izlenmedi / yarım bırakıldı / bitti (%90 ve üstü).
enum Watch { none, partial, done }

class Progress {
  final int pos; // milisaniye
  final int dur; // milisaniye
  final int ts; // en son izlenme zamanı
  final Map<String, dynamic> snap;

  const Progress(this.pos, this.dur, this.ts, this.snap);

  Map<String, dynamic> toJson() =>
      {'pos': pos, 'dur': dur, 'ts': ts, 'snap': snap};

  factory Progress.fromJson(Map<String, dynamic> j) => Progress(
        (j['pos'] as num).toInt(),
        (j['dur'] as num).toInt(),
        (j['ts'] as num).toInt(),
        Map<String, dynamic>.from(j['snap'] as Map),
      );
}

/// Giriş bilgisi, favoriler, izleme ilerlemesi ve ses seviyesini saklar.
/// Anahtarlar: 'live:ID', 'movie:ID', 'series:ID', 'episode:ID'.
class Store extends ChangeNotifier {
  final SharedPreferences _p;
  Account? account;
  final Set<String> favs = {};
  final Map<String, Map<String, dynamic>> favSnaps = {};
  final Map<String, Progress> progress = {};
  double volume = 100;
  String tmdbKey = '';
  Set<String> trSub = {};
  Map<String, int> liveHits = {};

  Store._(this._p);

  static Future<Store> load() async {
    final s = Store._(await SharedPreferences.getInstance());
    final raw = s._p.getString('account');
    if (raw != null) {
      try {
        s.account = Account.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    // Eski sürümden gelen kanal favorileri
    for (final v in s._p.getStringList('favorites') ?? <String>[]) {
      final id = int.tryParse(v);
      if (id != null) s.favs.add('live:$id');
    }
    s.favs.addAll(s._p.getStringList('favs2') ?? <String>[]);
    try {
      final sn = s._p.getString('fav_snaps');
      if (sn != null) {
        (jsonDecode(sn) as Map<String, dynamic>).forEach((k, v) {
          s.favSnaps[k] = Map<String, dynamic>.from(v as Map);
        });
      }
      final pr = s._p.getString('progress');
      if (pr != null) {
        (jsonDecode(pr) as Map<String, dynamic>).forEach((k, v) {
          s.progress[k] = Progress.fromJson(Map<String, dynamic>.from(v as Map));
        });
      }
    } catch (_) {}
    s.volume = s._p.getDouble('volume') ?? 100;
    s.tmdbKey = s._p.getString('tmdb_key') ?? '';
    s.trSub = (s._p.getStringList('tr_sub') ?? const <String>[]).toSet();
    try {
      final lh = s._p.getString('live_hits');
      if (lh != null) {
        (jsonDecode(lh) as Map<String, dynamic>)
            .forEach((k, v) => s.liveHits[k] = (v as num).toInt());
      }
    } catch (_) {}
    return s;
  }

  /// Oynatılırken Türkçe altyazı parçası görülen film/diziyi kaydeder.
  Future<void> markTrSub(String key) async {
    if (trSub.add(key)) {
      await _p.setStringList('tr_sub', trSub.toList());
    }
  }

  /// Bir canlı yayın birkaç saniye izlenince sayacı artırır ("Popüler Canlı Yayınlar").
  Future<void> bumpLive(String key) async {
    liveHits[key] = (liveHits[key] ?? 0) + 1;
    await _p.setString('live_hits', jsonEncode(liveHits));
  }

  Future<void> saveTmdbKey(String key) async {
    tmdbKey = key.trim();
    await _p.setString('tmdb_key', tmdbKey);
  }

  Future<void> setAccount(Account? a) async {
    account = a;
    if (a == null) {
      await _p.remove('account');
    } else {
      await _p.setString('account', jsonEncode(a.toJson()));
    }
    notifyListeners();
  }

  bool isFav(String key) => favs.contains(key);

  Future<void> toggleFav(String key, {Map<String, dynamic>? snap}) async {
    if (favs.remove(key)) {
      favSnaps.remove(key);
    } else {
      favs.add(key);
      if (snap != null && key.startsWith('episode:')) favSnaps[key] = snap;
    }
    notifyListeners();
    await _p.setStringList('favs2', favs.toList());
    await _p.setString('fav_snaps', jsonEncode(favSnaps));
  }

  Watch watchOf(String key) {
    final p = progress[key];
    if (p == null || p.dur <= 0) return Watch.none;
    if (p.pos >= p.dur * 0.9) return Watch.done;
    if (p.pos >= 10000) return Watch.partial;
    return Watch.none;
  }

  double fractionOf(String key) {
    final p = progress[key];
    if (p == null || p.dur <= 0) return 0;
    return (p.pos / p.dur).clamp(0.0, 1.0).toDouble();
  }

  /// İlerlemeyi kaydeder. Ekranı yeniden çizdirmez; oynatıcıdan çıkınca liste yenilenir.
  Future<void> saveProgress(
      String key, Duration pos, Duration dur, Map<String, dynamic> snap) async {
    if (dur <= Duration.zero) return;
    progress[key] = Progress(pos.inMilliseconds, dur.inMilliseconds,
        DateTime.now().millisecondsSinceEpoch, snap);
    if (progress.length > 300) {
      final sorted = progress.entries.toList()
        ..sort((a, b) => b.value.ts.compareTo(a.value.ts));
      for (final e in sorted.skip(300)) {
        progress.remove(e.key);
      }
    }
    await _p.setString(
        'progress', jsonEncode(progress.map((k, v) => MapEntry(k, v.toJson()))));
  }

  Future<void> saveVolume(double v) async {
    volume = v;
    await _p.setDouble('volume', v);
  }
}

/// Listeleri cihaza kaydeder; uygulama ikinci açılışta listeleri anında gösterir.
class DiskCache {
  static Future<File> _file(String name) async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}${Platform.pathSeparator}$name.json');
  }

  static Future<String?> read(String name) async {
    try {
      final f = await _file(name);
      if (await f.exists()) return await f.readAsString();
    } catch (_) {}
    return null;
  }

  static Future<void> write(String name, String body) async {
    try {
      await (await _file(name)).writeAsString(body);
    } catch (_) {}
  }
}
