import 'package:flutter/material.dart';

import '../catalog.dart';
import '../media_widgets.dart';
import '../play_item.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';
import 'player_screen.dart';
import 'series_screen.dart';
import 'sidebar.dart';

enum HomeTab { live, movies, series, favs, resume }

const _liveGrid = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 200,
  mainAxisExtent: 150,
  mainAxisSpacing: 14,
  crossAxisSpacing: 14,
);
const _posterGrid = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 170,
  mainAxisExtent: 290,
  mainAxisSpacing: 14,
  crossAxisSpacing: 14,
);
const _wideGrid = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 280,
  mainAxisExtent: 214,
  mainAxisSpacing: 14,
  crossAxisSpacing: 14,
);

class HomeScreen extends StatefulWidget {
  final Store store;
  const HomeScreen({super.key, required this.store});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Catalog _catalog = Catalog(widget.store.account!);
  final TextEditingController _searchCtl = TextEditingController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  HomeTab _tab = HomeTab.live;
  final Map<HomeTab, String> _cat = {
    HomeTab.live: 'all',
    HomeTab.movies: 'all',
    HomeTab.series: 'all',
  };
  String _query = '';
  bool _sidebarOpen = true;

  static const _labels = {
    HomeTab.live: 'Canlı TV',
    HomeTab.movies: 'Filmler',
    HomeTab.series: 'Diziler',
    HomeTab.favs: 'Favoriler',
    HomeTab.resume: 'Devam Et',
  };

