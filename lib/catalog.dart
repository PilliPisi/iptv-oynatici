import 'package:flutter/foundation.dart';

import 'meta.dart';
import 'store.dart';
import 'xtream.dart';

/// Sunucudan gelen kanal, film ve dizi listelerini tutar; diske kaydeder.
class Catalog extends ChangeNotifier {
  final Account account;
  late final XtreamClient client = XtreamClient(account);

  List<Channel> channels = [];
  List<ChannelCategory> liveCats = [];
  List<Movie> movies = [];
  List<ChannelCategory> movieCats = [];
  List<Series> series = [];
  List<ChannelCategory> seriesCats = [];

  Map<int, Channel> channelById = {};
  Map<int, Movie> movieById = {};
  Map<int, Series> seriesById = {};

  bool refreshing = false;
  String? error;
  bool _disposed = false;

  Catalog(this.account);

  String get _key => account.cacheKey;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    refreshing = true;
    error = null;
    _notify();

    if (channels.isEmpty) await _readCache();

    try {
      await _fetchLive();
    } catch (_) {
      if (channels.isEmpty) {
        error =
            'Kanal listesi alınamadı. İnternetini ve giriş bilgilerini kontrol et.';
      }
    }
    _notify();

    // Film ve dizi listeleri arka planda gelir; hata olursa sessizce geçilir.
    await Future.wait([
      _fetchMovies().catchError((_) {}),
      _fetchSeries().catchError((_) {}),
    ]);
    refreshing = false;
    _notify();
  }

  Future<void> _readCache() async {
    try {
      final c = await DiskCache.read('ch_$_key');
      final g = await DiskCache.read('cat_$_key');
      if (c != null && g != null) {
        channels = await compute(parseChannels, c);
        liveCats = await compute(parseCategories, g);
        _index();
        _notify();
      }
      final m = await DiskCache.read('mv_$_key');
      final mg = await DiskCache.read('mvcat_$_key');
      if (m != null && mg != null) {
        movies = await compute(parseMovies, m);
        movieCats = await compute(parseCategories, mg);
        _index();
        _notify();
      }
      final s = await DiskCache.read('sr_$_key');
      final sg = await DiskCache.read('srcat_$_key');
      if (s != null && sg != null) {
        series = await compute(parseSeries, s);
        seriesCats = await compute(parseCategories, sg);
        _index();
        _notify();
      }
    } catch (_) {}
  }

  void _index() {
    channelById = {for (final c in channels) c.id: c};
    movieById = {for (final m in movies) m.id: m};
    seriesById = {for (final s in series) s.id: s};
    _latest = null;
    _weekly = null;
    _stand = null;
  }

  Future<void> _fetchLive() async {
    final bodies = await Future.wait([
      client.fetch('get_live_streams'),
      client.fetch('get_live_categories'),
    ]);
    channels = await compute(parseChannels, bodies[0]);
    liveCats = await compute(parseCategories, bodies[1]);
    _index();
    _notify();
    await DiskCache.write('ch_$_key', bodies[0]);
    await DiskCache.write('cat_$_key', bodies[1]);
  }

  Future<void> _fetchMovies() async {
    final bodies = await Future.wait([
      client.fetch('get_vod_streams'),
      client.fetch('get_vod_categories'),
    ]);
    movies = await compute(parseMovies, bodies[0]);
    movieCats = await compute(parseCategories, bodies[1]);
    _index();
    _notify();
    await DiskCache.write('mv_$_key', bodies[0]);
    await DiskCache.write('mvcat_$_key', bodies[1]);
  }

  Future<void> _fetchSeries() async {
    final bodies = await Future.wait([
      client.fetch('get_series'),
      client.fetch('get_series_categories'),
    ]);
    series = await compute(parseSeries, bodies[0]);
    seriesCats = await compute(parseCategories, bodies[1]);
    _index();
    _notify();
    await DiskCache.write('sr_$_key', bodies[0]);
    await DiskCache.write('srcat_$_key', bodies[1]);
  }

  // ---- Dizi bölümleri ----

  final Map<int, Future<List<Episode>>> _eps = {};

  Future<List<Episode>> episodesOf(Series s) =>
      _eps.putIfAbsent(s.id, () => _loadEpisodes(s));

  Future<List<Episode>> _loadEpisodes(Series s) async {
    try {
      final body = await client
          .fetch('get_series_info', extra: {'series_id': '${s.id}'});
      return parseEpisodes(body, s.id, s.name, s.cover);
    } catch (e) {
      _eps.remove(s.id);
      rethrow;
    }
  }

  /// Favori dizilerin en yeni bölümleri (en fazla 10).
  Future<List<Episode>> newEpisodes(Set<int> seriesIds) async {
    final futures = seriesIds
        .map((id) => seriesById[id])
        .whereType<Series>()
        .map((s) => episodesOf(s).catchError((_) => <Episode>[]));
    final lists = await Future.wait(futures);
    final all = lists.expand((e) => e).toList()
      ..sort((a, b) => b.added.compareTo(a.added));
    return all.take(10).toList();
  }

  // ---- Son eklenen filmler ----

  List<Movie>? _latest;
  List<Movie>? _weekly;
  List<Movie>? _stand;
  String? standCat;

  Set<String> _catIds(bool Function(String) test) =>
      {for (final c in movieCats) if (test(c.name)) c.id};

  /// Gerçek filmler: yetişkin ve dizi bölümü kategorileri hariç.
  List<Movie> latestMovies() {
    if (_latest != null) return _latest!;
    if (movieCats.isEmpty) return const [];
    final skip = _catIds((n) => isAdultCat(n) || isEpisodeCat(n));
    return _latest = (movies.where((m) => !skip.contains(m.categoryId)).toList()
          ..sort((a, b) => b.added.compareTo(a.added)))
        .take(10)
        .toList();
  }

  /// Sunucuda "film" olarak duran haftalık dizi bölümleri (TR/DIZI ~ PAZARTESI gibi).
  /// Favori dizi adlarından biri geçenler öne alınır.
  List<Movie> weeklyEpisodes(Set<int> favSeriesIds) {
    if (movieCats.isEmpty) return const [];
    final ep = _catIds(isEpisodeCat);
    _weekly ??= (movies.where((m) => ep.contains(m.categoryId)).toList()
      ..sort((a, b) => b.added.compareTo(a.added)));
    final all = _weekly!;
    final names = [
      for (final id in favSeriesIds)
        if (seriesById[id] != null)
          normalizeText(cleanSeriesName(seriesById[id]!.name)),
    ].where((n) => n.length > 2).toList();
    if (names.isEmpty) return all.take(10).toList();
    return all
        .where((m) => names.any((n) => m.search.contains(n)))
        .take(10)
        .toList();
  }

  /// En yeni stand-up gösterileri (kategori adında ya da adında "stand-up" geçenler).
  List<Movie> standups() {
    if (_stand != null) return _stand!;
    if (movieCats.isEmpty) return const [];
    final ids = _catIds((n) => normalizeText(n).contains('stand'));
    standCat = ids.isEmpty ? null : ids.first;
    final re = RegExp(r'stand[ \-]?up');
    final skip = _catIds((n) => isAdultCat(n) || isEpisodeCat(n));
    return _stand = (movies
            .where((m) =>
                !skip.contains(m.categoryId) &&
                (ids.contains(m.categoryId) || re.hasMatch(m.search)))
            .toList()
          ..sort((a, b) => b.added.compareTo(a.added)))
        .take(10)
        .toList();
  }

  void resetDerived() {
    _stand = null;
    _latest = null;
    _weekly = null;
  }

  static String cleanSeriesName(String n) =>
      n.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '').trim();
}
