import 'meta.dart';
import 'xtream.dart';

enum SortMode { none, yearAsc, yearDesc, ratingDesc, addedDesc, nameAsc }

const sortLabels = <SortMode, String>{
  SortMode.none: 'Varsayılan',
  SortMode.yearAsc: 'Yıl: eskiden yeniye',
  SortMode.yearDesc: 'Yıl: yeniden eskiye',
  SortMode.ratingDesc: 'Puan: yüksekten düşüğe',
  SortMode.addedDesc: 'Eklenme: yeniden eskiye',
  SortMode.nameAsc: 'Ad: A\'dan Z\'ye',
};

/// Kullanıcının seçtiği filtreler.
class MediaFilter {
  final Set<String> genres;
  final double minRating;
  final double maxRating;
  final bool dub;
  final bool sub;
  final List<String> actors;
  final SortMode sort;

  const MediaFilter({
    this.genres = const {},
    this.minRating = 0,
    this.maxRating = 10,
    this.dub = false,
    this.sub = false,
    this.actors = const [],
    this.sort = SortMode.none,
  });

  bool get ratingActive => minRating > 0 || maxRating < 10;

  /// Sıralama dışındaki filtrelerin sayısı (düğmedeki rozet için).
  int get filterCount =>
      (genres.isNotEmpty ? 1 : 0) +
      (ratingActive ? 1 : 0) +
      (dub || sub ? 1 : 0) +
      (actors.isNotEmpty ? 1 : 0);

  bool get active => filterCount > 0 || sort != SortMode.none;

  MediaFilter copyWith({
    Set<String>? genres,
    double? minRating,
    double? maxRating,
    bool? dub,
    bool? sub,
    List<String>? actors,
    SortMode? sort,
  }) =>
      MediaFilter(
        genres: genres ?? this.genres,
        minRating: minRating ?? this.minRating,
        maxRating: maxRating ?? this.maxRating,
        dub: dub ?? this.dub,
        sub: sub ?? this.sub,
        actors: actors ?? this.actors,
        sort: sort ?? this.sort,
      );
}

/// Filtrelenecek tek bir film ya da dizi ve bilinen bilgileri.
class Entry<T> {
  final T item;
  final String key;
  final String name;
  final int added;
  final int year;
  final double rating;
  final bool imdb;
  final List<String> genres;
  final List<String> cast;
  final Set<String> castNorm;
  final bool dub;
  final bool sub;

  const Entry({
    required this.item,
    required this.key,
    required this.name,
    required this.added,
    required this.year,
    required this.rating,
    required this.imdb,
    required this.genres,
    required this.cast,
    required this.castNorm,
    required this.dub,
    required this.sub,
  });
}

final _dubRe = RegExp(r'dublaj|\btr[ ._\-]?dub|turkce ses');
final _subRe = RegExp(r'alt ?yazi|\btr[ ._\-]?sub|turkce alt');

/// Ad ve kategori adından Türkçe dublaj / altyazı olup olmadığını tahmin eder.
({bool dub, bool sub}) languageFlags(String name, String categoryName) {
  final t = normalizeText('$name $categoryName');
  return (dub: _dubRe.hasMatch(t), sub: _subRe.hasMatch(t));
}

Entry<Movie> movieEntry(Movie m, Meta? meta, String catName) {
  final lang = languageFlags(m.name, catName);
  final r = (meta != null && meta.rating > 0) ? meta.rating : m.rating;
  return Entry<Movie>(
    item: m,
    key: 'movie:${m.id}',
    name: m.name,
    added: m.added,
    year: (meta != null && meta.year > 0) ? meta.year : m.year,
    rating: r,
    imdb: meta?.imdb ?? false,
    genres: meta?.genres ?? const [],
    cast: meta?.cast ?? const [],
    castNorm: meta?.castNorm ?? const {},
    dub: lang.dub,
    sub: lang.sub,
  );
}

Entry<Series> seriesEntry(Series s, Meta? meta, String catName) {
  final lang = languageFlags(s.name, catName);
  final r = (meta != null && meta.rating > 0) ? meta.rating : s.rating;
  return Entry<Series>(
    item: s,
    key: 'series:${s.id}',
    name: s.name,
    added: s.added,
    year: (meta != null && meta.year > 0) ? meta.year : s.year,
    rating: r,
    imdb: meta?.imdb ?? false,
    genres: meta?.genres ?? const [],
    cast: meta?.cast ?? const [],
    castNorm: meta?.castNorm ?? const {},
    dub: lang.dub,
    sub: lang.sub,
  );
}

