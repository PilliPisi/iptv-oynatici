import 'package:flutter/material.dart';

import '../catalog.dart';
import '../filtering.dart';
import '../meta.dart';
import '../perf.dart';
import '../media_widgets.dart';
import '../play_item.dart';
import '../star_loader.dart';
import '../updater.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';
import 'filter_dialog.dart';
import 'home_feed.dart';
import 'player_screen.dart';
import 'series_screen.dart';
import 'sidebar.dart';

enum HomeTab { home, live, movies, series, favs, resume }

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

  HomeTab _tab = HomeTab.home;
  final Map<HomeTab, String> _cat = {
    HomeTab.live: 'all',
    HomeTab.movies: 'all',
    HomeTab.series: 'all',
  };
  String _query = '';
  bool _sidebarOpen = true;

  late final MetaStore _meta = MetaStore(
    client: _catalog.client,
    cacheKey: widget.store.account!.cacheKey,
    tmdbKey: widget.store.tmdbKey,
  );
  bool _scanStarted = false;
  final Map<HomeTab, MediaFilter> _filters = {
    HomeTab.movies: MediaFilter(),
    HomeTab.series: MediaFilter(),
  };
  final Map<HomeTab, SortMode> _sorts = {
    HomeTab.movies: SortMode.none,
    HomeTab.series: SortMode.none,
  };
  // Filtre/sıralama açıkken ekranda gösterilen sonuç sayısı (önce 10, sonra +20).
  final Map<HomeTab, int> _shown = {
    HomeTab.movies: 10,
    HomeTab.series: 10,
  };
  String _liveSub = 'all';
  List<Channel>? _liveTagsFor;
  Map<int, Set<String>> _liveTags = {};
  Map<String, int> _liveSubCounts = {};
  List<Entry<Movie>>? _movieEntries;
  String _movieEntriesSig = '';
  List<Entry<Series>>? _seriesEntries;
  String _seriesEntriesSig = '';

  static const _labels = {
    HomeTab.home: 'Ana Sayfa',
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
    _meta.addListener(_onMeta);
    _meta.load();
    _catalog.load();
    // Açılışta yeni sürüm var mı diye bak (animasyon bittikten sonra).
    Future.delayed(const Duration(seconds: 8), () {
      if (mounted) checkForUpdate(context);
    });
  }

  void _onCatalog() {
    if (!mounted) return;
    setState(() {});
    if (!_scanStarted &&
        !_catalog.refreshing &&
        (_catalog.movies.isNotEmpty || _catalog.series.isNotEmpty)) {
      _scanStarted = true;
      // TV'de tarama, açılış ve gezinme akıcı olsun diye 90 sn sonra başlar.
      if (kLite) {
        Future.delayed(const Duration(seconds: 90), () {
          if (mounted) _meta.scan(_catalog);
        });
      } else {
        _meta.scan(_catalog);
      }
    }
  }

  DateTime _lastMetaUi = DateTime.fromMillisecondsSinceEpoch(0);

  void _onMeta() {
    if (!mounted) return;
    // Tarama sürerken arayüzü en fazla 8 saniyede bir yenile (donmasın).
    final now = DateTime.now();
    if (_meta.scanning &&
        now.difference(_lastMetaUi) < Duration(seconds: kLite ? 60 : 8)) {
      return;
    }
    _lastMetaUi = now;
    setState(() {});
  }

  @override
  void dispose() {
    _catalog.removeListener(_onCatalog);
    _meta.removeListener(_onMeta);
    _meta.dispose();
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
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF0B2A66),
                Color(0xFF0A1A44),
                Color(0xFF1B1658),
                Color(0xFF062B45),
                Color(0xFF050B1E),
              ],
              stops: [0.0, 0.3, 0.55, 0.8, 1.0],
            ),
          ),
          foregroundDecoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.9, -0.9),
              radius: 0.9,
              colors: [kAccent.withOpacity(0.18), Colors.transparent],
            ),
          ),
          child: SafeArea(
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
          const AybkMark(),
          const SizedBox(width: 16),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: TvField(child: TextField(
                  controller: _searchCtl,
                  enabled: canSearch,
                  onChanged: (v) => setState(() {
                    _query = v;
                    _shown[_tab] = 10;
                  }),
                  decoration: InputDecoration(
                    hintText: hint,
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                  ),
                )),
              ),
            ),
          ),
          if (_meta.scanning && _meta.total > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Tooltip(
                message: 'Film ve dizi bilgileri taranıyor',
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('Taranıyor ${_meta.done}/${_meta.total}',
                      style: const TextStyle(fontSize: 12)),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Güncellemeyi denetle',
            icon: const Icon(Icons.system_update_alt),
            onPressed: () => checkForUpdate(context, manual: true),
          ),
          IconButton(
            tooltip: 'Film ve dizi bilgileri (TMDB anahtarı)',
            icon: const Icon(Icons.tune),
            onPressed: _openMetaSettings,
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

  Future<void> _openMetaSettings() async {
    final key = await showMetaSettings(context, _store.tmdbKey, _meta);
    if (key == null || !mounted) return;
    await _store.saveTmdbKey(key);
    _meta.tmdbKey = key;
    if (!_meta.scanning) _meta.scan(_catalog);
  }

  Future<void> _openFilter(HomeTab t) async {
    final isMovie = t == HomeTab.movies;
    final list = isMovie ? _movieList() : _seriesList();
    final visible = list.where((e) => !e.hidden).toList();
    final res = await showDialog<MediaFilter>(
      context: context,
      builder: (_) => FilterDialog(
        initial: _filters[t]!,
        genres: _cached('g${isMovie ? 'm' : 's'}', () => buildGenreList(visible)),
        actors: _cached('a${isMovie ? 'm' : 's'}', () => buildActorIndex(visible)),
        directors:
            _cached('d${isMovie ? 'm' : 's'}', () => buildDirectorIndex(visible)),
        platforms: [
          for (final p in platformNames)
            if (visible.any((e) => e.platforms.contains(p))) p
        ],
        studios: [
          for (final p in studioNames)
            if (visible.any((e) => e.studios.contains(p))) p
        ],
        hasSub: visible.any((e) => e.sub),
        noun: isMovie ? 'film' : 'dizi',
        info: _meta.scanning
            ? 'Tarama sürüyor (${_meta.done}/${_meta.total}); sonuçlar tarama ilerledikçe çoğalır.'
            : 'Toplam ${visible.length} yapım. Türü bilinen: ${visible.where((e) => e.genres.isNotEmpty).length}, '
                'oyuncusu bilinen: ${visible.where((e) => e.cast.isNotEmpty).length}, '
                'yönetmeni bilinen: ${visible.where((e) => e.directors.isNotEmpty).length}.',
      ),
    );
    if (res != null && mounted) {
      setState(() {
        _filters[t] = res;
        _shown[t] = 10;
      });
    }
  }

  final Map<String, (String, dynamic)> _memo = {};
  T _cached<T>(String name, T Function() build) {
    final sig = '${_meta.version}|${_catalog.movies.length}|${_catalog.series.length}';
    final m = _memo[name];
    if (m != null && m.$1 == sig) return m.$2 as T;
    final v = build();
    _memo[name] = (sig, v);
    return v;
  }

  String _catName(List<ChannelCategory> cats, String id) {
    for (final c in cats) {
      if (c.id == id) return c.name;
    }
    return '';
  }

  List<Entry<Movie>> _movieList() {
    final sig =
        '${identityHashCode(_catalog.movies)}|${_catalog.movies.length}|${_meta.version}|${_catalog.movieCats.length}|${_store.trSub.length}';
    if (_movieEntries == null || sig != _movieEntriesSig) {
      final names = {for (final c in _catalog.movieCats) c.id: c.name};
      _movieEntries = [
        for (final m in _catalog.movies)
          movieEntry(m, _meta.of('m:${m.id}'), names[m.categoryId] ?? '',
              knownSub: _store.trSub.contains('movie:${m.id}')),
      ];
      _movieEntriesSig = sig;
    }
    return _movieEntries!;
  }

  List<Entry<Series>> _seriesList() {
    final sig =
        '${identityHashCode(_catalog.series)}|${_catalog.series.length}|${_meta.version}|${_catalog.seriesCats.length}|${_store.trSub.length}';
    if (_seriesEntries == null || sig != _seriesEntriesSig) {
      final names = {for (final c in _catalog.seriesCats) c.id: c.name};
      _seriesEntries = [
        for (final s in _catalog.series)
          seriesEntry(s, _meta.of('s:${s.id}'), names[s.categoryId] ?? '',
              knownSub: _store.trSub.contains('series:${s.id}')),
      ];
      _seriesEntriesSig = sig;
    }
    return _seriesEntries!;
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

    final canFilter = _tab == HomeTab.movies || _tab == HomeTab.series;
    final f = _filters[_tab];
    final sort = _sorts[_tab] ?? SortMode.none;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 56,
          child: Row(
            children: [
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  children: [
                    for (final t in HomeTab.values) ...[
                      GlassButton(
                        autofocus: t == HomeTab.home,
                        label: _labels[t]!,
                        selected: t == _tab,
                        onTap: () => _selectTab(t),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              if (canFilter) ...[
                GlassButton(
                  icon: Icons.filter_list,
                  label: f!.filterCount > 0
                      ? 'Filtre (${f.filterCount})'
                      : 'Filtre',
                  selected: f.active,
                  onTap: () => _openFilter(_tab),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<SortMode>(
                  tooltip: 'Sırala',
                  onSelected: (v) => setState(() {
                    _sorts[_tab] = v;
                    _shown[_tab] = 10;
                  }),
                  itemBuilder: (_) => [
                    for (final e in sortLabels.entries)
                      CheckedPopupMenuItem<SortMode>(
                        value: e.key,
                        checked: e.key == sort,
                        child: Text(e.value),
                      ),
                  ],
                  child: IgnorePointer(
                    child: GlassButton(
                      icon: Icons.sort,
                      label: sort == SortMode.none
                          ? 'Sırala'
                          : sortLabels[sort]!,
                      selected: sort != SortMode.none,
                      onTap: () {},
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (hasCats)
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: PopupMenuButton<String>(
                    tooltip: 'Kategori seç',
                    onSelected: (v) => setState(() {
                      _cat[_tab] = v;
                      _shown[_tab] = 10;
                    }),
                    itemBuilder: (_) => [
                      const PopupMenuItem<String>(
                          value: 'all', child: Text('Tümü')),
                      for (final c in cats)
                        PopupMenuItem<String>(
                            value: c.id, child: Text(c.name)),
                    ],
                    child: IgnorePointer(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: GlassButton(
                          icon: Icons.category_outlined,
                          label: catName,
                          onTap: () {},
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_tab == HomeTab.live) _liveSubRow(),
      ],
    );
  }

  // ----- Canlı TV alt kategorileri -----

  static const _liveSubs = <String, String>{
    'Spor': r'spor|sport|futbol|bein|nba|\bmac\b|football|\bfc\b|ligue|serie a|dazn|eurosport',
    'Haber': r'haber|news|nachrichten|\bcnn\b|\bntv\b|tgrt|bloomberg|euronews|\bbbc\b',
    'Ulusal': r'ulusal|trt ?1|\batv\b|kanal d|show ?tv|star ?tv|\bnow\b|tv ?8|kanal ?7|beyaz ?tv|tv ?100|halk ?tv|sozcu',
    'Yerel': r'yerel',
    'Müzik': r'muzik|music|\bmtv\b|kral|power ?(turk|tv)|dream ?turk|number ?one|\bnr1\b',
    'Sinema': r'sinema|cinema|film|movie|yesilcam',
    'Belgesel': r'belgesel|documentary|nat ?geo|national geographic|discovery|history|doku',
    'Çocuk': r'cocuk|kids|kinder|cartoon|minika|nick|disney',
    'Dini': r'dini|diyanet|islam|semerkand|hilal|kuran',
    'Eğitim': r'egitim|ders|\beba\b',
    'Yabancı': r'^(?!.*(turk|kktc))',
  };
  static final _liveSubRe = {
    for (final e in _liveSubs.entries) e.key: RegExp(e.value)
  };

  void _ensureLiveTags() {
    if (identical(_liveTagsFor, _catalog.channels)) return;
    _liveTagsFor = _catalog.channels;
    final cats = {for (final c in _catalog.liveCats) c.id: normalizeText(c.name)};
    final tags = <int, Set<String>>{};
    final counts = <String, int>{};
    for (final c in _catalog.channels) {
      final catN = cats[c.categoryId] ?? '';
      final nameN = c.search;
      final set = <String>{};
      for (final e in _liveSubRe.entries) {
        final hit = e.key == 'Yabancı'
            ? e.value.hasMatch(catN)
            : (e.value.hasMatch(catN) || e.value.hasMatch(nameN));
        if (hit) {
          set.add(e.key);
          counts[e.key] = (counts[e.key] ?? 0) + 1;
        }
      }
      tags[c.id] = set;
    }
    _liveTags = tags;
    _liveSubCounts = counts;
  }

  Widget _liveSubRow() {
    _ensureLiveTags();
    final names = [
      for (final k in _liveSubs.keys)
        if ((_liveSubCounts[k] ?? 0) > 0) k
    ];
    if (names.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 2, 16, 8),
        children: [
          for (final k in ['all', ...names]) ...[
            SubChip(
              label: k == 'all' ? 'Hepsi' : k,
              selected: _liveSub == k,
              onTap: () => setState(() => _liveSub = k),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _content() {
    switch (_tab) {
      case HomeTab.home:
        return _homeContent();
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

  Future<List<Episode>>? _homeEps;
  String _homeEpsKey = '';

  Widget _homeContent() {
    final favSeries = <int>{
      for (final k in _store.favs)
        if (k.startsWith('series:'))
          if (int.tryParse(k.substring(7)) != null) int.parse(k.substring(7)),
    };
    final ids = favSeries.toList()..sort();
    final key = '${ids.join(',')}|${_catalog.series.length}';
    if (key != _homeEpsKey) {
      _homeEpsKey = key;
      _homeEps = favSeries.isEmpty ? null : _catalog.newEpisodes(favSeries);
    }
    return HomeFeed(
      store: _store,
      catalog: _catalog,
      movieEntries: _catalog.movies.isEmpty ? const [] : _movieList(),
      epsFuture: _homeEps,
      hasFavSeries: favSeries.isNotEmpty,
      onMovie: _playMovie,
      onChannels: _playChannels,
      onEpisode: _playEpisode,
      onToggleFavMovie: (m) {
        _store.toggleFav('movie:${m.id}');
        setState(() {});
      },
      onAllMovies: () {
        _cat[HomeTab.movies] = 'all';
        _selectTab(HomeTab.movies);
      },
      onAllLive: () => _selectTab(HomeTab.live),
      onAllStandups: () {
        _cat[HomeTab.movies] = _catalog.standCat ?? 'all';
        _shown[HomeTab.movies] = 10;
        _selectTab(HomeTab.movies);
      },
    );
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
    _ensureLiveTags();
    final q = normalizeText(_query.trim());
    final cat = _cat[HomeTab.live]!;
    List<Channel> list;
    if (q.isNotEmpty) {
      list = _catalog.channels.where((c) => c.search.contains(q)).toList();
    } else if (cat == 'all') {
      list = _catalog.channels;
    } else {
      list = _catalog.channels.where((c) => c.categoryId == cat).toList();
    }
    if (_liveSub != 'all') {
      list = list
          .where((c) => _liveTags[c.id]?.contains(_liveSub) ?? false)
          .toList();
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

  Widget _banner(String text) => Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF3A2A12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.amber.withOpacity(0.6)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, color: Colors.amber),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(t,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      );

  Widget _moreButton(HomeTab t, int remaining) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        child: SizedBox(
          width: double.infinity,
          child: Pressable(
            radius: BorderRadius.circular(16),
            onTap: () => setState(() => _shown[t] = (_shown[t] ?? 10) + 20),
            builder: (_, __) => GlassBox(
              radius: BorderRadius.circular(16),
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.expand_more, color: Colors.white),
                  const SizedBox(width: 8),
                  Text('Daha fazla gör ($remaining sonuç daha)',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15)),
                ],
              ),
            ),
          ),
        ),
      );

  /// Filtre ya da sıralama açıkken: önce 10 sonuç, altta "Daha fazla gör".
  Widget _pagedResults<T>(
    HomeTab tab,
    List<Entry<T>> base,
    String noun,
    Widget Function(Entry<T>) card,
  ) {
    final f = _filters[tab]!;
    final r = applyFilter<T>(base, f, _sorts[tab] ?? SortMode.none);
    final total = r.together.length + r.rest.length;
    if (total == 0 && !r.noTogether) {
      if (_meta.scanning) {
        return StarLoader(
          sub: 'Kütüphane taranıyor (${_meta.done}/${_meta.total}). '
              'Uygun $noun bulundukça burada görünecek.',
        );
      }
      return _empty('Bu filtrelere uyan $noun bulunamadı.');
    }
    var budget = _shown[tab] ?? 10;
    final topT = r.together.take(budget).toList();
    budget -= topT.length;
    final topR = r.rest.take(budget < 0 ? 0 : budget).toList();
    final shown = topT.length + topR.length;

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(
            '$total sonuç${_meta.scanning ? ' (tarama sürüyor, çoğalabilir)' : ''}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
      ),
    ];
    void grid(List<Entry<T>> l) {
      slivers.add(SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid(
          gridDelegate: _posterGrid,
          delegate: SliverChildBuilderDelegate((_, i) => card(l[i]),
              childCount: l.length),
        ),
      ));
    }

    if (f.actors.length >= 2) {
      if (r.noTogether) {
        slivers.add(SliverToBoxAdapter(
            child: _banner('Birlikte oynadıkları bir $noun bulunamadı')));
      } else {
        slivers.add(SliverToBoxAdapter(
            child: _header('Birlikte oynadıkları (${r.together.length})')));
        grid(topT);
      }
      if (topR.isNotEmpty) {
        slivers.add(SliverToBoxAdapter(
            child: _header(
                'Seçili oyuncuların diğer yapımları (${r.rest.length})')));
        grid(topR);
      }
    } else {
      grid(topR.isEmpty ? topT : topR);
    }
    if (shown < total) {
      slivers.add(SliverToBoxAdapter(child: _moreButton(tab, total - shown)));
    } else if (_meta.scanning) {
      slivers.add(const SliverToBoxAdapter(
        child: SizedBox(
          height: 180,
          child: StarLoader(
              text: 'Daha fazla içerik taranıyor…'),
        ),
      ));
    } else {
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 24)));
    }
    return CustomScrollView(slivers: slivers);
  }

  String? _badge(double rating, bool imdb) {
    if (rating <= 0) return null;
    return imdb
        ? 'IMDb ${rating.toStringAsFixed(1)}'
        : '★ ${rating.toStringAsFixed(1)}';
  }

  Widget _moviesContent() {
    if (_catalog.movies.isEmpty) {
      return _catalog.refreshing ? _loading() : _empty('Film bulunamadı.');
    }
    final q = normalizeText(_query.trim());
    final cat = _cat[HomeTab.movies]!;
    final f = _filters[HomeTab.movies]!;
    final sorted = (_sorts[HomeTab.movies] ?? SortMode.none) != SortMode.none;
    var base = _movieList();
    if (q.isNotEmpty) {
      base = base.where((e) => e.item.search.contains(q)).toList();
    } else if (cat != 'all') {
      base = base.where((e) => e.item.categoryId == cat).toList();
    } else {
      base = base.where((e) => !e.hidden).toList();
    }
    Widget card(Entry<Movie> e) =>
        _movieCard(e.item, badge: _badge(e.rating, e.imdb));
    if (f.active || sorted) {
      return _pagedResults<Movie>(HomeTab.movies, base, 'film', card);
    }
    if (base.isEmpty) return _empty('Sonuç bulunamadı');
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: _posterGrid,
      itemCount: base.length,
      itemBuilder: (_, i) => card(base[i]),
    );
  }

  Widget _movieCard(Movie m, {String? badge}) {
    final key = 'movie:${m.id}';
    return MediaCard(
      image: m.poster,
      title: m.name,
      badge: badge,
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
    final f = _filters[HomeTab.series]!;
    final sorted = (_sorts[HomeTab.series] ?? SortMode.none) != SortMode.none;
    var base = _seriesList();
    if (q.isNotEmpty) {
      base = base.where((e) => e.item.search.contains(q)).toList();
    } else if (cat != 'all') {
      base = base.where((e) => e.item.categoryId == cat).toList();
    } else {
      base = base.where((e) => !e.hidden).toList();
    }
    Widget card(Entry<Series> e) =>
        _seriesCard(e.item, badge: _badge(e.rating, e.imdb));
    if (f.active || sorted) {
      return _pagedResults<Series>(HomeTab.series, base, 'dizi', card);
    }
    if (base.isEmpty) return _empty('Sonuç bulunamadı');
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: _posterGrid,
      itemCount: base.length,
      itemBuilder: (_, i) => card(base[i]),
    );
  }

  Widget _seriesCard(Series s, {String? badge}) {
    final key = 'series:${s.id}';
    return MediaCard(
      image: s.cover,
      title: s.name,
      badge: badge,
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
