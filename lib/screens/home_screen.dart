import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';
import 'player_screen.dart';

class HomeScreen extends StatefulWidget {
  final Store store;
  const HomeScreen({super.key, required this.store});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Channel> _all = [];
  List<ChannelCategory> _cats = [];
  Map<int, Channel> _byId = {};
  List<Channel> _visible = [];
  String _catId = 'all'; // 'all', 'fav', 'recent' veya kategori numarası
  String _query = '';
  bool _refreshing = false;
  String? _error;

  Account get _acc => widget.store.account!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = _acc.cacheKey;
    if (_all.isEmpty) {
      final c = await DiskCache.read('ch_$key');
      final g = await DiskCache.read('cat_$key');
      if (c != null && g != null) {
        try {
          final chs = await compute(parseChannels, c);
          final cts = await compute(parseCategories, g);
          if (!mounted) return;
          _apply(chs, cts);
        } catch (_) {}
      }
    }
    if (!mounted) return;
    setState(() {
      _refreshing = true;
      _error = null;
    });
    try {
      final client = XtreamClient(_acc);
      final bodies = await Future.wait([
        client.fetch('get_live_streams'),
        client.fetch('get_live_categories'),
      ]);
      final chs = await compute(parseChannels, bodies[0]);
      final cts = await compute(parseCategories, bodies[1]);
      if (!mounted) return;
      _apply(chs, cts);
      await DiskCache.write('ch_$key', bodies[0]);
      await DiskCache.write('cat_$key', bodies[1]);
    } catch (e) {
      if (mounted && _all.isEmpty) {
        setState(() => _error = 'Kanal listesi alınamadı. İnternetini ve giriş bilgilerini kontrol et.');
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _apply(List<Channel> chs, List<ChannelCategory> cts) {
    setState(() {
      _all = chs;
      _cats = cts;
      _byId = {for (final c in chs) c.id: c};
      _recompute();
    });
  }

  void _recompute() {
    final q = normalizeText(_query.trim());
    if (q.isNotEmpty) {
      _visible = _all.where((c) => c.search.contains(q)).toList();
    } else if (_catId == 'all') {
      _visible = _all;
    } else if (_catId == 'fav') {
      _visible = _all.where((c) => widget.store.isFav(c.id)).toList();
    } else if (_catId == 'recent') {
      _visible = widget.store.recents
          .map((id) => _byId[id])
          .whereType<Channel>()
          .toList();
    } else {
      _visible = _all.where((c) => c.categoryId == _catId).toList();
    }
  }

  Future<void> _open(int index) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        client: XtreamClient(_acc),
        store: widget.store,
        list: _visible,
        index: index,
      ),
    ));
    if (mounted) setState(_recompute);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            _categoryBar(),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(
        children: [
          const Text('IPTV',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(width: 16),
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() {
                _query = v;
                _recompute();
              }),
              decoration: const InputDecoration(
                hintText: 'Kanal ara',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          if (_refreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              tooltip: 'Listeyi yenile',
              icon: const Icon(Icons.refresh),
              onPressed: _load,
            ),
          IconButton(
            tooltip: 'Çıkış',
            icon: const Icon(Icons.logout),
            onPressed: () => widget.store.setAccount(null),
          ),
        ],
      ),
    );
  }

  Widget _categoryBar() {
    final items = <MapEntry<String, String>>[
      const MapEntry('all', 'Tümü'),
      const MapEntry('fav', '★ Favoriler'),
      const MapEntry('recent', 'Son izlenenler'),
      ..._cats.map((c) => MapEntry(c.id, c.name)),
    ];
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final it = items[i];
          final selected = _query.isEmpty && it.key == _catId;
          return Pressable(
            radius: BorderRadius.circular(20),
            onTap: () => setState(() {
              _catId = it.key;
              _query = '';
              _recompute();
            }),
            builder: (_, __) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? Colors.white : kSurface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                it.value,
                style: TextStyle(
                  color: selected ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _body() {
    if (_all.isEmpty) {
      if (_error != null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Tekrar dene')),
            ],
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    if (_visible.isEmpty) {
      return Center(
        child: Text(
          _query.isNotEmpty
              ? 'Sonuç bulunamadı'
              : _catId == 'fav'
                  ? 'Henüz favorin yok. Bir kanala uzun basarak ekleyebilirsin.'
                  : _catId == 'recent'
                      ? 'Henüz bir kanal izlemedin.'
                      : 'Bu kategoride kanal yok.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 1.05,
      ),
      itemCount: _visible.length,
      itemBuilder: (_, i) => _card(_visible[i], i),
    );
  }

  Widget _card(Channel c, int index) {
    final fav = widget.store.isFav(c.id);
    return Pressable(
      onTap: () => _open(index),
      onLongPress: () async {
        await widget.store.toggleFav(c.id);
        if (mounted) setState(_recompute);
      },
      builder: (_, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.all(14),
                    child: c.logo.isEmpty
                        ? _fallbackLogo(c)
                        : Image.network(
                            c.logo,
                            fit: BoxFit.contain,
                            cacheWidth: 240,
                            errorBuilder: (_, __, ___) => _fallbackLogo(c),
                          ),
                  ),
                ),
                if (fav)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: Icon(Icons.star, size: 18, color: Colors.amber),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            c.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _fallbackLogo(Channel c) => Center(
        child: Icon(Icons.live_tv, size: 36, color: Colors.white.withOpacity(0.35)),
      );
}