class FilterResult<T> {
  /// Seçili oyuncuların hepsinin birlikte oynadığı yapımlar (2+ oyuncu seçiliyse).
  final List<Entry<T>> together;

  /// Diğer sonuçlar.
  final List<Entry<T>> rest;

  /// 2+ oyuncu seçildi ama birlikte oynadıkları yapım yok.
  final bool noTogether;

  const FilterResult(this.together, this.rest, this.noTogether);
}

bool _passes<T>(Entry<T> e, MediaFilter f) {
  if (f.ratingActive) {
    if (e.rating <= 0 || e.rating < f.minRating || e.rating > f.maxRating) {
      return false;
    }
  }
  for (final g in f.genres) {
    if (!e.genres.contains(g)) return false;
  }
  if (f.dub || f.sub) {
    if (!((f.dub && e.dub) || (f.sub && e.sub))) return false;
  }
  return true;
}

List<Entry<T>> _sorted<T>(List<Entry<T>> l, SortMode s) {
  if (s == SortMode.none) return l;
  final out = List<Entry<T>>.of(l);
  // Bilgisi olmayanlar (0) her zaman sona gider.
  int known(num a, num b, bool asc) {
    if (a <= 0 && b <= 0) return 0;
    if (a <= 0) return 1;
    if (b <= 0) return -1;
    return asc ? a.compareTo(b) : b.compareTo(a);
  }

  switch (s) {
    case SortMode.yearAsc:
      out.sort((a, b) => known(a.year, b.year, true));
    case SortMode.yearDesc:
      out.sort((a, b) => known(a.year, b.year, false));
    case SortMode.ratingDesc:
      out.sort((a, b) => known(a.rating, b.rating, false));
    case SortMode.addedDesc:
      out.sort((a, b) => known(a.added, b.added, false));
    case SortMode.nameAsc:
      out.sort((a, b) => normalizeText(a.name).compareTo(normalizeText(b.name)));
    case SortMode.none:
      break;
  }
  return out;
}

FilterResult<T> applyFilter<T>(List<Entry<T>> base, MediaFilter f) {
  var list = base.where((e) => _passes(e, f)).toList();
  if (f.actors.isEmpty) {
    return FilterResult<T>(const [], _sorted(list, f.sort), false);
  }
  final names = f.actors.map(normalizeText).toList();
  bool hasAll(Entry<T> e) => names.every((n) => e.castNorm.contains(n));
  bool hasAny(Entry<T> e) => names.any((n) => e.castNorm.contains(n));
  if (names.length == 1) {
    list = list.where(hasAny).toList();
    return FilterResult<T>(const [], _sorted(list, f.sort), false);
  }
  final together = list.where(hasAll).toList();
  final rest = list.where((e) => hasAny(e) && !hasAll(e)).toList();
  return FilterResult<T>(
      _sorted(together, f.sort), _sorted(rest, f.sort), together.isEmpty);
}

/// Oyuncu adı önerileri için: ad -> kaç yapımda geçtiği.
class ActorCount {
  final String name;
  final String norm;
  final int count;
  const ActorCount(this.name, this.norm, this.count);
}

List<ActorCount> buildActorIndex<T>(List<Entry<T>> entries) {
  final names = <String, String>{};
  final counts = <String, int>{};
  for (final e in entries) {
    for (final n in e.cast) {
      final k = normalizeText(n);
      names.putIfAbsent(k, () => n);
      counts[k] = (counts[k] ?? 0) + 1;
    }
  }
  final out = [
    for (final k in counts.keys) ActorCount(names[k]!, k, counts[k]!),
  ]..sort((a, b) => b.count.compareTo(a.count));
  return out;
}

/// Tür listesi: en çok geçenden aza.
List<String> buildGenreList<T>(List<Entry<T>> entries) {
  final counts = <String, int>{};
  for (final e in entries) {
    for (final g in e.genres) {
      counts[g] = (counts[g] ?? 0) + 1;
    }
  }
  final keys = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return keys;
}
