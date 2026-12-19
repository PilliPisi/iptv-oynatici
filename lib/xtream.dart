import 'dart:convert';

import 'package:http/http.dart' as http;

/// Küçük harfe çevirir ve Türkçe karakterleri sadeleştirir (arama için).
String normalizeText(String s) {
  const map = {
    'İ': 'i', 'I': 'i', 'ı': 'i', 'Ş': 's', 'ş': 's', 'Ğ': 'g', 'ğ': 'g',
    'Ü': 'u', 'ü': 'u', 'Ö': 'o', 'ö': 'o', 'Ç': 'c', 'ç': 'c',
  };
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    b.write(map[ch] ?? ch.toLowerCase());
  }
  return b.toString();
}

String _s(dynamic v) => v == null ? '' : v.toString().trim();
int _i(dynamic v) => int.tryParse(_s(v)) ?? 0;
double _d(dynamic v) => double.tryParse(_s(v)) ?? 0;

/// "2019-05-01" ya da "2019" gibi bir metinden yılı çıkarır (bulamazsa 0).
int yearFromDate(String s) {
  final m = RegExp(r'(19|20)\d{2}').firstMatch(s);
  return m == null ? 0 : int.parse(m.group(0)!);
}

/// Sadece "Film Adı (2019)" ya da "[2019]" biçimindeki yılı alır.
int yearFromTitle(String s) {
  final m = RegExp(r'[\[\(]((19|20)\d{2})[\]\)]').firstMatch(s);
  return m == null ? 0 : int.parse(m.group(1)!);
}

class Account {
  final String server;
  final String username;
  final String password;

  const Account({
    required this.server,
    required this.username,
    required this.password,
  });

  static String normalizeServer(String s) {
    var v = s.trim();
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'http://$v';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  String get cacheKey =>
      '$server|$username'.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');

  Map<String, dynamic> toJson() =>
      {'server': server, 'username': username, 'password': password};

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        server: _s(j['server']),
        username: _s(j['username']),
        password: _s(j['password']),
      );
}

class ChannelCategory {
  final String id;
  final String name;
  const ChannelCategory(this.id, this.name);
}

class Channel {
  final int id;
  final String name;
  final String logo;
  final String categoryId;
  final String search;

  Channel({
    required this.id,
    required this.name,
    required this.logo,
    required this.categoryId,
  }) : search = normalizeText(name);
}

class Movie {
  final int id;
  final String name;
  final String poster;
  final String categoryId;
  final String ext;
  final int added;
  final double rating;
  final int tmdbId;
  final int year;
  final String search;

  Movie({
    required this.id,
    required this.name,
    required this.poster,
    required this.categoryId,
    required this.ext,
    required this.added,
    this.rating = 0,
    this.tmdbId = 0,
    this.year = 0,
  }) : search = normalizeText(name);
}

class Series {
  final int id;
  final String name;
  final String cover;
  final String categoryId;
  final String plot;
  final String genre;
  final String cast;
  final String director;
  final int year;
  final double rating;
  final int tmdbId;
  final int added;
  final String search;

  Series({
    required this.id,
    required this.name,
    required this.cover,
    required this.categoryId,
    required this.plot,
    this.genre = '',
    this.cast = '',
    this.director = '',
    this.year = 0,
    this.rating = 0,
    this.tmdbId = 0,
    this.added = 0,
  }) : search = normalizeText(name);
}

class Episode {
  final int id;
  final String title;
  final int season;
  final int number;
  final String ext;
  final String image;
  final int added;
  final int durationSecs;
  final int seriesId;
  final String seriesName;

  const Episode({
    required this.id,
    required this.title,
    required this.season,
    required this.number,
    required this.ext,
    required this.image,
    required this.added,
    required this.durationSecs,
    required this.seriesId,
    required this.seriesName,
  });
}

List<Channel> parseChannels(String body) {
  final data = jsonDecode(body);
  if (data is! List) return [];
  final out = <Channel>[];
  for (final e in data) {
    if (e is! Map) continue;
    final id = int.tryParse(_s(e['stream_id']));
    if (id == null) continue;
    out.add(Channel(
      id: id,
      name: _s(e['name']),
      logo: _s(e['stream_icon']),
      categoryId: _s(e['category_id']),
    ));
  }
  return out;
}

List<Movie> parseMovies(String body) {
  final data = jsonDecode(body);
  if (data is! List) return [];
  final out = <Movie>[];
  for (final e in data) {
    if (e is! Map) continue;
    final id = int.tryParse(_s(e['stream_id']));
    if (id == null) continue;
    final ext = _s(e['container_extension']);
    out.add(Movie(
      id: id,
      name: _s(e['name']),
      poster: _s(e['stream_icon']),
      categoryId: _s(e['category_id']),
      ext: ext.isEmpty ? 'mp4' : ext,
      added: _i(e['added']),
      rating: _d(e['rating']),
      tmdbId: _i(e['tmdb'] ?? e['tmdb_id']),
      year: _i(e['year']) > 0
          ? _i(e['year'])
          : yearFromTitle(_s(e['name'])),
    ));
  }
  return out;
}

