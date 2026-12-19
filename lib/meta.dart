import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'catalog.dart';
import 'perf.dart';
import 'store.dart';
import 'xtream.dart';

String _str(dynamic v) => v == null ? '' : v.toString().trim();

// ---------------------------------------------------------------------------
// Tür adlarını tek bir Türkçe yazımda toplar (Action, Aksiyon -> Aksiyon).
// ---------------------------------------------------------------------------

const _genreMap = <String, String>{
  'action': 'Aksiyon',
  'aksiyon': 'Aksiyon',
  'adventure': 'Macera',
  'macera': 'Macera',
  'animation': 'Animasyon',
  'animasyon': 'Animasyon',
  'comedy': 'Komedi',
  'komedi': 'Komedi',
  'crime': 'Suç',
  'suc': 'Suç',
  'documentary': 'Belgesel',
  'belgesel': 'Belgesel',
  'drama': 'Dram',
  'dram': 'Dram',
  'family': 'Aile',
  'aile': 'Aile',
  'fantasy': 'Fantastik',
  'fantastik': 'Fantastik',
  'fantazi': 'Fantastik',
  'history': 'Tarih',
  'tarih': 'Tarih',
  'horror': 'Korku',
  'korku': 'Korku',
  'music': 'Müzik',
  'musical': 'Müzik',
  'muzik': 'Müzik',
  'mystery': 'Gizem',
  'gizem': 'Gizem',
  'romance': 'Romantik',
  'romantik': 'Romantik',
  'science fiction': 'Bilim Kurgu',
  'sci-fi': 'Bilim Kurgu',
  'scifi': 'Bilim Kurgu',
  'bilim kurgu': 'Bilim Kurgu',
  'bilim-kurgu': 'Bilim Kurgu',
  'thriller': 'Gerilim',
  'gerilim': 'Gerilim',
  'war': 'Savaş',
  'savas': 'Savaş',
  'western': 'Vahşi Batı',
  'vestern': 'Vahşi Batı',
  'vahsi bati': 'Vahşi Batı',
  'tv movie': 'TV Filmi',
  'tv film': 'TV Filmi',
  'tv filmi': 'TV Filmi',
  'kids': 'Çocuk',
  'cocuk': 'Çocuk',
  'cocuklar': 'Çocuk',
  'krimi': 'Suç',
  'komodie': 'Komedi',
  'familie': 'Aile',
  'dokumentarfilm': 'Belgesel',
  'dokumentation': 'Belgesel',
  'doku': 'Belgesel',
  'politik': 'Politik',
  'politics': 'Politik',
  'gerceklik': 'Gerçeklik',
  'reality': 'Gerçeklik',
  'pembe dizi': 'Pembe Dizi',
  'talk': 'Talk Show',
  'anime': 'Anime',
};

final _sciRe = RegExp(
    r'uzay|gezegen|robot|uzayli|galaksi|gelecek|yapay zeka|bilim|space|alien|future|android|distopya|virus|salgin|teknoloji|zaman yolculugu|klon|siber|makine');
final _fantRe = RegExp(
    r'kral|krallik|ejderha|buyu|sovalye|sihir|kilic|lord|dragon|wizard|magic|knight|kingdom|yaratik|tanri|cadi|peri|elf|buyucu|efsane|hanedan|tahta');

