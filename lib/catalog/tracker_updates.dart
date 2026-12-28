import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../domain/provider_display.dart';
import 'catalog_models.dart';
import 'favorites.dart';
import 'source_policy.dart';
import 'source_seasons.dart';

Set<String> _coverage(CatalogTitle title, CatalogSource source) {
  if (!source.row.isTorrent) return {};
  if (title.kind == CatalogKind.movies) return {'film'};
  String number(int value) => value.toString().padLeft(2, '0');
  return {
    for (final season in sourceSeasons(source)) ...{
      'S${number(season)}',
      for (final episode in sourceEpisodes(source, season: season))
        'S${number(season)}E${number(episode)}',
    },
  };
}

/// Stable partition: sources with unacknowledged releases keep their relative
/// order and move above the rest. The caller applies its own filters first.
List<T> pendingFirst<T>(
  Iterable<T> items,
  Set<String> Function(T item) eventsFor,
) {
  final pending = <T>[], rest = <T>[];
  for (final item in items) {
    (eventsFor(item).isEmpty ? rest : pending).add(item);
  }
  return [...pending, ...rest];
}

class _TrackerHistory {
  _TrackerHistory(this.known, this.pending, this.byTracker);
  final Map<String, Set<String>> byTracker;
  final Set<String> known, pending;
  Map<String, Object> toJson() => {
    'known': known.toList(),
    'pending': pending.toList(),
    'trackers': {for (final e in byTracker.entries) e.key: e.value.toList()},
  };
}

