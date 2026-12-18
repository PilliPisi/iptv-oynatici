import 'xtream.dart';

enum PlayKind { live, movie, episode }

String episodeLabel(Episode e) {
  final t = e.title.trim();
  return t.isEmpty ? 'Bölüm ${e.number}' : t;
}

String episodeCode(Episode e) => 'S${e.season} B${e.number}';

/// Oynatıcının çalacağı tek bir içerik (kanal, film ya da dizi bölümü).
class PlayItem {
  final PlayKind kind;
  final String key; // 'live:12', 'movie:5', 'episode:90'
  final String title;
  final String subtitle;
  final String image;
  final List<String> urls; // sırayla denenecek adresler
  final Map<String, dynamic> snap; // "Devam Et" için yeniden kurmaya yarar

  const PlayItem({
    required this.kind,
    required this.key,
    required this.title,
    required this.subtitle,
    required this.image,
    required this.urls,
    required this.snap,
  });

  bool get isLive => kind == PlayKind.live;

  factory PlayItem.live(XtreamClient c, Channel ch) => PlayItem(
        kind: PlayKind.live,
        key: 'live:${ch.id}',
        title: ch.name,
        subtitle: '',
        image: ch.logo,
        // .ts sunucunun verdiği ham yayındır (en yüksek kalite); olmazsa .m3u8
        urls: [c.streamUrl(ch, ext: 'ts'), c.streamUrl(ch, ext: 'm3u8')],
        snap: {'k': 'live', 'id': ch.id},
      );

  factory PlayItem.movie(XtreamClient c, Movie m) => PlayItem(
        kind: PlayKind.movie,
        key: 'movie:${m.id}',
        title: m.name,
        subtitle: 'Film',
        image: m.poster,
        urls: [c.movieUrl(m)],
        snap: {'k': 'movie', 'id': m.id, 'name': m.name, 'img': m.poster, 'ext': m.ext},
      );

  factory PlayItem.episode(XtreamClient c, Episode e) => PlayItem(
        kind: PlayKind.episode,
        key: 'episode:${e.id}',
        title: episodeLabel(e),
        subtitle: '${e.seriesName} · ${episodeCode(e)}',
        image: e.image,
        urls: [c.episodeUrl(e)],
        snap: {
          'k': 'episode',
          'id': e.id,
          'title': e.title,
          'img': e.image,
          'ext': e.ext,
          'season': e.season,
          'number': e.number,
          'sid': e.seriesId,
          'sname': e.seriesName,
        },
      );

  static PlayItem? fromSnap(XtreamClient c, Map<String, dynamic> s) {
    try {
      if (s['k'] == 'movie') {
        return PlayItem.movie(
          c,
          Movie(
            id: (s['id'] as num).toInt(),
            name: '${s['name']}',
            poster: '${s['img']}',
            categoryId: '',
            ext: '${s['ext']}',
            added: 0,
          ),
        );
      }
      if (s['k'] == 'episode') {
        return PlayItem.episode(
          c,
          Episode(
            id: (s['id'] as num).toInt(),
            title: '${s['title']}',
            season: (s['season'] as num).toInt(),
            number: (s['number'] as num).toInt(),
            ext: '${s['ext']}',
            image: '${s['img']}',
            added: 0,
            durationSecs: 0,
            seriesId: (s['sid'] as num).toInt(),
            seriesName: '${s['sname']}',
          ),
        );
      }
    } catch (_) {}
    return null;
  }
}
