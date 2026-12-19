import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../catalog.dart';
import '../filtering.dart';
import '../media_widgets.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';

/// Kullanıcının izlediği filmlere bakarak izlemediği benzer filmleri sıralar:
/// aynı seri (Hızlı ve Öfkeli), aynı stüdyo (Marvel), aynı yönetmen ve oyuncular, aynı türler.
List<Movie> recommendMovies(List<Entry<Movie>> all, Store store) {
  final watched = <Entry<Movie>>[];
  final seen = <int>{};
  for (final e in all) {
    final p = store.progress['movie:${e.item.id}'];
    if (p != null) {
      watched.add(e);
      seen.add(e.item.id);
    }
  }
  if (watched.isEmpty) return const [];
  watched.sort((a, b) => store
      .progress['movie:${b.item.id}']!.ts
      .compareTo(store.progress['movie:${a.item.id}']!.ts));
  final recent = watched.take(40).toList();

  String franchise(String nameKey) {
    final base = nameKey
        .split(RegExp(r'[:\-–]|\b(\d+|ii|iii|iv|vi|vii|viii|ix)\b'))
        .first
        .trim();
    return base.length >= 5 ? base : '';
  }

  final fr = <String, int>{};
  final studio = <String, int>{};
  final director = <String, int>{};
  final actor = <String, int>{};
  final genre = <String, int>{};
  void bump(Map<String, int> m, String k) => m[k] = (m[k] ?? 0) + 1;
  for (final e in recent) {
    final f = franchise(e.nameKey);
    if (f.isNotEmpty) bump(fr, f);
    for (final s in e.studios) {
      bump(studio, s);
    }
    for (final d in e.directorsNorm) {
      bump(director, d);
    }
    for (final a in e.castNorm.take(4)) {
      bump(actor, a);
    }
    for (final g in e.genres) {
      bump(genre, g);
    }
  }

  final scored = <MapEntry<Entry<Movie>, double>>[];
  for (final e in all) {
    if (e.hidden || seen.contains(e.item.id)) continue;
    double s = 0;
    final f = franchise(e.nameKey);
    for (final k in fr.keys) {
      if (e.nameKey.startsWith(k)) s += 4.0 * math.min(fr[k]!, 3);
    }
    for (final k in e.studios) {
      s += 2.5 * math.min(studio[k] ?? 0, 3);
    }
    for (final k in e.directorsNorm) {
      s += 2.0 * math.min(director[k] ?? 0, 3);
    }
    var actorHits = 0;
    for (final k in e.castNorm.take(4)) {
      if (actorHits >= 3) break;
      final c = actor[k] ?? 0;
      if (c > 0) {
        s += 1.2 * math.min(c, 4);
        actorHits++;
      }
    }
    for (final k in e.genres) {
      s += 0.3 * math.min(genre[k] ?? 0, 3);
    }
    if (s < 2) continue;
    s += e.rating / 10 + (e.year > 2015 ? 0.2 : 0);
    scored.add(MapEntry(e, s));
    if (f.isEmpty) continue;
  }
  scored.sort((a, b) => b.value.compareTo(a.value));
  final out = <Movie>[];
  final perFr = <String, int>{};
  for (final s in scored) {
    final f = franchise(s.key.nameKey);
    if (f.isNotEmpty && (perFr[f] ?? 0) >= 3) continue;
    perFr[f] = (perFr[f] ?? 0) + 1;
    out.add(s.key.item);
    if (out.length >= 10) break;
  }
  return out;
}

/// YouTube'daki gibi başlıklara bölünmüş, yana kayan satırlardan oluşan Ana Sayfa.
class HomeFeed extends StatelessWidget {
  final Store store;
  final Catalog catalog;
  final List<Entry<Movie>> movieEntries;
  final Future<List<Episode>>? epsFuture;
  final bool hasFavSeries;
  final void Function(Movie) onMovie;
  final void Function(List<Channel>, int) onChannels;
  final void Function(Episode) onEpisode;
  final void Function(Movie) onToggleFavMovie;
  final VoidCallback onAllMovies;
  final VoidCallback onAllLive;
  final VoidCallback onAllStandups;

  const HomeFeed({
    super.key,
    required this.store,
    required this.catalog,
    required this.movieEntries,
    required this.epsFuture,
    required this.hasFavSeries,
    required this.onMovie,
    required this.onChannels,
    required this.onEpisode,
    required this.onToggleFavMovie,
    required this.onAllMovies,
    required this.onAllLive,
    required this.onAllStandups,
  });

