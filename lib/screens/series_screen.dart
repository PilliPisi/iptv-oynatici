import 'package:flutter/material.dart';

import '../catalog.dart';
import '../media_widgets.dart';
import '../play_item.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';
import 'player_screen.dart';

class SeriesScreen extends StatefulWidget {
  final Store store;
  final Catalog catalog;
  final Series series;

  const SeriesScreen({
    super.key,
    required this.store,
    required this.catalog,
    required this.series,
  });

  @override
  State<SeriesScreen> createState() => _SeriesScreenState();
}

class _SeriesScreenState extends State<SeriesScreen> {
  late Future<List<Episode>> _future = widget.catalog.episodesOf(widget.series);
  int? _season;

  String get _favKey => 'series:${widget.series.id}';

  Future<void> _play(List<Episode> list, int i) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        client: widget.catalog.client,
        store: widget.store,
        count: list.length,
        itemAt: (k) => PlayItem.episode(widget.catalog.client, list[k]),
        index: i,
      ),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    final store = widget.store;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Text(s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    tooltip: 'Favori',
                    icon: Icon(
                      store.isFav(_favKey) ? Icons.star : Icons.star_border,
                      color: store.isFav(_favKey) ? Colors.amber : Colors.white,
                    ),
                    onPressed: () async {
                      await store.toggleFav(_favKey);
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Episode>>(
                future: _future,
                builder: (_, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Bölümler alınamadı.'),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => setState(() {
                              _future = widget.catalog.episodesOf(s);
                            }),
                            child: const Text('Tekrar dene'),
                          ),
                        ],
                      ),
                    );
                  }
                  return _body(snap.data ?? const <Episode>[]);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(List<Episode> all) {
    final s = widget.series;
    if (all.isEmpty) {
      return const Center(child: Text('Bu dizide bölüm bulunamadı.'));
    }
    final seasons = (all.map((e) => e.season).toSet().toList()..sort());
    final season = (_season != null && seasons.contains(_season))
        ? _season!
        : seasons.first;
    final list = all.where((e) => e.season == season).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (s.plot.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(s.plot,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70)),
          ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: seasons.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final selected = seasons[i] == season;
              return Pressable(
                radius: BorderRadius.circular(20),
                onTap: () => setState(() => _season = seasons[i]),
                builder: (_, __) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : kSurface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Sezon ${seasons[i]}',
                    style: TextStyle(
                      color: selected ? Colors.black : Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < list.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: MediaTile(
              image: list[i].image,
              thumbWidth: 140,
              title: '${list[i].number}. ${episodeLabel(list[i])}',
              subtitle: list[i].durationSecs > 0
                  ? '${(list[i].durationSecs / 60).round()} dk'
                  : '',
              watch: widget.store.watchOf('episode:${list[i].id}'),
              fav: widget.store.isFav('episode:${list[i].id}'),
              onFav: () async {
                final e = list[i];
                await widget.store.toggleFav('episode:${e.id}',
                    snap: PlayItem.episode(widget.catalog.client, e).snap);
                if (mounted) setState(() {});
              },
              onTap: () => _play(list, i),
            ),
          ),
      ],
    );
  }
}