/// Tür adlarını Türkçe tek yazıma çevirir. Sunucunun "Bilim Kurgu & Fantazi" gibi
/// birleşik etiketlerinde [context] (başlık + özet) kelimelerine bakarak ikisinden
/// doğru olanı seçer; ayırt edilemezse ikisini de verir.
List<String> canonGenres(String raw, {String context = ''}) {
  final out = <String>[];
  void add(String g) {
    if (!out.contains(g)) out.add(g);
  }

  final ctx = normalizeText(context);
  final cleaned = raw.replaceAll('&amp;', '&');
  for (final tok in cleaned.split(RegExp(r'[,/|;]| ve '))) {
    final t = tok.trim();
    if (t.isEmpty) continue;
    final parts = t.split('&').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final gs = [
      for (final p in parts)
        _genreMap[normalizeText(p)] ?? (p[0].toUpperCase() + p.substring(1)),
    ];
    if (gs.contains('Bilim Kurgu') && gs.contains('Fantastik')) {
      final sci = _sciRe.hasMatch(ctx);
      final fan = _fantRe.hasMatch(ctx);
      if (sci && !fan) {
        add('Bilim Kurgu');
      } else if (fan && !sci) {
        add('Fantastik');
      } else {
        add('Bilim Kurgu');
        add('Fantastik');
      }
      for (final g in gs) {
        if (g != 'Bilim Kurgu' && g != 'Fantastik') add(g);
      }
    } else {
      gs.forEach(add);
    }
  }
  return out;
}

bool isAdultCat(String name) {
  final t = normalizeText(name);
  return t.contains('xxx') || t.contains('adult') || t.contains('+18');
}

/// Film listesinde duran ama aslında dizi bölümü olan kategoriler (TR/DIZI ~ PAZARTESI gibi).
bool isEpisodeCat(String name) {
  final t = normalizeText(name);
  return t.contains('/dizi') || t.contains('/serie') || t.startsWith('dizi');
}

List<String> splitNames(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'[,;|/]'))) {
    final t = part.trim();
    if (t.length > 1 && !out.contains(t)) out.add(t);
    if (out.length >= 20) break;
  }
  return out;
}

