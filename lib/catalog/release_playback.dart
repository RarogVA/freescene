import 'catalog_models.dart';
import 'source_seasons.dart';
import 'tracker_updates.dart';

/// Matches native playback to the release selected at launch, even if the user
/// has since opened a different title or the tracker has discovered more files.
class ReleasePlayback {
  ReleasePlayback(this.updates);
  final TrackerUpdates? updates;

  static int _next = 0;
  String? _session;
  CatalogTitle? _title;
  Set<String> _pending = {};
  int? _season, _episode;

  String? begin(CatalogTitle? title, CatalogSource source) {
    cancel();
    if (title == null || updates == null) return null;
    _pending = updates!.pendingEvents(title, source).toSet();
    if (_pending.isEmpty) return null;
    _title = title;
    _season = sourceSeasons(source).singleOrNull;
    _episode = _season == null
        ? null
        : sourceEpisodes(source, season: _season).singleOrNull;
    return _session = (++_next).toString();
  }

  void cancel() {
    _session = null;
    _title = null;
    _pending = {};
  }

  void started(Object? arguments) {
    final title = _title;
    if (title == null ||
        arguments is! Map ||
        arguments['session'] != _session) {
      return;
    }
    final file = arguments['file'];
    if (file is! String || file.isEmpty) return;
    final events = _events(file).intersection(_pending);
    if (events.isEmpty) return;
    _pending.removeAll(events);
    if (_pending.isEmpty) cancel();
    updates!.acknowledge(title, events);
  }

  Set<String> _events(String file) {
    if (_pending.contains('film')) return {'film'};
    // A folder may describe a whole range. Only take an episode from the
    // selected filename, or from a release containing a single episode.
    final path = file.split(RegExp(r'[/\\]'));
    final name = path.last;
    final coverage = SeriesCoverage.parse(name);
    if (coverage != null &&
        (coverage.seasons.length > 1 ||
            coverage.episodesForSeason().length > 1)) {
      return {};
    }
    final compact = RegExp(
      r'(?<![a-z0-9])(?:(\d{1,3})x|e[ ._-]*)(\d{1,4})(?![a-z0-9]|-[e0-9])',
      caseSensitive: false,
    ).firstMatch(name);
    final season =
        coverage?.seasons.singleOrNull ??
        int.tryParse(compact?[1] ?? '') ??
        (path.length > 1
            ? SeriesCoverage.parse(path[path.length - 2])?.seasons.singleOrNull
            : null) ??
        _season;
    if (season == null) return {};
    final episode =
        SeriesCoverage.episodeNumber(name) ??
        int.tryParse(compact?[2] ?? '') ??
        int.tryParse(
          RegExp(r'^(\d{1,3})(?:[ ._]|$)').firstMatch(name)?[1] ?? '',
        ) ??
        _episode;
    String number(int value) => value.toString().padLeft(2, '0');
    final mark = 'S${number(season)}';
    return {mark, if (episode != null) '${mark}E${number(episode)}'};
  }
}
