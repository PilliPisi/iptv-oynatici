import 'meta.dart';
import 'xtream.dart';

enum SortMode { none, yearAsc, yearDesc, ratingDesc, addedDesc, nameAsc }

const sortLabels = <SortMode, String>{
  SortMode.none: 'Varsayılan (yeniden eskiye)',
  SortMode.yearAsc: 'Yıl: eskiden yeniye',
  SortMode.yearDesc: 'Yıl: yeniden eskiye',
  SortMode.ratingDesc: 'Puan: yüksekten düşüğe',
  SortMode.addedDesc: 'Eklenme: yeniden eskiye',
  SortMode.nameAsc: 'Ad: A\'dan Z\'ye',
};

const kYearMin = 1950;
final int kYearMax = DateTime.now().year;

/// Kullanıcının seçtiği filtreler (sıralama ayrıdır).
class MediaFilter {
  final Set<String> genres;
  final double minRating;
  final double maxRating;
  final int yearMin;
  final int yearMax;
  final bool dub;
  final bool sub;
  final bool yerli;
  final bool yabanci;
  final List<String> actors;
  final List<String> directors;
  final Set<String> platforms;
  final Set<String> studios;

  MediaFilter({
    this.genres = const {},
    this.minRating = 0,
    this.maxRating = 10,
    int? yearMin,
    int? yearMax,
    this.dub = false,
    this.sub = false,
    this.yerli = false,
    this.yabanci = false,
    this.actors = const [],
    this.directors = const [],
    this.platforms = const {},
    this.studios = const {},
  })  : yearMin = yearMin ?? kYearMin,
        yearMax = yearMax ?? DateTime.now().year;

  bool get ratingActive => minRating > 0 || maxRating < 10;
  bool get yearActive => yearMin > kYearMin || yearMax < kYearMax;

  int get filterCount =>
      (genres.isNotEmpty ? 1 : 0) +
      (ratingActive ? 1 : 0) +
      (yearActive ? 1 : 0) +
      (dub || sub ? 1 : 0) +
      (yerli || yabanci ? 1 : 0) +
      (actors.isNotEmpty ? 1 : 0) +
      (directors.isNotEmpty ? 1 : 0) +
      (platforms.isNotEmpty ? 1 : 0) +
      (studios.isNotEmpty ? 1 : 0);

  bool get active => filterCount > 0;

  MediaFilter copyWith({
    Set<String>? genres,
    double? minRating,
    double? maxRating,
    int? yearMin,
    int? yearMax,
    bool? dub,
    bool? sub,
    bool? yerli,
    bool? yabanci,
    List<String>? actors,
    List<String>? directors,
    Set<String>? platforms,
    Set<String>? studios,
  }) =>
      MediaFilter(
        genres: genres ?? this.genres,
        minRating: minRating ?? this.minRating,
        maxRating: maxRating ?? this.maxRating,
        yearMin: yearMin ?? this.yearMin,
        yearMax: yearMax ?? this.yearMax,
        dub: dub ?? this.dub,
        sub: sub ?? this.sub,
        yerli: yerli ?? this.yerli,
        yabanci: yabanci ?? this.yabanci,
        actors: actors ?? this.actors,
        directors: directors ?? this.directors,
        platforms: platforms ?? this.platforms,
        studios: studios ?? this.studios,
      );
}

/// Filtrelenecek tek bir film ya da dizi ve bilinen bilgileri.
class Entry<T> {
  final T item;
  final String key;
  final String name;
  final String nameKey;
  final int added;
  final int year;
  final double rating;
  final bool imdb;
  final List<String> genres;
  final List<String> cast;
  final Set<String> castNorm;
  final Set<String> directorsNorm;
  final List<String> directors;
  final Set<String> platforms;
  final Set<String> studios;
  final bool dub;
  final bool sub;
  final bool yerli;
  final bool hidden; // yetişkin ya da dizi bölümü: filtre sonuçlarına girmez

  const Entry({
    required this.item,
    required this.key,
    required this.name,
    required this.nameKey,
    required this.added,
    required this.year,
    required this.rating,
    required this.imdb,
    required this.genres,
    required this.cast,
    required this.castNorm,
    required this.directors,
    required this.directorsNorm,
    required this.platforms,
    required this.studios,
    required this.dub,
    required this.sub,
    required this.yerli,
    required this.hidden,
  });
}