  XtreamClient get _client => _catalog.client;
  Store get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_onCatalog);
    _catalog.load();
  }

  void _onCatalog() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _catalog.removeListener(_onCatalog);
    _catalog.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  // ---------- Oynatma ----------

  Future<void> _openPlayer(
      int count, PlayItem Function(int) itemAt, int index) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        client: _client,
        store: _store,
        count: count,
        itemAt: itemAt,
        index: index,
      ),
    ));
    if (mounted) setState(() {});
  }

  void _playChannels(List<Channel> list, int i) =>
      _openPlayer(list.length, (k) => PlayItem.live(_client, list[k]), i);

  void _playFavChannel(Channel c) {
    final list = <Channel>[
      for (final k in _store.favs)
        if (k.startsWith('live:'))
          if (_catalog.channelById[int.tryParse(k.substring(5)) ?? -1] != null)
            _catalog.channelById[int.tryParse(k.substring(5)) ?? -1]!,
    ];
    final i = list.indexWhere((x) => x.id == c.id);
    _playChannels(list.isEmpty ? [c] : list, i < 0 ? 0 : i);
  }

  void _playMovie(Movie m) =>
      _openPlayer(1, (_) => PlayItem.movie(_client, m), 0);

  void _playItem(PlayItem it) => _openPlayer(1, (_) => it, 0);

  Future<void> _playEpisode(Episode e) async {
    var list = <Episode>[e];
    final s = _catalog.seriesById[e.seriesId];
    if (s != null) {
      try {
        final all = await _catalog.episodesOf(s);
        list = all.where((x) => x.season == e.season).toList();
      } catch (_) {}
    }
    final i = list.indexWhere((x) => x.id == e.id);
    if (!mounted) return;
    await _openPlayer(
        list.length, (k) => PlayItem.episode(_client, list[k]), i < 0 ? 0 : i);
  }

  Future<void> _openSeries(Series s) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          SeriesScreen(store: _store, catalog: _catalog, series: s),
    ));
    if (mounted) setState(() {});
  }

  // ---------- Arayüz ----------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 900;
      return Scaffold(
        key: _scaffoldKey,
        drawer: wide ? null : Drawer(width: 300, child: SafeArea(child: _sidebar())),
        body: SafeArea(
          child: Column(
            children: [
              _topBar(wide),
              Expanded(
                child: Row(
                  children: [
                    if (wide && _sidebarOpen)
                      SizedBox(width: 280, child: _sidebar()),
                    Expanded(
                      child: Column(
                        children: [
                          _tabsRow(),
                          Expanded(child: _content()),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _sidebar() => Sidebar(
        store: _store,
        catalog: _catalog,
        onChannel: _playFavChannel,
        onMovie: _playMovie,
        onEpisode: _playEpisode,
      );

  Widget _topBar(bool wide) {
    final hint = switch (_tab) {
      HomeTab.live => 'Kanal ara',
      HomeTab.movies => 'Film ara',
      HomeTab.series => 'Dizi ara',
      _ => 'Ara',
    };
    final canSearch =
        _tab == HomeTab.live || _tab == HomeTab.movies || _tab == HomeTab.series;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Menü',
            icon: const Icon(Icons.menu),
            onPressed: () {
              if (wide) {
                setState(() => _sidebarOpen = !_sidebarOpen);
              } else {
                _scaffoldKey.currentState?.openDrawer();
              }
            },
          ),
          const SizedBox(width: 4),
          const Text('IPTV',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(width: 16),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: TextField(
                  controller: _searchCtl,
                  enabled: canSearch,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: hint,
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                  ),
                ),
              ),
            ),
          ),
          if (_catalog.refreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              tooltip: 'Listeleri yenile',
              icon: const Icon(Icons.refresh),
              onPressed: _catalog.load,
            ),
          IconButton(
            tooltip: 'Çıkış',
            icon: const Icon(Icons.logout),
            onPressed: () => _store.setAccount(null),
          ),
        ],
      ),
    );
  }

  void _selectTab(HomeTab t) {
    setState(() {
      _tab = t;
      _query = '';
      _searchCtl.clear();
    });
  }

  List<ChannelCategory> get _catsForTab => switch (_tab) {
        HomeTab.live => _catalog.liveCats,
        HomeTab.movies => _catalog.movieCats,
        HomeTab.series => _catalog.seriesCats,
        _ => const <ChannelCategory>[],
      };

  Widget _tabsRow() {
    final hasCats = _cat.containsKey(_tab);
    final selectedCat = _cat[_tab] ?? 'all';
    final cats = _catsForTab;
    final catName = selectedCat == 'all'
        ? 'Tümü'
        : cats
            .firstWhere((c) => c.id == selectedCat,
                orElse: () => const ChannelCategory('all', 'Tümü'))
            .name;

    return SizedBox(
      height: 52,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final t in HomeTab.values) ...[
                  Pressable(
                    radius: BorderRadius.circular(10),
                    onTap: () => _selectTab(t),
                    builder: (_, __) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t == _tab ? Colors.white : kSurface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _labels[t]!,
                        style: TextStyle(
                          color: t == _tab ? Colors.black : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (hasCats)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: PopupMenuButton<String>(
                tooltip: 'Kategori seç',
                onSelected: (v) => setState(() => _cat[_tab] = v),
                itemBuilder: (_) => [
                  const PopupMenuItem<String>(value: 'all', child: Text('Tümü')),
                  for (final c in cats)
                    PopupMenuItem<String>(value: c.id, child: Text(c.name)),
                ],
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 220),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  height: 36,
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Kategori: $catName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _content() {
    switch (_tab) {
      case HomeTab.live:
        return _liveContent();
      case HomeTab.movies:
        return _moviesContent();
      case HomeTab.series:
        return _seriesContent();
      case HomeTab.favs:
        return _favsContent();
      case HomeTab.resume:
        return _resumeContent();
    }
  }

  Widget _empty(String t) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(t,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70)),
        ),
      );

  Widget _loading() => const Center(child: CircularProgressIndicator());

  // ----- Canlı TV -----

  Widget _liveContent() {
    if (_catalog.channels.isEmpty) {
      if (_catalog.error != null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_catalog.error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                  onPressed: _catalog.load, child: const Text('Tekrar dene')),
            ],
          ),
        );
      }
      return _loading();
    }
    final q = normalizeText(_query.trim());
    final cat = _cat[HomeTab.live]!;
    final List<Channel> list;
    if (q.isNotEmpty) {
      list = _catalog.channels.where((c) => c.search.contains(q)).toList();
    } else if (cat == 'all') {
      list = _catalog.channels;
    } else {
      list = _catalog.channels.where((c) => c.categoryId == cat).toList();
    }
    if (list.isEmpty) return _empty('Sonuç bulunamadı');
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: _liveGrid,
      itemCount: list.length,
      itemBuilder: (_, i) {
        final c = list[i];
        final key = 'live:${c.id}';
        return LiveCard(
          logo: c.logo,
          name: c.name,
          fav: _store.isFav(key),
          onTap: () => _playChannels(list, i),
          onFav: () => _store.toggleFav(key),
        );
      },
    );
  }

  // ----- Filmler -----

  Widget _moviesContent() {
    if (_catalog.movies.isEmpty) {
      return _catalog.refreshing ? _loading() : _empty('Film bulunamadı.');
    }
    final q = normalizeText(_query.trim());
    final cat = _cat[HomeTab.movies]!;
    final List<Movie> list;
    if (q.isNotEmpty) {
      list = _catalog.movies.where((m) => m.search.contains(q)).toList();
    } else if (cat == 'all') {
      list = _catalog.movies;
    } else {
      list = _catalog.movies.where((m) => m.categoryId == cat).toList();
    }
    if (list.isEmpty) return _empty('Sonuç bulunamadı');
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: _posterGrid,
      itemCount: list.length,
      itemBuilder: (_, i) => _movieCard(list[i]),
    );
  }

  Widget _movieCard(Movie m) {
    final key = 'movie:${m.id}';
    return MediaCard(
      image: m.poster,
      title: m.name,
      watch: _store.watchOf(key),
      fraction: _store.fractionOf(key),
      fav: _store.isFav(key),
      onTap: () => _playMovie(m),
      onFav: () => _store.toggleFav(key),
    );
  }

  // ----- Diziler -----

  Widget _seriesContent() {
    if (_catalog.series.isEmpty) {
      return _catalog.refreshing ? _loading() : _empty('Dizi bulunamadı.');
    }
    final q = normalizeText(_query.trim());
    final cat = _cat[HomeTab.series]!;
    final List<Series> list;
    if (q.isNotEmpty) {
      list = _catalog.series.where((s) => s.search.contains(q)).toList();
    } else if (cat == 'all') {
      list = _catalog.series;
    } else {
      list = _catalog.series.where((s) => s.categoryId == cat).toList();
    }
    if (list.isEmpty) return _empty('Sonuç bulunamadı');
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: _posterGrid,
      itemCount: list.length,
      itemBuilder: (_, i) => _seriesCard(list[i]),
    );
  }

  Widget _seriesCard(Series s) {
    final key = 'series:${s.id}';
    return MediaCard(
      image: s.cover,
      title: s.name,
      fav: _store.isFav(key),
      onTap: () => _openSeries(s),
      onFav: () => _store.toggleFav(key),
    );
  }

  // ----- Favoriler -----

  Widget _favsContent() {
    final favs = _store.favs;
    final live = <Channel>[
      for (final k in favs)
        if (k.startsWith('live:'))
          if (_catalog.channelById[int.tryParse(k.substring(5)) ?? -1] != null)
            _catalog.channelById[int.tryParse(k.substring(5)) ?? -1]!,
    ];
    final movies = <Movie>[
      for (final k in favs)
        if (k.startsWith('movie:'))
          if (_catalog.movieById[int.tryParse(k.substring(6)) ?? -1] != null)
            _catalog.movieById[int.tryParse(k.substring(6)) ?? -1]!,
    ];
    final series = <Series>[
      for (final k in favs)
        if (k.startsWith('series:'))
          if (_catalog.seriesById[int.tryParse(k.substring(7)) ?? -1] != null)
            _catalog.seriesById[int.tryParse(k.substring(7)) ?? -1]!,
    ];
    final eps = <PlayItem>[
      for (final k in favs)
        if (k.startsWith('episode:'))
          if (_store.favSnaps[k] != null &&
              PlayItem.fromSnap(_client, _store.favSnaps[k]!) != null)
            PlayItem.fromSnap(_client, _store.favSnaps[k]!)!,
    ];

    final slivers = <Widget>[];
    void section(String title, int count, SliverGridDelegate d,
        Widget Function(int) build) {
      if (count == 0) return;
      slivers.add(SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(title,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ),
      ));
      slivers.add(SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid(
          gridDelegate: d,
          delegate: SliverChildBuilderDelegate((_, i) => build(i),
              childCount: count),
        ),
      ));
    }

    section('Canlı kanallar', live.length, _liveGrid, (i) {
      final c = live[i];
      final key = 'live:${c.id}';
      return LiveCard(
        logo: c.logo,
        name: c.name,
        fav: true,
        onTap: () => _playChannels(live, i),
        onFav: () => _store.toggleFav(key),
      );
    });
    section('Filmler', movies.length, _posterGrid, (i) => _movieCard(movies[i]));
    section(
        'Diziler', series.length, _posterGrid, (i) => _seriesCard(series[i]));
    section('Bölümler', eps.length, _wideGrid, (i) {
      final it = eps[i];
      return MediaCard(
        image: it.image,
        title: it.title,
        subtitle: it.subtitle,
        watch: _store.watchOf(it.key),
        fraction: _store.fractionOf(it.key),
        fav: true,
        onTap: () => _playItem(it),
        onFav: () => _store.toggleFav(it.key, snap: it.snap),
      );
    });

    if (slivers.isEmpty) {
      return _empty(
          'Henüz favorin yok. Kanal, film, dizi ve bölümlerdeki yıldıza dokun.');
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));
    return CustomScrollView(slivers: slivers);
  }

  // ----- Devam Et -----

  Widget _resumeContent() {
    final entries = _store.progress.entries
        .where((e) => _store.watchOf(e.key) == Watch.partial)
        .toList()
      ..sort((a, b) => b.value.ts.compareTo(a.value.ts));
    final items = <PlayItem>[
      for (final e in entries)
        if (PlayItem.fromSnap(_client, e.value.snap) != null)
          PlayItem.fromSnap(_client, e.value.snap)!,
    ];
    if (items.isEmpty) {
      return _empty('Yarım bıraktığın film veya bölüm yok.');
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: _wideGrid,
      itemCount: items.length,
      itemBuilder: (_, i) {
        final it = items[i];
        return MediaCard(
          image: it.image,
          title: it.title,
          subtitle: it.subtitle,
          watch: Watch.partial,
          fraction: _store.fractionOf(it.key),
          fav: _store.isFav(it.key),
          onTap: () => _playItem(it),
          onFav: () => _store.toggleFav(it.key, snap: it.snap),
        );
      },
    );
  }
}