  Widget _title(String t, {String? sub}) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(t,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            if (sub != null) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 12, color: Colors.white54)),
              ),
            ],
          ],
        ),
      );

  Widget _hint(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(t,
            style: const TextStyle(color: Colors.white54, fontSize: 13)),
      );

  Widget _allTile(VoidCallback onTap, double w, double h) => SizedBox(
        width: w,
        height: h,
        child: Center(
          child: GlassButton(
              icon: Icons.arrow_forward, label: 'Hepsini gör', onTap: onTap),
        ),
      );

  Widget _row(double h, List<Widget> items) => SizedBox(
        height: h,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 14),
          itemBuilder: (_, i) => items[i],
        ),
      );

  Widget _poster(Movie m, {String? badge}) {
    final key = 'movie:${m.id}';
    return SizedBox(
      width: 150,
      child: MediaCard(
        image: m.poster,
        title: m.name,
        badge: badge,
        watch: store.watchOf(key),
        fraction: store.fractionOf(key),
        fav: store.isFav(key),
        onTap: () => onMovie(m),
        onFav: () => onToggleFavMovie(m),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final latest = catalog.latestMovies();
    final stand = catalog.standups();

    // Popüler canlı yayınlar: en çok izlenen 10 kanal.
    final hits = store.liveHits.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final popular = <Channel>[
      for (final h in hits)
        if (catalog.channelById[int.tryParse(h.key.substring(5)) ?? -1] != null)
          catalog.channelById[int.tryParse(h.key.substring(5)) ?? -1]!,
    ].take(10).toList();

    final favSeries = <int>{
      for (final k in store.favs)
        if (k.startsWith('series:'))
          if (int.tryParse(k.substring(7)) != null) int.parse(k.substring(7)),
    };
    final weekly = hasFavSeries
        ? catalog.weeklyEpisodes(favSeries)
        : const <Movie>[];
    final recs = recommendMovies(movieEntries, store);

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _title('Yeni Eklenen Filmler'),
        if (latest.isEmpty)
          _hint('Film listesi yükleniyor…')
        else
          _row(290, [
            for (final m in latest) _poster(m, badge: 'YENİ'),
            _allTile(onAllMovies, 150, 270),
          ]),
        _title('Popüler Canlı Yayınlar', sub: 'En çok izlediklerin'),
        if (popular.isEmpty)
          _hint('Canlı yayın izledikçe en çok izlediğin kanallar burada görünür.')
        else
          _row(150, [
            for (var i = 0; i < popular.length; i++)
              SizedBox(
                width: 190,
                child: LiveCard(
                  logo: popular[i].logo,
                  name: popular[i].name,
                  fav: store.isFav('live:${popular[i].id}'),
                  onTap: () => onChannels(popular, i),
                  onFav: () => store.toggleFav('live:${popular[i].id}'),
                ),
              ),
            _allTile(onAllLive, 150, 130),
          ]),
        _title('Popüler Dizilerin Yeni Bölümleri', sub: 'Favori dizilerin'),
        if (!hasFavSeries)
          _hint('Bir dizinin yıldızına dokunup favoriye ekle; yeni bölümleri burada görünsün.')
        else
          FutureBuilder<List<Episode>>(
            future: epsFuture,
            builder: (_, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()));
              }
              final eps = snap.data ?? const <Episode>[];
              if (eps.isEmpty && weekly.isEmpty) {
                return _hint('Favori dizilerin için yeni bölüm bulunamadı.');
              }
              return _row(290, [
                for (final e in eps)
                  SizedBox(
                    width: 150,
                    child: MediaCard(
                      image: e.image,
                      title: e.seriesName,
                      subtitle: episodeText(e),
                      badge: 'YENİ',
                      watch: store.watchOf('episode:${e.id}'),
                      fraction: store.fractionOf('episode:${e.id}'),
                      fav: false,
                      onTap: () => onEpisode(e),
                      onFav: () {},
                    ),
                  ),
                for (final m in weekly) _poster(m, badge: 'YENİ'),
              ]);
            },
          ),
        _title("En Yeni Stand-up'lar"),
        if (stand.isEmpty)
          _hint('Stand-up listesi yükleniyor ya da sunucuda bulunamadı.')
        else
          _row(290, [
            for (final m in stand) _poster(m),
            if (catalog.standCat != null) _allTile(onAllStandups, 150, 270),
          ]),
        _title('Senin İçin Öneriler', sub: 'İzlediklerine göre'),
        if (recs.isEmpty)
          _hint('Film izledikçe sana benzer filmler burada önerilir.')
        else
          _row(290, [for (final m in recs) _poster(m)]),
      ],
    );
  }
}

String episodeText(Episode e) {
  final t = e.title.trim();
  final code = 'S${e.season} B${e.number}';
  return t.isEmpty ? code : '$code · $t';
}