final _dubRe = RegExp(r'dublaj|\btr[ ._\-]?dub|turkce ses|(^|[\s\-\(\[])tr[\)\]]?$');
final _subRe = RegExp(r'alt ?yazi|\btr[ ._\-]?sub|turkce alt');
final _foreignCatRe = RegExp(r'^(de|en|fr)/|^film ~');
final _turkOnlyRe = RegExp(
    r'yerli|yesilcam|kemal sunal|cakallarla|kutsal damacana|recep ivedik|turk kai|/dizi ~ tv|tv final|trt tabii|exxen|\bgain\b|puhu|turkcell|vodafone|guldur|survivor|cok guzel|eglence|tod/');
final _turkChar = RegExp(r'[çşğıİÇŞĞ]');

/// Yerli / yabancı, Türkçe dublaj ve altyazı tahmini. Bu sunucuda:
/// "YERLI", "TV FINAL", "EXXEN" gibi kategoriler Türk yapımı; "DE/", "EN/" kategorileri
/// yabancı; "(DUAL)" kategorileri ve adı "TR" ile biten yapımlar Türkçe dublajlı.
/// Altyazı bilgisi sunucuda yoktur; oynatılırken Türkçe altyazı parçası görülenler [knownSub] olur.
({bool dub, bool sub, bool yerli}) languageFlags(
    String name, String categoryName, List<String> cast, bool knownSub) {
  final n = normalizeText(name.trim());
  final c = normalizeText(categoryName);
  final foreignCat = _foreignCatRe.hasMatch(c);
  final turkCast = cast.where((x) => _turkChar.hasMatch(x)).length;
  final turkishCast = turkCast >= 2 || (cast.length <= 2 && turkCast >= 1);
  final yerli = !foreignCat && (_turkOnlyRe.hasMatch(c) || turkishCast);
  final dub = !yerli &&
      !foreignCat &&
      (c.startsWith('tr/') || c.contains('dual') || _dubRe.hasMatch(n));
  final sub = knownSub || _subRe.hasMatch(n) || _subRe.hasMatch(c);
  return (dub: dub, sub: sub, yerli: yerli);
}

const _platformPatterns = <String, String>{
  'Netflix': r'netflix',
  'Disney+': r'disney',
  'Amazon Prime': r'amazon|prime',
  'Apple TV+': r'apple',
  'HBO Max': r'\bhbo\b|blutv|hbo max',
  'Exxen': r'exxen',
  'Gain': r'\bgain\b',
  'TOD': r'\btod\b|beinconnect',
  'TRT Tabii': r'tabii',
  'Puhu': r'puhu',
  'Turkcell TV+': r'turkcell',
  'Paramount+': r'paramount',
  'Vodafone TV': r'vodafone',
};
const _studioPatterns = <String, String>{
  'Marvel': r'marvel',
  'DC': r'\bdc\b|dc comics|dc entertainment|dc films|dc studios|batman|superman',
  'Disney': r'walt disney|disney',
  'Pixar': r'pixar',
  'Lucasfilm / Star Wars': r'lucasfilm|star wars',
  'Warner Bros.': r'warner',
  'Universal': r'universal',
  'Paramount': r'paramount',
  'Sony / Columbia': r'sony|columbia',
  '20th Century': r'20th century',
  'DreamWorks': r'dreamworks',
  'Lionsgate': r'lionsgate',
  'A24': r'\ba24\b',
  'Legendary': r'legendary',
  'Blumhouse': r'blumhouse',
  'Netflix': r'netflix',
  'Amazon MGM': r'amazon|\bmgm\b|metro-goldwyn',
};
final _platformRe = {
  for (final e in _platformPatterns.entries) e.key: RegExp(e.value)
};
final _studioRe = {
  for (final e in _studioPatterns.entries) e.key: RegExp(e.value)
};
final List<String> platformNames = _platformPatterns.keys.toList();
final List<String> studioNames = _studioPatterns.keys.toList();

Set<String> _match(Map<String, RegExp> m, String text) =>
    {for (final e in m.entries) if (e.value.hasMatch(text)) e.key};

Entry<T> _entry<T>({
  required T item,
  required String key,
  required String name,
  required int added,
  required int fallbackYear,
  required double fallbackRating,
  required Meta? meta,
  required String catName,
  required bool hidden,
  required bool knownSub,
}) {
  final lang = languageFlags(name, catName, meta?.cast ?? const [], knownSub);
  final r = (meta != null && meta.rating > 0) ? meta.rating : fallbackRating;
  final nets = normalizeText('$catName ${meta?.networks.join(' ') ?? ''}');
  final stud = normalizeText(
      '$catName ${meta?.studios.join(' ') ?? ''} ${normalizeText(name)}');
  return Entry<T>(
    item: item,
    key: key,
    name: name,
    nameKey: normalizeText(name),
    added: added,
    year: (meta != null && meta.year > 0) ? meta.year : fallbackYear,
    rating: r,
    imdb: meta?.imdb ?? false,
    genres: meta?.genres ?? const [],
    cast: meta?.cast ?? const [],
    castNorm: meta?.castNorm ?? const {},
    directors: meta?.directors ?? const [],
    directorsNorm: {for (final d in meta?.directors ?? const <String>[]) normalizeText(d)},
    platforms: _match(_platformRe, nets),
    studios: _match(_studioRe, stud),
    dub: lang.dub,
    sub: lang.sub,
    yerli: lang.yerli,
    hidden: hidden,
  );
}

