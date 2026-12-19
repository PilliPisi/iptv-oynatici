import 'package:flutter/material.dart';

import '../filtering.dart';
import '../meta.dart';
import '../theme.dart';
import '../xtream.dart';

/// Film ve dizi filtre penceresi. "Uygula" ile yeni filtreyi döndürür.
class FilterDialog extends StatefulWidget {
  final MediaFilter initial;
  final List<String> genres;
  final List<ActorCount> actors;
  final String noun; // 'film' ya da 'dizi'
  final String info;

  const FilterDialog({
    super.key,
    required this.initial,
    required this.genres,
    required this.actors,
    required this.noun,
    required this.info,
  });

  @override
  State<FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<FilterDialog> {
  late MediaFilter _f = widget.initial;
  TextEditingController? _actorCtl;

  void _addActor(String name) {
    if (_f.actors.length >= 3) return;
    if (_f.actors.map(normalizeText).contains(normalizeText(name))) return;
    setState(() => _f = _f.copyWith(actors: [..._f.actors, name]));
    WidgetsBinding.instance.addPostFrameCallback((_) => _actorCtl?.clear());
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF181818),
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Filtrele',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                children: [
                  _title('Tür'),
                  if (widget.genres.isEmpty)
                    const Text(
                      'Tür bilgisi henüz yok. Tarama bitince burada görünür.',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final g in widget.genres.take(40))
                          FilterChip(
                            label: Text(g),
                            selected: _f.genres.contains(g),
                            onSelected: (v) => setState(() {
                              final s = {..._f.genres};
                              v ? s.add(g) : s.remove(g);
                              _f = _f.copyWith(genres: s);
                            }),
                          ),
                      ],
                    ),
                  _title(
                      'IMDb puanı: en az ${_f.minRating.toStringAsFixed(1)} – en çok ${_f.maxRating.toStringAsFixed(1)}'),
                  RangeSlider(
                    values: RangeValues(_f.minRating, _f.maxRating),
                    min: 0,
                    max: 10,
                    divisions: 20,
                    labels: RangeLabels(_f.minRating.toStringAsFixed(1),
                        _f.maxRating.toStringAsFixed(1)),
                    onChanged: (v) => setState(() =>
                        _f = _f.copyWith(minRating: v.start, maxRating: v.end)),
                  ),
                  const Text(
                    'Puan aralığı seçilince, puanı bilinmeyen yapımlar listelenmez.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  _title('Dil'),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilterChip(
                        label: const Text('Türkçe Dublaj'),
                        selected: _f.dub,
                        onSelected: (v) =>
                            setState(() => _f = _f.copyWith(dub: v)),
                      ),
                      FilterChip(
                        label: const Text('Türkçe Altyazı'),
                        selected: _f.sub,
                        onSelected: (v) =>
                            setState(() => _f = _f.copyWith(sub: v)),
                      ),
                    ],
                  ),
                  const Text(
                    'Dil, yapımın adından ve kategorisinden anlaşılır.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  _title('Oyuncu (en fazla 3)'),
                  if (_f.actors.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final a in _f.actors)
                          InputChip(
                            label: Text(a),
                            onDeleted: () => setState(() => _f = _f.copyWith(
                                actors: _f.actors.where((x) => x != a).toList())),
                          ),
                      ],
                    ),
                  if (_f.actors.length < 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Autocomplete<ActorCount>(
                        displayStringForOption: (o) => o.name,
                        optionsBuilder: (v) {
                          final q = normalizeText(v.text.trim());
                          if (q.length < 2) return const Iterable<ActorCount>.empty();
                          return widget.actors
                              .where((a) => a.norm.contains(q))
                              .take(8);
                        },
                        onSelected: (o) => _addActor(o.name),
                        fieldViewBuilder: (ctx, ctl, focus, onSubmit) {
                          _actorCtl = ctl;
                          return TextField(
                            controller: ctl,
                            focusNode: focus,
                            decoration: const InputDecoration(
                              hintText: 'Oyuncu adı yaz (en az 2 harf)',
                              prefixIcon: Icon(Icons.person_search),
                              isDense: true,
                            ),
                          );
                        },
                      ),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('En fazla 3 oyuncu seçebilirsin.',
                          style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  if (_f.actors.length >= 2)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Birlikte oynadıkları ${widget.noun}ler en üstte gösterilir.',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12),
                      ),
                    ),
                  _title('Sıralama'),
                  DropdownButton<SortMode>(
                    value: _f.sort,
                    isExpanded: true,
                    dropdownColor: kSurface,
                    items: [
                      for (final e in sortLabels.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) =>
                        setState(() => _f = _f.copyWith(sort: v ?? SortMode.none)),
                  ),
                  const SizedBox(height: 16),
                  Text(widget.info,
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 16, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _f = const MediaFilter()),
                    child: const Text('Temizle'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(_f),
                    child: const Text('Uygula'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// TMDB anahtarı ve tarama durumu penceresi. Yeni anahtarı döndürür.
Future<String?> showMetaSettings(
    BuildContext context, String current, MetaStore meta) {
  final ctl = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF181818),
      title: const Text('Film ve dizi bilgileri'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'IMDb puanı ve tam oyuncu listesi için ücretsiz bir TMDB anahtarı gir. '
                'themoviedb.org sitesine ücretsiz üye ol, Ayarlar > API bölümünden anahtarı al. '
                'Anahtar girmezsen sadece sunucunun verdiği bilgiler kullanılır.',
                style: TextStyle(fontSize: 13, color: Colors.white70),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: ctl,
                decoration: const InputDecoration(
                  hintText: 'TMDB API anahtarı',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                meta.scanning
                    ? 'Tarama sürüyor: ${meta.done}/${meta.total}'
                    : 'Taranan: ${meta.data.length} yapım. Türü bilinen ${meta.withGenres}, '
                        'oyuncusu bilinen ${meta.withCast}, puanı bilinen ${meta.withRating} '
                        '(IMDb puanı: ${meta.imdbCount}).',
                style: const TextStyle(fontSize: 12, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Kapat')),
        FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()),
            child: const Text('Kaydet ve tara')),
      ],
    ),
  );
}