/// "Film Adı (2019) TR DUBLAJ" gibi bir addan arama için temiz başlığı çıkarır.
String cleanTitle(String name) {
  var t = name;
  t = t.replaceAll(RegExp(r'[\[\(][^\]\)]*[\]\)]'), ' ');
  t = t.replaceAll(
      RegExp(r'\b(tr|türkçe|turkce)\s*(dublaj|dub|altyazılı|altyazi|sub)\b',
          caseSensitive: false),
      ' ');
  t = t.replaceAll(
      RegExp(r'\b(dublaj|altyazılı|altyazili|altyazi|4k|fhd|hd|uhd)\b',
          caseSensitive: false),
      ' ');
  t = t.replaceAll(RegExp(r'^\s*[A-Za-z]{2}\s*[-:|]\s*'), '');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

// ---------------------------------------------------------------------------
// Bir film ya da dizi hakkında toplanan bilgi
// ---------------------------------------------------------------------------

const kMetaVer = 2;

class Meta {
  final List<String> genres;
  final List<String> cast;
  final int year;
  final double rating;
  final bool imdb; // puan IMDb'den mi geldi
  final String imdbId;
  final int tmdbId;
  final int lvl; // 1: sunucu bilgisi, 2: TMDB ile zenginleştirildi
  final List<String> directors;
  final List<String> studios;
  final List<String> networks;
  final int ver; // veri sürümü; eskiyse yönetmen bilgisi için yeniden taranır
  late final Set<String> castNorm = cast.map(normalizeText).toSet();

  Meta({
    this.genres = const [],
    this.cast = const [],
    this.year = 0,
    this.rating = 0,
    this.imdb = false,
    this.imdbId = '',
    this.tmdbId = 0,
    this.lvl = 1,
    this.directors = const [],
    this.studios = const [],
    this.networks = const [],
    this.ver = kMetaVer,
  });

  Meta withRating(double r, {required bool imdb}) => Meta(
        genres: genres,
        cast: cast,
        year: year,
        rating: r,
        imdb: imdb,
        imdbId: imdbId,
        tmdbId: tmdbId,
        lvl: lvl,
        directors: directors,
        studios: studios,
        networks: networks,
        ver: ver,
      );

  Map<String, dynamic> toJson() => {
        'g': genres,
        'c': cast,
        'y': year,
        'r': rating,
        'im': imdb ? 1 : 0,
        'i': imdbId,
        't': tmdbId,
        'l': lvl,
        'd': directors,
        's': studios,
        'n': networks,
        'v': ver,
      };

  factory Meta.fromJson(Map<String, dynamic> j) => Meta(
        genres: canonGenres((j['g'] as List).map((e) => '$e').join(',')),
        cast: (j['c'] as List).map((e) => '$e').toList(),
        year: (j['y'] as num).toInt(),
        rating: (j['r'] as num).toDouble(),
        imdb: j['im'] == 1,
        imdbId: '${j['i']}',
        tmdbId: (j['t'] as num).toInt(),
        lvl: (j['l'] as num).toInt(),
        directors: ((j['d'] as List?) ?? const []).map((e) => '$e').toList(),
        studios: ((j['s'] as List?) ?? const []).map((e) => '$e').toList(),
        networks: ((j['n'] as List?) ?? const []).map((e) => '$e').toList(),
        ver: (j['v'] as num?)?.toInt() ?? 1,
      );

  factory Meta.fromSeries(Series s) => Meta(
        genres: canonGenres(s.genre, context: '${s.name} ${s.plot}'),
        cast: splitNames(s.cast),
        directors: splitNames(s.director),
        year: s.year,
        rating: s.rating,
        tmdbId: s.tmdbId,
        lvl: 1,
      );
}

class _ProviderInfo {
  final List<String> genres;
  final List<String> cast;
  final List<String> directors;
  final int year;
  final double rating;
  final int tmdbId;
  const _ProviderInfo(this.genres, this.cast, this.directors, this.year,
      this.rating, this.tmdbId);
}

_ProviderInfo? _parseProviderInfo(String body) {
  final data = jsonDecode(body);
  final info = data is Map ? data['info'] : null;
  if (info is! Map) return null;
  final actors = _str(info['actors']).isNotEmpty
      ? _str(info['actors'])
      : _str(info['cast']);
  return _ProviderInfo(
    canonGenres(_str(info['genre']),
        context: '${_str(info['name'])} ${_str(info['plot'] ?? info['description'])}'),
    splitNames(actors),
    splitNames(_str(info['director'])),
    yearFromDate(_str(info['releasedate'] ?? info['releaseDate'] ?? info['year'])),
    double.tryParse(_str(info['rating'])) ?? 0,
    int.tryParse(_str(info['tmdb_id'] ?? info['tmdb'])) ?? 0,
  );
}

/// IMDb'nin açık puan dosyasından istenen kimliklerin puanlarını okur.
/// args[0] dosya yolu, gerisi IMDb kimlikleri (tt1234567).
Map<String, double> parseImdbRatings(List<String> args) {
  final want = args.skip(1).toSet();
  final out = <String, double>{};
  final bytes = File(args[0]).readAsBytesSync();
  final text = utf8.decode(gzip.decode(bytes), allowMalformed: true);
  for (final line in const LineSplitter().convert(text)) {
    final i = line.indexOf('\t');
    if (i < 0) continue;
    final id = line.substring(0, i);
    if (!want.contains(id)) continue;
    final j = line.indexOf('\t', i + 1);
    final r = double.tryParse(j < 0 ? line.substring(i + 1) : line.substring(i + 1, j));
    if (r != null) out[id] = r;
  }
  return out;
}

class _Task {
  final String key;
  final Movie? movie;
  final Series? series;
  _Task(this.key, {this.movie, this.series});
}

// ---------------------------------------------------------------------------
// Tarayıcı: kütüphanedeki her film ve dizi için bilgi toplar, diske kaydeder.
// ---------------------------------------------------------------------------

class MetaStore extends ChangeNotifier {
  final XtreamClient client;
  final String cacheKey;
  String tmdbKey;

  final Map<String, Meta> data = {};
  bool scanning = false;
  /// Oynatıcı açıkken tarama durur (video akıcı kalsın).
  bool paused = false;
  int done = 0;
  int total = 0;
  int version = 0;
  bool _loaded = false;
  bool _cancel = false;
  bool _disposed = false;
  Timer? _notifyTimer;

  MetaStore({
    required this.client,
    required this.cacheKey,
    required this.tmdbKey,
  });

  @override
  void dispose() {
    _disposed = true;
    _cancel = true;
    _notifyTimer?.cancel();
    super.dispose();
  }

  Meta? of(String key) => data[key];

  void _notifyNow() {
    version++;
    if (!_disposed) notifyListeners();
  }

  void _notifySoon() {
    if (_notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(seconds: 2), () {
      _notifyTimer = null;
      _notifyNow();
    });
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await DiskCache.read('meta_$cacheKey');
    if (raw == null) return;
    try {
      final map = await compute(_decodeMeta, raw);
      data.addAll(map);
      _notifyNow();
    } catch (_) {}
  }

  Future<void> _save() async {
    final enc = jsonEncode(data.map((k, v) => MapEntry(k, v.toJson())));
    await DiskCache.write('meta_$cacheKey', enc);
  }

  void stop() => _cancel = true;

  Future<void> scan(Catalog cat) async {
    if (scanning) return;
    scanning = true;
    _cancel = false;
    done = 0;
    total = 0;
    _notifyNow();
    try {
      await load();
      final key = tmdbKey;

      // Diziler: bilgi zaten liste içinde gelir, ağ gerekmez.
      for (final s in cat.series) {
        final cur = data['s:${s.id}'];
        if (cur == null || cur.lvl < 2) {
          data['s:${s.id}'] = Meta.fromSeries(s);
        }
      }

      final skipCat = <String>{
        for (final c in cat.movieCats)
          if (isAdultCat(c.name) || isEpisodeCat(c.name)) c.id,
      };
      final tasks = <_Task>[];
      for (final m in cat.movies) {
        if (skipCat.contains(m.categoryId)) continue;
        final cur = data['m:${m.id}'];
        if (cur == null ||
            cur.ver < kMetaVer ||
            (key.isNotEmpty && cur.lvl < 2)) {
          tasks.add(_Task('m:${m.id}', movie: m));
        }
      }
      if (key.isNotEmpty) {
        for (final s in cat.series) {
          final cur = data['s:${s.id}'];
          if (cur == null || cur.lvl < 2) {
            tasks.add(_Task('s:${s.id}', series: s));
          }
        }
      }
      // En yeni eklenenler önce taranır; eski içerikler sonra, arka planda.
      tasks.sort((a, b) => (b.movie?.added ?? b.series?.added ?? 0)
          .compareTo(a.movie?.added ?? a.series?.added ?? 0));
      total = tasks.length;
      _notifyNow();

      var next = 0;
      Future<void> worker() async {
        while (!_cancel) {
          while ((paused || kPlayerOpen) && !_cancel) {
            await Future.delayed(const Duration(seconds: 1));
          }
          final i = next++;
          if (i >= tasks.length) return;
          final t = tasks[i];
          try {
            final meta = t.movie != null
                ? await _scanMovie(t.movie!, key)
                : await _scanSeries(t.series!, key);
            if (meta != null) data[t.key] = meta;
          } catch (_) {}
          done++;
          if (kLite) await Future.delayed(const Duration(milliseconds: 30));
          if (done % 25 == 0) _notifySoon();
          if (done % 200 == 0) await _save();
        }
      }

      final workers = kLite ? 2 : (key.isEmpty ? 6 : 8);
      await Future.wait([for (var i = 0; i < workers; i++) worker()]);
      await _applyImdb();
      await _save();
    } finally {
      scanning = false;
      _notifyNow();
    }
  }

  // ---- TMDB ----

  Future<Map?> _tmdbGet(String path, Map<String, String> q, String key,
      {int attempt = 0}) async {
    final bearer = key.length > 40;
    final uri = Uri.https('api.themoviedb.org', '/3$path', {
      if (!bearer) 'api_key': key,
      ...q,
    });
    final res = await http
        .get(uri, headers: bearer ? {'Authorization': 'Bearer $key'} : null)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 429 && attempt < 2) {
      await Future.delayed(const Duration(seconds: 2));
      return _tmdbGet(path, q, key, attempt: attempt + 1);
    }
    if (res.statusCode == 200) {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      return d is Map ? d : null;
    }
    if (res.statusCode == 404) return const {};
    throw Exception('TMDB ${res.statusCode}');
  }

  Future<int> _tmdbSearch(String kind, String title, int year, String key) async {
    if (title.isEmpty) return 0;
    final d = await _tmdbGet(
      '/search/$kind',
      {
        'query': title,
        'language': 'tr-TR',
        if (year > 0)
          (kind == 'movie' ? 'year' : 'first_air_date_year'): '$year',
      },
      key,
    );
    final r = d?['results'];
    if (r is List && r.isNotEmpty && r.first is Map) {
      return int.tryParse('${(r.first as Map)['id']}') ?? 0;
    }
    return 0;
  }

  /// TMDB ayrıntı cevabını okuyup Meta'ya işler.
  Meta _fromTmdb(Map d, Meta base, {required bool tv}) {
    var genres = base.genres;
    final gl = d['genres'];
    if (gl is List && gl.isNotEmpty) {
      genres = canonGenres(
          gl.map((g) => g is Map ? _str(g['name']) : '').join(','));
    }
    var cast = base.cast;
    final cr = d['credits'];
    if (cr is Map && cr['cast'] is List) {
      final names = <String>[
        for (final c in (cr['cast'] as List).take(15))
          if (c is Map && _str(c['name']).isNotEmpty) _str(c['name']),
      ];
      if (names.isNotEmpty) cast = names;
    }
    final year = yearFromDate(
        _str(tv ? d['first_air_date'] : d['release_date']));
    var imdbId = '';
    if (tv) {
      final ex = d['external_ids'];
      if (ex is Map) imdbId = _str(ex['imdb_id']);
    } else {
      imdbId = _str(d['imdb_id']);
    }
    final vote = double.tryParse(_str(d['vote_average'])) ?? 0;
    var directors = base.directors;
    final dirs = <String>[];
    if (tv) {
      final cb = d['created_by'];
      if (cb is List) {
        for (final c in cb) {
          if (c is Map && _str(c['name']).isNotEmpty) dirs.add(_str(c['name']));
        }
      }
    } else if (cr is Map && cr['crew'] is List) {
      for (final c in cr['crew'] as List) {
        if (c is Map &&
            _str(c['job']) == 'Director' &&
            _str(c['name']).isNotEmpty &&
            !dirs.contains(_str(c['name']))) {
          dirs.add(_str(c['name']));
        }
      }
    }
    if (dirs.isNotEmpty) directors = dirs;
    List<String> names(dynamic l) => l is List
        ? [
            for (final c in l)
              if (c is Map && _str(c['name']).isNotEmpty) _str(c['name']),
          ]
        : <String>[];
    return Meta(
      genres: genres,
      directors: directors,
      studios: names(d['production_companies']),
      networks: tv ? names(d['networks']) : const [],
      cast: cast,
      year: year > 0 ? year : base.year,
      rating: base.rating > 0 ? base.rating : vote,
      imdb: false,
      imdbId: imdbId,
      tmdbId: int.tryParse(_str(d['id'])) ?? base.tmdbId,
      lvl: 2,
    );
  }

  Future<Meta?> _scanMovie(Movie m, String key) async {
    var meta = Meta(year: m.year, rating: m.rating, tmdbId: m.tmdbId);
    final needProvider = key.isEmpty || m.tmdbId == 0;
    if (needProvider) {
      final body =
          await client.fetch('get_vod_info', extra: {'vod_id': '${m.id}'});
      final p = _parseProviderInfo(body);
      if (p != null) {
        meta = Meta(
          genres: p.genres,
          cast: p.cast,
          directors: p.directors,
          year: p.year > 0 ? p.year : m.year,
          rating: p.rating > 0 ? p.rating : m.rating,
          tmdbId: p.tmdbId > 0 ? p.tmdbId : m.tmdbId,
        );
      }
    }
    if (key.isEmpty) return meta;

    var id = meta.tmdbId;
    if (id == 0) {
      id = await _tmdbSearch('movie', cleanTitle(m.name), meta.year, key);
    }
    if (id == 0) return _lvl2(meta); // TMDB'de bulunamadı, bir daha denenmesin
    final d = await _tmdbGet(
        '/movie/$id', {'language': 'tr-TR', 'append_to_response': 'credits'}, key);
    if (d == null || d.isEmpty) return _lvl2(meta);
    return _fromTmdb(d, meta, tv: false);
  }

  Future<Meta?> _scanSeries(Series s, String key) async {
    final base = data['s:${s.id}'] ?? Meta.fromSeries(s);
    var id = base.tmdbId;
    if (id == 0) {
      id = await _tmdbSearch('tv', cleanTitle(s.name), base.year, key);
    }
    if (id == 0) return _lvl2(base);
    final d = await _tmdbGet('/tv/$id',
        {'language': 'tr-TR', 'append_to_response': 'credits,external_ids'}, key);
    if (d == null || d.isEmpty) return _lvl2(base);
    return _fromTmdb(d, base, tv: true);
  }

  Meta _lvl2(Meta m) => Meta(
        genres: m.genres,
        cast: m.cast,
        year: m.year,
        rating: m.rating,
        imdb: m.imdb,
        imdbId: m.imdbId,
        tmdbId: m.tmdbId,
        lvl: 2,
        directors: m.directors,
        studios: m.studios,
        networks: m.networks,
      );

  // ---- IMDb puanları ----

  Future<String?> _datasetPath() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}imdb_ratings.tsv.gz');
      final exists = await f.exists();
      final old = !exists ||
          DateTime.now().difference(await f.lastModified()) >
              const Duration(days: 14);
      if (old) {
        final res = await http
            .get(Uri.parse('https://datasets.imdbws.com/title.ratings.tsv.gz'))
            .timeout(const Duration(minutes: 4));
        if (res.statusCode == 200) {
          await f.writeAsBytes(res.bodyBytes);
        } else if (!exists) {
          return null;
        }
      }
      return f.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> _applyImdb() async {
    final need = <String, List<String>>{};
    data.forEach((k, m) {
      if (m.imdbId.isNotEmpty && !m.imdb) {
        need.putIfAbsent(m.imdbId, () => []).add(k);
      }
    });
    if (need.isEmpty) return;
    try {
      final path = await _datasetPath();
      if (path == null) return;
      final ratings =
          await compute(parseImdbRatings, <String>[path, ...need.keys]);
      ratings.forEach((id, r) {
        for (final k in need[id] ?? const <String>[]) {
          final m = data[k];
          if (m != null) data[k] = m.withRating(r, imdb: true);
        }
      });
    } catch (_) {}
  }

  // ---- Özet (ayarlar ekranında gösterilir) ----

  int get imdbCount => data.values.where((m) => m.imdb).length;
  int get withGenres => data.values.where((m) => m.genres.isNotEmpty).length;
  int get withCast => data.values.where((m) => m.cast.isNotEmpty).length;
  int get withRating => data.values.where((m) => m.rating > 0).length;
}

Map<String, Meta> _decodeMeta(String raw) {
  final m = jsonDecode(raw) as Map<String, dynamic>;
  return m.map((k, v) =>
      MapEntry(k, Meta.fromJson(Map<String, dynamic>.from(v as Map))));
}