Entry<Movie> movieEntry(Movie m, Meta? meta, String catName,
        {bool knownSub = false}) =>
    _entry<Movie>(
      item: m,
      key: 'movie:${m.id}',
      name: m.name,
      added: m.added,
      fallbackYear: m.year,
      fallbackRating: m.rating,
      meta: meta,
      catName: catName,
      hidden: isAdultCat(catName) || isEpisodeCat(catName),
      knownSub: knownSub,
    );

Entry<Series> seriesEntry(Series s, Meta? meta, String catName,
        {bool knownSub = false}) =>
    _entry<Series>(
      item: s,
      key: 'series:${s.id}',
      name: s.name,
      added: s.added,
      fallbackYear: s.year,
      fallbackRating: s.rating,
      meta: meta,
      catName: catName,
      hidden: isAdultCat(catName),
      knownSub: knownSub,
    );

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
  if (e.hidden) return false;
  if (f.ratingActive) {
    if (e.rating <= 0 || e.rating < f.minRating || e.rating > f.maxRating) {
      return false;
    }
  }
  if (f.yearActive) {
    if (e.year <= 0 || e.year < f.yearMin || e.year > f.yearMax) return false;
  }
  for (final g in f.genres) {
    if (!e.genres.contains(g)) return false;
  }
  if (f.dub || f.sub) {
    if (!((f.dub && e.dub) || (f.sub && e.sub))) return false;
  }
  if (f.yerli != f.yabanci) {
    if (f.yerli && !e.yerli) return false;
    if (f.yabanci && e.yerli) return false;
  }
  if (f.platforms.isNotEmpty && !f.platforms.any(e.platforms.contains)) {
    return false;
  }
  if (f.studios.isNotEmpty && !f.studios.any(e.studios.contains)) {
    return false;
  }
  if (f.directors.isNotEmpty &&
      !f.directors.any((d) => e.directorsNorm.contains(normalizeText(d)))) {
    return false;
  }
  return true;
}

List<Entry<T>> sortEntries<T>(List<Entry<T>> l, SortMode s) {
  if (s == SortMode.none) s = SortMode.yearDesc; // varsayılan: yeniden eskiye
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
      out.sort((a, b) => a.nameKey.compareTo(b.nameKey));
    case SortMode.none:
      break;
  }
  return out;
}

FilterResult<T> applyFilter<T>(
    List<Entry<T>> base, MediaFilter f, SortMode sort) {
  var list = f.active ? base.where((e) => _passes(e, f)).toList() : base;
  if (f.actors.isEmpty) {
    return FilterResult<T>(const [], sortEntries(list, sort), false);
  }
  final names = f.actors.map(normalizeText).toList();
  bool hasAll(Entry<T> e) => names.every((n) => e.castNorm.contains(n));
  bool hasAny(Entry<T> e) => names.any((n) => e.castNorm.contains(n));
  if (names.length == 1) {
    list = list.where(hasAny).toList();
    return FilterResult<T>(const [], sortEntries(list, sort), false);
  }
  final together = list.where(hasAll).toList();
  final rest = list.where((e) => hasAny(e) && !hasAll(e)).toList();
  return FilterResult<T>(sortEntries(together, sort), sortEntries(rest, sort),
      together.isEmpty);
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
    if (e.hidden) continue;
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
    if (e.hidden) continue;
    for (final g in e.genres) {
      counts[g] = (counts[g] ?? 0) + 1;
    }
  }
  final keys = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return keys;
}

/// Yönetmen önerileri: ad -> kaç yapımda geçtiği.
List<ActorCount> buildDirectorIndex<T>(List<Entry<T>> entries) {
  final names = <String, String>{};
  final counts = <String, int>{};
  for (final e in entries) {
    if (e.hidden) continue;
    for (final n in e.directors) {
      final k = normalizeText(n);
      names.putIfAbsent(k, () => n);
      counts[k] = (counts[k] ?? 0) + 1;
    }
  }
  return [
    for (final k in counts.keys) ActorCount(names[k]!, k, counts[k]!),
  ]..sort((a, b) => b.count.compareTo(a.count));
}