List<Series> parseSeries(String body) {
  final data = jsonDecode(body);
  if (data is! List) return [];
  final out = <Series>[];
  for (final e in data) {
    if (e is! Map) continue;
    final id = int.tryParse(_s(e['series_id']));
    if (id == null) continue;
    out.add(Series(
      id: id,
      name: _s(e['name']),
      cover: _s(e['cover']),
      categoryId: _s(e['category_id']),
      plot: _s(e['plot']),
      genre: _s(e['genre']),
      cast: _s(e['cast']),
      director: _s(e['director']),
      year: yearFromDate(
          _s(e['releaseDate'] ?? e['release_date'] ?? e['releasedate'])),
      rating: _d(e['rating']),
      tmdbId: _i(e['tmdb'] ?? e['tmdb_id']),
      added: _i(e['last_modified']),
    ));
  }
  return out;
}

List<ChannelCategory> parseCategories(String body) {
  final data = jsonDecode(body);
  if (data is! List) return [];
  final out = <ChannelCategory>[];
  for (final e in data) {
    if (e is! Map) continue;
    final id = _s(e['category_id']);
    if (id.isEmpty) continue;
    out.add(ChannelCategory(id, _s(e['category_name'])));
  }
  return out;
}

/// get_series_info cevabından bölümleri çıkarır (sezon, bölüm sırasına göre).
List<Episode> parseEpisodes(
    String body, int seriesId, String seriesName, String fallbackImage) {
  final data = jsonDecode(body);
  if (data is! Map) return [];
  final rows = <Map>[];
  void collect(dynamic v) {
    if (v is List) {
      for (final x in v) {
        collect(x);
      }
    } else if (v is Map) {
      if (v.containsKey('id')) {
        rows.add(v);
      } else {
        for (final x in v.values) {
          collect(x);
        }
      }
    }
  }

  collect(data['episodes']);
  final out = <Episode>[];
  for (final r in rows) {
    final id = _i(r['id']);
    if (id == 0) continue;
    final Map info = r['info'] is Map ? r['info'] as Map : const {};
    final ext = _s(r['container_extension']);
    final img = _s(info['movie_image']);
    out.add(Episode(
      id: id,
      title: _s(r['title']),
      season: _i(r['season']),
      number: _i(r['episode_num']),
      ext: ext.isEmpty ? 'mp4' : ext,
      image: img.isEmpty ? fallbackImage : img,
      added: _i(r['added']),
      durationSecs: _i(info['duration_secs']),
      seriesId: seriesId,
      seriesName: seriesName,
    ));
  }
  out.sort((a, b) {
    final c = a.season.compareTo(b.season);
    return c != 0 ? c : a.number.compareTo(b.number);
  });
  return out;
}

class XtreamClient {
  final Account account;
  XtreamClient(this.account);

  Uri _api(String action, Map<String, String> extra) {
    final base = Uri.parse('${account.server}/player_api.php');
    return base.replace(queryParameters: {
      'username': account.username,
      'password': account.password,
      if (action.isNotEmpty) 'action': action,
      ...extra,
    });
  }

  Future<String> fetch(String action,
      {Map<String, String> extra = const {}}) async {
    final res = await http
        .get(_api(action, extra))
        .timeout(const Duration(seconds: 90));
    if (res.statusCode != 200) {
      throw Exception('Sunucu ${res.statusCode} cevabı verdi');
    }
    return utf8.decode(res.bodyBytes);
  }

  /// Giriş bilgilerini sunucuda dener. Hata olursa Exception fırlatır.
  Future<void> login() async {
    final body = await fetch('');
    dynamic data;
    try {
      data = jsonDecode(body);
    } catch (_) {
      throw Exception('Sunucudan beklenen cevap gelmedi. Adresi kontrol et.');
    }
    final info = (data is Map) ? data['user_info'] : null;
    final auth = (info is Map) ? _s(info['auth']) : '';
    if (auth != '1') {
      throw Exception('Kullanıcı adı veya şifre hatalı.');
    }
  }

  String get _cred =>
      '${Uri.encodeComponent(account.username)}/${Uri.encodeComponent(account.password)}';

  String streamUrl(Channel c, {String ext = 'ts'}) =>
      '${account.server}/live/$_cred/${c.id}.$ext';

  String movieUrl(Movie m) => '${account.server}/movie/$_cred/${m.id}.${m.ext}';

  String episodeUrl(Episode e) =>
      '${account.server}/series/$_cred/${e.id}.${e.ext}';
}
