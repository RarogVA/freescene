import 'catalog_models.dart';
import 'source_seasons.dart';

final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _apostrophes = RegExp("['’]");
String _words(String text) => text
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(_apostrophes, '')
    .replaceAll(_separators, ' ')
    .trim();

// Match whole words after normalization, including tags separated by "_".
// Keep the broader commentary rules specific to web video search results.
const _nounEnd = r'(?:а|у|ом|е|ы|ов|ам|ами|ах)?';
final _releaseExtras = RegExp('обзор|тизер|трейлер');
final _webExtras = RegExp(
  ' (?:(?:кино|видео|фильм)?(?:обзор|разбор|пересказ|отзыв)$_nounEnd|'
  '(?:тизер|трейлер)$_nounEnd|'
  r'(?:кино|видео)?(?:реакци|рецензи)(?:я|и|ю|ей|й|ям|ями|ях)|'
  r'(?:мнени|обсуждени)(?:е|я|ю|ем|и|й|ям|ями|ях)|'
  r'нарез(?:ка|ки|ку|кой|ок)|'
  r'разбираем|интервью|все грехи|стоит ли смотреть|что нужно знать перед|'
  r'объяснение концовки|за \d+ (?:мин|минуту|минуты|минут)|'
  r'reviews?|reactions?|opinions?|recaps?|breakdown|explained|trailers?|teasers?) ',
);

List<String> _aliases(CatalogTitle title) {
  final aliases = [title.name, ?title.englishName, ?title.originalName];
  return aliases.map(_words).where((name) => name.isNotEmpty).toSet().toList()
    ..sort((a, b) => b.length.compareTo(a.length));
}

String _withoutTitle(String text, List<String> names) {
  // Protect the complete title, not every occurrence of its individual words.
  // "Моё мнение о фильме Особое мнение" still has an extra "мнение".
  for (final name in names) {
    text = text.replaceFirst(' $name ', ' ');
  }
  return text;
}

bool _isExtra(SourceRow row, CatalogTitle? title) {
  final pattern = row.isTorrent ? _releaseExtras : _webExtras;
  final text = ' ${_words(row.title)} ';
  if (!pattern.hasMatch(text)) return false;
  return title == null ||
      pattern.hasMatch(_withoutTitle(text, _aliases(title)));
}

/// These rules apply to film/episode sources, not games or the trailer action.
/// A missing/nonpositive duration is unknown, rather than a short video.
bool includeCatalogSource(
  CatalogKind kind,
  CatalogSource source, {
  CatalogTitle? title,
}) {
  if (kind == CatalogKind.games) return true;
  final duration = source.row.durationSeconds;
  if (_isExtra(source.row, title)) return false;
  if (duration != null && duration > 0 && duration < 10 * 60) {
    final minutes = title?.runtimeMinutes;
    final shortWork = minutes != null && minutes > 0 && minutes <= 10;
    final explicitEpisode =
        kind == CatalogKind.series && inferredSourceEpisode(source) != null;
    if (source.row.isTorrent || !(shortWork || explicitEpisode)) return false;
  }
  return title == null || !_predatesPremiere(title, source.row);
}

final _dimensions = RegExp(r'\d{3,4}\s*[xх×]\s*\d{3,4}');
final _releaseMark = RegExp(
  r'(?<![\p{L}\p{N}])(?:(\d{2})[./-](\d{2})[./-])?((?:18|19|20)\d{2})(?:[-.](\d{2})[-.](\d{2}))?(?![\p{L}\p{N}])',
  unicode: true,
);

bool _predatesPremiere(CatalogTitle title, SourceRow row) {
  final premiere = title.premiere;
  final year = premiere?.year ?? title.year;
  if (year == null) return false;
  bool earlier(DateTime day) =>
      day.year < year ||
      (premiere != null &&
          day.isBefore(DateTime.utc(year, premiere.month, premiere.day)));
  // A web upload can be ruled out by its actual publication date. Keep
  // conflicting years in user-entered titles available under similar results.
  if (!row.isTorrent) {
    return row.publishedDate != null && earlier(row.publishedDate!);
  }
  if (row.releaseYear != null &&
      row.releaseYear! >= 1888 &&
      row.releaseYear! < year) {
    return true;
  }
  if ([row.releaseDate, row.publishedDate].whereType<DateTime>().any(earlier)) {
    return true;
  }

  // Remove the work's own name first, including numeric titles such as “1917”.
  var text = row.title.toLowerCase().replaceAll('ё', 'е');
  if (!_releaseMark.hasMatch(text)) return false;
  text = text.replaceAll(_dimensions, ' ');
  for (final name in [title.name, ?title.englishName, ?title.originalName]) {
    final words = name
        .toLowerCase()
        .replaceAll('ё', 'е')
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((s) => s.isNotEmpty)
        .map(RegExp.escape)
        .toList();
    if (words.isNotEmpty) {
      text = text.replaceFirst(
        RegExp(
          '(?<![\\p{L}\\p{N}])${words.join(r"[^\p{L}\p{N}]+")}(?![\\p{L}\\p{N}])',
          unicode: true,
        ),
        ' ',
      );
    }
  }
  for (final mark in _releaseMark.allMatches(text)) {
    final candidate = int.parse(mark[3]!);
    if (candidate < 1888) continue;
    final month = mark[2] ?? mark[4], day = mark[1] ?? mark[5];
    if (month != null && day != null) {
      final date = catalogDay('$candidate-$month-$day');
      if (date != null && earlier(date)) return true;
    } else if (candidate < year) {
      return true;
    }
  }
  return false;
}