/// One history per saved title, shared between the two collections. The scan
/// owns a separate repository so opening a card cannot cancel its page requests.
class TrackerUpdates extends ChangeNotifier {
  TrackerUpdates(
    this.repository,
    this.favorites,
    this.queue, {
    this.file,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  static const _interval = Duration(minutes: 15);
  final _nextScan = <(String, SourceProvider), DateTime>{};
  int _changes = 0;
  bool _badgesChanged = false;
  Timer? _batchTimer;
  final CatalogRepository repository;
  final FavoritesController favorites, queue;
  final File? file;
  final _history = <String, _TrackerHistory>{};
  Map<String, CatalogTitle> _titles = {};
  Set<SourceProvider> _trackers = {};
  Timer? _timer;
  Future<void>? _scan;
  bool _again = false, _disposed = false;
  int _generation = 0;
  late final Future<void> _ready = _restore();
  Future<void> _writes = Future.value();

  void configure(Set<SourceProvider> enabled) {
    final trackers = enabled
        .where(
          (p) => p.descriptor?.torrentTracker == true && !providerIsHidden(p),
        )
        .toSet();
    if (setEquals(_trackers, trackers)) return;
    _trackers = trackers;
    _nextScan.removeWhere((key, _) => !trackers.contains(key.$2));
    ++_generation;
    repository.configureProviders(trackers);
    _reschedule();
  }

  void sync() {
    if (!favorites.ready ||
        !queue.ready ||
        favorites.saving ||
        queue.saving ||
        favorites.loading ||
        queue.loading) {
      return;
    }
    final titles = {
      for (final t in [...favorites.titles, ...queue.titles])
        FavoritesController.key(t): t,
    };
    if (setEquals(_titles.keys.toSet(), titles.keys.toSet()) && _synced) {
      return;
    }
    _synced = true;
    _titles = titles;
    _nextScan.removeWhere((key, _) => !titles.containsKey(key.$1));
    ++_generation;
    _reschedule();
  }

  bool _synced = false;
  void _reschedule() {
    _again = true;
    unawaited(refresh(force: false));
  }

  Future<void> _restore() async {
    final path = file;
    if (path == null) return;
    try {
      final data = jsonDecode(await path.readAsString()) as Map;
      for (final entry in data.entries) {
        final row = entry.value;
        if (entry.key is String &&
            row is Map &&
            row['known'] is List &&
            row['pending'] is List) {
          _history[entry.key as String] = _TrackerHistory(
            (row['known'] as List).whereType<String>().toSet(),
            (row['pending'] as List).whereType<String>().toSet(),
            {
              if (row['trackers'] case final Map trackers)
                for (final e in trackers.entries)
                  if (e.key is String && e.value is List)
                    e.key as String: (e.value as List)
                        .whereType<String>()
                        .toSet(),
            },
          );
        }
      }
      if (!_disposed) notifyListeners();
    } on FileSystemException {
      /* First launch or an unavailable profile. */
    } on FormatException {
      /* Reestablish the baseline from the trackers. */
    } on TypeError {
      /* An older or invalid profile. */
    }
  }

  void _save() {
    final path = file;
    if (path == null) return;
    final contents = jsonEncode(_history);
    _writes = _writes
        .then((_) async {
          await path.parent.create(recursive: true);
          final tmp = File('${path.path}.tmp');
          await tmp.writeAsString(contents, flush: true);
          await tmp.rename(path.path);
        })
        .catchError((Object error) {
          debugPrint('Tracker history write failed: $error');
        });
  }

  // A manual refresh bypasses the cooldown. Foregrounding, timer ticks and
  // collection edits should only fetch new or stale title/tracker pairs.
  Future<void> refresh({bool force = true}) {
    if (_disposed) return Future.value();
    return _scan ??= _refresh(force).whenComplete(() {
      _scan = null;
      _timer?.cancel();
      if (_disposed || _titles.isEmpty || _trackers.isEmpty) return;
      final now = _now();
      final next = _nextScan.values.fold<DateTime?>(
        null,
        (earliest, time) =>
            earliest == null || time.isBefore(earliest) ? time : earliest,
      );
      // Avoid spinning while a collection is being restored or saved.
      final delay = next?.difference(now) ?? _interval;
      _timer = Timer(
        delay < const Duration(minutes: 1) ? const Duration(minutes: 1) : delay,
        () => refresh(force: false),
      );
    });
  }

  Future<Set<String>> _scanProvider(
    CatalogTitle title,
    SourceProvider provider,
    int generation,
  ) async {
    final current = <String>{};
    final ids = <String>{};
    var start = 0;
    while (!_disposed && generation == _generation) {
      final page = await repository.providerSources(
        title,
        provider,
        start: start,
      );
      var hasFreshRow = false;
      for (final source in page.items) {
        if (ids.add(source.row.id)) hasFreshRow = true;
        if (source.row.provider == provider &&
            includeCatalogSource(title.kind, source, title: title)) {
          current.addAll(_coverage(title, source));
        }
      }
      if (!page.hasMore) break;
      if (page.next <= start || (page.items.isNotEmpty && !hasFreshRow)) {
        throw const FormatException('Tracker repeated a result page');
      }
      start = page.next;
    }
    return current;
  }

  void _flushChanges() {
    if (_changes == 0) return;
    _changes = 0;
    _batchTimer?.cancel();
    _batchTimer = null;
    _save();
    if (!_disposed && _badgesChanged) notifyListeners();
    _badgesChanged = false;
  }

  Future<void> _refresh(bool force) async {
    await _ready;
    do {
      _again = false;
      if (_disposed ||
          !_synced ||
          !favorites.ready ||
          !queue.ready ||
          favorites.saving ||
          queue.saving ||
          favorites.loading ||
          queue.loading) {
        return;
      }
      final removed = _history.keys
          .where((key) => !_titles.containsKey(key))
          .toList();
      if (removed.isNotEmpty) {
        for (final key in removed) {
          _history.remove(key);
        }
        _changes++;
        _flushChanges();
      }
      final generation = _generation;
      final started = _now();
      if (_trackers.isEmpty) continue;
      for (final entry in _titles.entries) {
        if (_disposed || generation != _generation) break;
        final title = entry.value;
        final providers = repository
            .providers(title)
            .where(_trackers.contains)
            .toList();
        if (providers.isEmpty) continue;
        final history = _history[entry.key] ?? _TrackerHistory({}, {}, {});
        final additions = <String>{};
        final snapshots = <String, Set<String>>{};
        final due = <SourceProvider, DateTime>{};
        for (final provider in providers) {
          if (_disposed || generation != _generation) break;
          final next = _nextScan[(entry.key, provider)];
          if (!force && next != null && started.isBefore(next)) continue;
          try {
            final snapshot = await _scanProvider(title, provider, generation);
            // The start year says nothing about whether a series has ended.
            final archive =
                title.kind == CatalogKind.movies &&
                title.year != null &&
                title.year! < started.year - 1;
            due[provider] = started.add(
              archive ? const Duration(hours: 6) : _interval,
            );
            if (history.byTracker[provider.name]?.containsAll(snapshot) ==
                true) {
              continue;
            }
            snapshots[provider.name] = snapshot;
            if (history.byTracker.containsKey(provider.name)) {
              additions.addAll(snapshot.difference(history.known));
            }
          } catch (_) {
            // A failed tracker keeps its last successful snapshot.
            due[provider] = started.add(const Duration(minutes: 5));
          }
        }
        if (_disposed || generation != _generation) break;
        // Only commit cooldowns alongside complete, current-generation data.
        for (final deadline in due.entries) {
          _nextScan[(entry.key, deadline.key)] = deadline.value;
        }
        if (snapshots.isEmpty) continue;
        _history[entry.key] = history;
        history.pending.addAll(additions.difference(history.known));
        for (final snapshot in snapshots.entries) {
          (history.byTracker[snapshot.key] ??= {}).addAll(snapshot.value);
          history.known.addAll(snapshot.value);
        }
        if (history.pending.isNotEmpty) _badgesChanged = true;
        _batchTimer ??= Timer(const Duration(seconds: 5), _flushChanges);
        if (++_changes >= 25) _flushChanges();
      }
      _flushChanges();
      force = false;
      await _writes;
    } while (_again && !_disposed);
  }

  Set<String> _visiblePending(_TrackerHistory history) => {
    for (final event in history.pending)
      if (_trackers.any(
        (p) => history.byTracker[p.name]?.contains(event) == true,
      ))
        event,
  };

  String? _eventLabel(
    Set<String> pending,
    bool english, {
    bool compact = false,
  }) {
    if (pending.isEmpty) return null;
    if (pending.contains('film')) {
      return compact
          ? (english ? 'Film' : 'Фильм')
          : english
          ? 'Film appeared on trackers'
          : 'Фильм появился на трекерах';
    }
    final seasons = pending.where((s) => !s.contains('E')).toList()..sort();
    final event = seasons.isNotEmpty
        ? seasons.last
        : (pending.toList()..sort()).last;
    if (compact) return event;
    final label = seasons.isNotEmpty
        ? (english ? 'New season' : 'Новый сезон')
        : (english ? 'New episode' : 'Новая серия');
    return '$label · $event';
  }

  /// Releases inside the card that contain a still-unacknowledged event.
  /// Only events the title badge could show are considered, so a card never
  /// offers a button for a mark that is filtered out by disabled trackers.
  Set<String> pendingEvents(CatalogTitle title, CatalogSource source) {
    final history = _history[FavoritesController.key(title)];
    if (history == null ||
        history.pending.isEmpty ||
        !_trackers.contains(source.row.provider)) {
      return {};
    }
    return _coverage(title, source).intersection(_visiblePending(history));
  }

  String? label(CatalogTitle title, bool english) {
    final history = _history[FavoritesController.key(title)];
    if (history == null) return null;
    return _eventLabel(_visiblePending(history), english);
  }

  /// Compact event code for the per-release button: S01E06, S02 or Film.
  String? compactLabel(Set<String> events, bool english) =>
      _eventLabel(events, english, compact: true);

  /// Action description shared by the tooltip and accessibility semantics.
  String? actionTooltip(Set<String> events, bool english) {
    final text = _eventLabel(events, english);
    if (text == null) return null;
    return '$text — ${english ? 'watch' : 'смотреть'}';
  }

  void acknowledge(CatalogTitle title, Set<String> shown) {
    final history = _history[FavoritesController.key(title)];
    if (_disposed || history == null || shown.isEmpty) return;
    if (history.known.containsAll(shown) &&
        !shown.any(history.pending.contains)) {
      return;
    }
    history.known.addAll(shown);
    history.pending.removeAll(shown);
    _save();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _flushChanges();
    _timer?.cancel();
    repository.close();
    super.dispose();
  }
}
