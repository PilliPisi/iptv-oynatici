import 'package:flutter/material.dart';

import '../catalog.dart';
import '../media_widgets.dart';
import '../play_item.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';

/// YouTube'daki gibi açılır kapanır bölümlerden oluşan yan menü.
class Sidebar extends StatefulWidget {
  final Store store;
  final Catalog catalog;
  final void Function(Channel) onChannel;
  final void Function(Movie) onMovie;
  final void Function(Episode) onEpisode;

  const Sidebar({
    super.key,
    required this.store,
    required this.catalog,
    required this.onChannel,
    required this.onMovie,
    required this.onEpisode,
  });

  @override
  State<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<Sidebar> {
  bool _liveOpen = true;
  bool _epsOpen = true;
  bool _moviesOpen = true;
  Future<List<Episode>>? _epsFuture;
  String _epsKey = '';

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cat = widget.catalog;

    final favChannels = <Channel>[
      for (final k in store.favs)
        if (k.startsWith('live:'))
          if (cat.channelById[int.tryParse(k.substring(5)) ?? -1] != null)
            cat.channelById[int.tryParse(k.substring(5)) ?? -1]!,
    ];

    final favSeries = <int>{
      for (final k in store.favs)
        if (k.startsWith('series:'))
          if (int.tryParse(k.substring(7)) != null) int.parse(k.substring(7)),
    };
    final ids = favSeries.toList()..sort();
    final key = '${ids.join(',')}|${cat.series.length}';
    if (key != _epsKey) {
      _epsKey = key;
      _epsFuture = cat.newEpisodes(favSeries);
    }

    final latest = cat.latestMovies();
    final weekly = cat.weeklyEpisodes(favSeries);

    return Container(
      color: kBg,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
        children: [
          _section(
            icon: Icons.live_tv,
            title: 'Canlı yayınlar',
            open: _liveOpen,
            onToggle: () => setState(() => _liveOpen = !_liveOpen),
            children: favChannels.isEmpty
                ? [_hint('Favori kanalın yok. Bir kanalın yıldızına dokun.')]
                : [for (final c in favChannels) _channelRow(c)],
          ),
          _section(
            icon: Icons.video_library_outlined,
            title: 'Yeni bölümler',
            open: _epsOpen,
            onToggle: () => setState(() => _epsOpen = !_epsOpen),
            children: [
              if (favSeries.isEmpty)
                _hint(weekly.isEmpty
                    ? 'Favori dizin yok. Bir dizinin yıldızına dokun.'
                    : 'Favori dizin yok; son eklenen haftalık dizi bölümleri:')
              else
                FutureBuilder<List<Episode>>(
                  future: _epsFuture,
                  builder: (_, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(
                            child: SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))),
                      );
                    }
                    final eps = snap.data ?? const <Episode>[];
                    if (eps.isEmpty) {
                      return weekly.isEmpty
                          ? _hint('Bölüm bulunamadı.')
                          : const SizedBox.shrink();
                    }
                    return Column(
                      children: [
                        for (final e in eps)
                          MediaTile(
                            image: e.image,
                            title: episodeLabel(e),
                            subtitle: '${e.seriesName} · ${episodeCode(e)}',
                            watch: store.watchOf('episode:${e.id}'),
                            markNew: true,
                            onTap: () => widget.onEpisode(e),
                          ),
                      ],
                    );
                  },
                ),
              for (final m in weekly)
                MediaTile(
                  image: m.poster,
                  title: m.name,
                  subtitle: 'Dizi bölümü',
                  watch: store.watchOf('movie:${m.id}'),
                  markNew: true,
                  onTap: () => widget.onMovie(m),
                ),
            ],
          ),
          _section(
            icon: Icons.movie_outlined,
            title: 'Son eklenen filmler',
            open: _moviesOpen,
            onToggle: () => setState(() => _moviesOpen = !_moviesOpen),
            children: latest.isEmpty
                ? [_hint('Film listesi yükleniyor…')]
                : [
                    for (final m in latest)
                      MediaTile(
                        image: m.poster,
                        title: m.name,
                        subtitle: 'Film',
                        watch: store.watchOf('movie:${m.id}'),
                        markNew: true,
                        onTap: () => widget.onMovie(m),
                      ),
                  ],
          ),
        ],
      ),
    );
  }

  Widget _section({
    required IconData icon,
    required String title,
    required bool open,
    required VoidCallback onToggle,
    required List<Widget> children,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Pressable(
          onTap: onToggle,
          radius: BorderRadius.circular(10),
          builder: (_, __) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 22),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                Icon(open ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          ),
        ),
        if (open) ...children,
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _hint(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Text(t,
            style: const TextStyle(fontSize: 12, color: Colors.white54)),
      );

  Widget _channelRow(Channel c) {
    return Pressable(
      onTap: () => widget.onChannel(c),
      radius: BorderRadius.circular(10),
      builder: (_, __) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: Container(
                decoration: BoxDecoration(
                  color: kSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.all(4),
                child: netImage(c.logo,
                    fit: BoxFit.contain,
                    cacheWidth: 96,
                    fallback: const Icon(Icons.live_tv,
                        size: 18, color: Colors.white38)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }
}
