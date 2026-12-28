import '../domain/provider_display.dart';
import 'catalog_models.dart';
import 'source_metadata.dart';
import 'source_policy.dart';
import 'source_seasons.dart';
import 'tracker_updates.dart';

/// Disclosure buttons are separate list items, so a remote's OK still plays
/// the focused video. Keys survive reordering, filtering and pagination.
class SourceResultRow {
  SourceResultRow.video(CatalogSource value)
    : source = value,
      key = 'source-${value.row.provider.name}/${value.row.id}',
      expanded = false,
      _count = 0;
  SourceResultRow.disclosure(this.key, this._count, this.expanded)
    : source = null;

  final CatalogSource? source;
  final String key;
  final bool expanded;
  final int _count;

  String label(bool english) {
    if (key == 'similar') {
      if (expanded) return english ? 'Hide similar results' : 'Скрыть похожие';
      return english
          ? 'Show similar results ($_count)'
          : 'Показать похожие ($_count)';
    }
    if (expanded) return english ? 'Hide alternatives' : 'Скрыть варианты';
    return english ? 'More sources ($_count)' : 'Ещё варианты ($_count)';
  }
}

class SourceResults {
  const SourceResults(
    this.rows,
    this.matchedCount,
    this.uniqueCount,
    this.similarCount,
  );
  final List<SourceResultRow> rows;
  final int matchedCount, uniqueCount, similarCount;
}

final _btih = RegExp(
  r'^urn:btih:([0-9a-f]{40}|[0-9a-f]{64}|[a-z2-7]{32})$',
  caseSensitive: false,
);

/// Do not guess from a release name or size. A magnet can carry several xt
/// fields, so only accept an unambiguous torrent identity.
String? infoHash(Uri? uri) {
  if (uri == null || uri.scheme != 'magnet') return null;
  try {
    final hashes = <String>{
      for (final value in uri.queryParametersAll['xt'] ?? const <String>[])
        if (_btih.firstMatch(value)?[1] case final hash?) hash.toLowerCase(),
    };
    return hashes.length == 1 ? hashes.single : null;
  } on FormatException {
    return null;
  }
}

String? alternativeSourcesKey(CatalogSource source) {
  final hash = source.row.isTorrent ? infoHash(source.uri) : null;
  return hash == null ? null : 'duplicates-$hash';
}

final _cyrillicK = RegExp(r'(?<=\d)к');
String _normalize(String value) =>
    value.toLowerCase().replaceAll('ё', 'е').replaceAll(_cyrillicK, 'k');
final _words = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

bool _matches(CatalogSource source, List<String> words) {
  if (words.isEmpty) return true;
  final row = source.row;
  final text = _normalize(
    [
      row.title,
      providerDisplayLabel(row.provider),
      ?row.quality,
      ?compactQuality(row.quality),
      ?source.audio,
      ?source.channel,
    ].join(' '),
  ).replaceAll(_words, ' ');
  return words.every(
    (word) =>
        word.length == 1 ? ' $text '.contains(' $word ') : text.contains(word),
  );
}

Object _coverage(CatalogSource source) {
  final row = source.row;
  // The shortened display label can omit middle episodes of a list.
  if (source.episodes.isNotEmpty) {
    final list = (source.episodes.toList()..sort()).join('\n');
    return (row.season, row.episode, list);
  }
  if (source.seriesCoverage case final coverage?) return coverage.label;
  if (row.season != null && row.episode != null) return source.episodeLabel;
  // A provider can supply a season but leave the episode in the title.
  final inferred =
      SeriesCoverage.parse(row.title)?.label ??
      SeriesCoverage.episodeNumber(row.title)?.toString();
  if (row.season == null && row.episode == null) return inferred ?? '';
  return (row.season, row.episode, inferred);
}

bool _compatible(List<CatalogSource> group, bool series) {
  // Conflicting labels may represent different choices within the same pack.
  bool agrees(Object? Function(CatalogSource) read) =>
      group.map(read).whereType<Object>().toSet().length <= 1;
  return agrees((s) => s.row.sizeBytes) &&
      agrees((s) => compactQuality(s.row.quality) ?? s.row.quality) &&
      agrees((s) => s.audio == null ? null : _normalize(s.audio!.trim())) &&
      (!series || agrees(_coverage));
}

/// Filter before grouping. Provider cursors, counts, watched keys and launch
/// callbacks stay bound to the original rows, including expanded alternatives.
SourceResults sourceResults(
  List<CatalogSource> sources, {
  CatalogTitle? title,
  String query = '',
  Set<SourceProvider> hiddenProviders = const {},
  int? season,
  int? episode,
  TrackerUpdates? updates,
  Set<String> expanded = const {},
  bool series = false,
}) {
  final words = _normalize(query)
      .split(_words)
      .where((w) => w.isNotEmpty)
      .toList();
  final regular = <CatalogSource>[], similar = <CatalogSource>[];
  final groups = <String, List<CatalogSource>>{};
  final groupKeys = <CatalogSource, String>{};
  final pending = <CatalogSource>{};
  final matcher = title == null ? null : SourceMatcher(title);
  for (final source in sources) {
    final row = source.row;
    if (providerIsHidden(row.provider) ||
        hiddenProviders.contains(row.provider) ||
        !_matches(source, words) ||
        (season != null && !sourceMatchesSeason(source, season)) ||
        (episode != null &&
            !sourceEpisodes(source, season: season).contains(episode))) {
      continue;
    }
    if (matcher?.similar(source) == true) {
      similar.add(source);
      continue;
    }
    if (updates != null &&
        title != null &&
        updates.pendingEvents(title, source).isNotEmpty) {
      pending.add(source);
    } else {
      regular.add(source);
    }
    if (title?.kind != CatalogKind.games) {
      final key = alternativeSourcesKey(source);
      if (key == null) continue;
      groupKeys[source] = key;
      (groups[key] ??= []).add(source);
    }
  }

  final rows = <SourceResultRow>[];
  final seen = <String>{};
  var duplicates = 0;
  int rank(CatalogSource s) =>
      (pending.contains(s) ? 2 : 0) +
      (s.canWatch && (s.uri != null || s.topic != null) ? 1 : 0);
  for (final source in pending.followedBy(regular)) {
    final key = groupKeys[source];
    final group = groups[key];
    if (key == null || group == null || group.length == 1) {
      rows.add(SourceResultRow.video(source));
      continue;
    }
    if (!seen.add(key)) continue;
    if (!_compatible(group, series || title?.kind == CatalogKind.series)) {
      groups.remove(key);
      rows.add(SourceResultRow.video(source));
      continue;
    }
    final first = group.reduce((a, b) {
      final diff = rank(b) - rank(a);
      if (diff != 0) return diff > 0 ? b : a;
      return (b.row.visibleCounts.seeds ?? -1) >
              (a.row.visibleCounts.seeds ?? -1)
          ? b
          : a;
    });
    rows.add(SourceResultRow.video(first));
    rows.add(
      SourceResultRow.disclosure(key, group.length - 1, expanded.contains(key)),
    );
    duplicates += group.length - 1;
    if (expanded.contains(key)) {
      rows.addAll(group.where((s) => s != first).map(SourceResultRow.video));
    }
  }
  if (similar.isNotEmpty) {
    const key = 'similar';
    rows.add(
      SourceResultRow.disclosure(key, similar.length, expanded.contains(key)),
    );
    if (expanded.contains(key)) rows.addAll(similar.map(SourceResultRow.video));
  }
  final total = pending.length + regular.length + similar.length;
  return SourceResults(rows, total, total - duplicates, similar.length);
}