final _seriesMark = RegExp(
  r' (?:сериал(?:ы)?|минисериал|сезон(?:а|ы|ов)?|сер(?:ия|ии|ий)|эпизод(?:ы|ов)?|'
  r'series|seasons?|episodes?|s\d{1,3}(?:e\d{1,4})?) ',
);
final _yearMark = RegExp(r' ((?:18|19|20)\d{2})(?= )');
final _formatNumbers = RegExp(
  r'\b(?:[2468]\s*[kк]|[257]\.[01]|(?:0|6|12|16|18)\s*\+)',
);
const _partWords = {
  'i': 1,
  'one': 1,
  'первая': 1,
  'ii': 2,
  'two': 2,
  'вторая': 2,
  'iii': 3,
  'three': 3,
  'третья': 3,
  'iv': 4,
  'four': 4,
  'четвертая': 4,
  'v': 5,
  'five': 5,
  'пятая': 5,
  'vi': 6,
  'six': 6,
  'шестая': 6,
  'vii': 7,
  'seven': 7,
  'седьмая': 7,
  'viii': 8,
  'eight': 8,
  'восьмая': 8,
  'ix': 9,
  'nine': 9,
  'девятая': 9,
  'x': 10,
  'ten': 10,
  'десятая': 10,
};
const _partPrefix = r'(?:часть|глава|part|chapter) ';
final _partNumber = '([1-9]|10|${_partWords.keys.join("|")})';
final _partSuffix = RegExp(' (?:$_partPrefix)?$_partNumber\$');
final _partMark = RegExp(' $_partPrefix$_partNumber(?= )');
final _barePart = RegExp(r'^([1-9]|10|ii|iii|iv|v|vi|vii|viii|ix|x) ');
int _number(String word) => _partWords[word] ?? int.parse(word);

/// A soft match only changes presentation. It never removes provider rows or
/// consumes a pagination cursor. Missing metadata is not evidence of a mismatch.
class SourceMatcher {
  SourceMatcher(this._title) : _names = _aliases(_title) {
    if (_title.kind != CatalogKind.movies) return;
    for (final name in _names) {
      final match = _partSuffix.firstMatch(name);
      if (match != null) {
        _part = _number(match[1]!);
        _stems.add(name.substring(0, match.start));
      } else {
        _stems.add(name);
      }
    }
  }

  final CatalogTitle _title;
  final List<String> _names;
  final _stems = <String>{};
  int _part = 1;

  bool similar(CatalogSource source) {
    final row = source.row;
    if (row.isTorrent || _title.kind == CatalogKind.games) return false;
    final movie = _title.kind == CatalogKind.movies;
    // A series may contain very short episodes, specials or entire seasons.
    final seconds = row.durationSeconds ?? 0;
    final runtime = (_title.runtimeMinutes ?? 0) * 60;
    if (movie &&
        seconds > 0 &&
        runtime > 0 &&
        (seconds < runtime * .75 || seconds > runtime * 1.35)) {
      return true;
    }

    final year = _title.year ?? _title.premiere?.year;
    if (!movie && year == null) return false;
    final cleaned = row.title
        .toLowerCase()
        .replaceAll(_dimensions, ' ')
        .replaceAll(_formatNumbers, ' ');
    final text = ' ${_words(cleaned)} ';
    final extra = _withoutTitle(text, _names);
    if (year != null) {
      // International release years occasionally differ by one. A series
      // can also run for many years after its premiere.
      bool wrongYear(int value) =>
          value >= 1888 && (value < year - 1 || (movie && value > year + 1));
      final release = row.releaseYear ?? row.releaseDate?.year;
      if (release != null && wrongYear(release)) return true;
      if (_yearMark.allMatches(extra).any((m) => wrongYear(int.parse(m[1]!)))) {
        return true;
      }
    }
    if (!movie) return false;
    if (row.season != null ||
        row.episode != null ||
        source.seriesCoverage != null ||
        (text != extra && _seriesMark.hasMatch(extra))) {
      return true;
    }
    if (_partMark.allMatches(extra).any((m) => _number(m[1]!) != _part)) {
      return true;
    }
    // A bare sequel number must immediately follow the work's name.
    for (final stem in _stems) {
      final start = text.indexOf(' $stem ');
      if (start < 0) continue;
      final mark = _barePart.firstMatch(
        text.substring(start + stem.length + 2),
      );
      if (mark != null && _number(mark[1]!) != _part) return true;
    }
    return false;
  }
}
