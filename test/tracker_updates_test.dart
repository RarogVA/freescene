import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/favorites.dart';
import 'package:freescene/catalog/tracker_updates.dart';
import 'package:freescene/providers/demo.dart';

const tracker = SourceProvider('tracker');
const mirror = SourceProvider('mirror');
const series = CatalogTitle(
  id: 'dark',
  kind: CatalogKind.series,
  name: 'Тёмная материя',
  year: 2024,
);
const film = CatalogTitle(
  id: 'film',
  kind: CatalogKind.movies,
  name: 'Фильм',
  year: 2023,
);

CatalogSource release(
  String name, {
  String id = 'topic',
  SourceProvider provider = tracker,
}) => CatalogSource(
  row: SourceRow(
    id: id,
    provider: provider,
    title: name,
    watch: SourceKind.magnet,
    download: DownloadKind.magnet,
  ),
);

class Tracker extends DemoCatalog {
  List<CatalogSource> rows = [];
  bool offline = false;
  Set<SourceProvider> disabled = {};
  @override
  List<SourceProvider> providers(CatalogTitle title) => [tracker, mirror];
  @override
  Future<CatalogPage<CatalogSource>> providerSources(
    CatalogTitle title,
    SourceProvider provider, {
    int start = 0,
  }) async {
    if (offline || disabled.contains(provider)) {
      throw const SocketException('offline');
    }
    final matches = rows.where((r) => r.row.provider == provider).toList();
    // Exercise later pages, including updates to the same topic.
    return CatalogPage(
      items: matches.skip(start).take(1).toList(),
      total: matches.length,
      start: start,
    );
  }
}

TrackerUpdates monitor(
  Tracker repo,
  FavoritesController favorites,
  FavoritesController queue, {
  File? file,
  Set<SourceProvider>? trackers,
}) => TrackerUpdates(repo, favorites, queue, file: file)
  ..configure(trackers ?? {tracker})
  ..sync();

void main() {
  setUp(
    () => SourceProvider.register([
      const ProviderDescriptor(tracker, 'Tracker', torrentTracker: true),
      const ProviderDescriptor(mirror, 'Mirror', torrentTracker: true),
    ]),
  );

  test('first scan, offline, in-place episode updates and persisted acknowledgements', () async {
    final favorites = FavoritesController(), queue = FavoritesController();
    await favorites.toggle(series);
    await queue.toggle(series);
    final dir = await Directory.systemTemp.createTemp('tracker-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/updates.json');
    final repo = Tracker();
    final old = release('Тёмная материя (2015) S03E01', id: 'wrong');
    final original = release('S01E01-E05');
    repo.rows = [old, original];
    var updates = monitor(repo, favorites, queue, file: file);
    await updates.refresh();
    expect(updates.label(series, false), isNull);
    expect(updates.pendingEvents(series, original), isEmpty);
    final next = release('S01E01-E06');
    repo.rows = [old, next];
    await updates.refresh();
    expect(updates.label(series, false), 'Новая серия · S01E06');
    expect(updates.pendingEvents(series, next), {'S01E06'});
    expect(updates.pendingEvents(series, original), isEmpty);

    repo.offline = true;
    await updates.refresh();
    updates.dispose();
    updates = monitor(repo, favorites, queue, file: file);
    await updates.refresh();
    expect(updates.label(series, true), 'New episode · S01E06');
    expect(updates.pendingEvents(series, next), {'S01E06'});

    updates.acknowledge(series, updates.pendingEvents(series, next));
    repo.offline = false;
    repo.rows = [next, release('S01E06', id: 'dub')];
    await updates.refresh();
    expect(updates.label(series, true), isNull);
    updates.dispose();

    updates = monitor(repo, favorites, queue, file: file);
    final secondSeason = release('S02E01', id: 'new-season');
    repo.rows = [...repo.rows, secondSeason];
    await updates.refresh();
    expect(updates.label(series, false), 'Новый сезон · S02');
    expect(updates.pendingEvents(series, secondSeason), {'S02', 'S02E01'});
    updates.dispose();
    favorites.dispose();
    queue.dispose();
  });

  test('every new object must be opened before the title is cleared', () async {
    final favorites = FavoritesController(), queue = FavoritesController();
    await favorites.toggle(series);
    final repo = Tracker()..rows = [release('S01E01')];
    final updates = monitor(repo, favorites, queue);
    await updates.refresh();

    final before = release('S01E05', id: 'e05');
    final after = release('S01E06', id: 'e06');
    repo.rows = [release('S01E01'), before, after];
    await updates.refresh();
    expect(updates.label(series, false), 'Новая серия · S01E06');
    expect(updates.pendingEvents(series, before), {'S01E05'});
    expect(updates.pendingEvents(series, after), {'S01E06'});

    updates.acknowledge(series, updates.pendingEvents(series, before));
    expect(updates.label(series, false), 'Новая серия · S01E06');
    expect(updates.pendingEvents(series, before), isEmpty);
    expect(updates.pendingEvents(series, after), {'S01E06'});

    updates.acknowledge(series, updates.pendingEvents(series, after));
    expect(updates.label(series, false), isNull);
    expect(updates.pendingEvents(series, after), isEmpty);
    updates.dispose();
    favorites.dispose();
    queue.dispose();
  });

  test('duplicates of one release are acknowledged together', () async {
    final favorites = FavoritesController(), queue = FavoritesController();
    await favorites.toggle(series);
    final repo = Tracker()..rows = [release('S01E01')];
    final updates = monitor(
      repo,
      favorites,
      queue,
      trackers: {tracker, mirror},
    );
    await updates.refresh();

    final primary = release('S01E06', id: 'e06');
    final duplicate = release('S01E06', id: 'e06-mirror', provider: mirror);
    repo.rows = [release('S01E01'), primary, duplicate];
    await updates.refresh();
    expect(updates.label(series, false), 'Новая серия · S01E06');
    expect(updates.pendingEvents(series, primary), {'S01E06'});
    expect(updates.pendingEvents(series, duplicate), {'S01E06'});

    updates.acknowledge(series, updates.pendingEvents(series, duplicate));
    expect(updates.label(series, false), isNull);
    expect(updates.pendingEvents(series, primary), isEmpty);
    expect(updates.pendingEvents(series, duplicate), isEmpty);
    updates.dispose();
    favorites.dispose();
    queue.dispose();
  });

  test('a failed tracker preserves pending events and another tracker can still report updates', () async {
    final saved = FavoritesController(), queue = FavoritesController();
    await saved.toggle(series);
    final repo = Tracker()..rows = [release('S01E01')];
    final updates = monitor(repo, saved, queue, trackers: {tracker, mirror});
    await updates.refresh();

    repo.disabled = {tracker};
    final duplicate = release('S01E01', provider: mirror);
    final fresh = release('S01E02', provider: mirror, id: 'later');
    repo.rows = [duplicate, fresh];
    await updates.refresh();
    expect(updates.label(series, true), 'New episode · S01E02');

    repo.rows = [];
    await updates.refresh();
    expect(updates.label(series, true), isNotNull);
    updates.acknowledge(series, updates.pendingEvents(series, fresh));
    repo.disabled.clear();
    repo.rows = [release('S01E02')];
    await updates.refresh();
    expect(updates.label(series, true), isNull);
    updates.dispose();
    saved.dispose();
    queue.dispose();
  });

  test('film, season and episode labels stay compact on the action', () {
    final updates = TrackerUpdates(
      Tracker(),
      FavoritesController(),
      FavoritesController(),
    );
    addTearDown(updates.dispose);
    expect(updates.compactLabel({'S01E06'}, false), 'S01E06');
    expect(
      updates.actionTooltip({'S01E06'}, false),
      'Новая серия · S01E06 — смотреть',
    );
    expect(
      updates.actionTooltip({'S01E06'}, true),
      'New episode · S01E06 — watch',
    );
    expect(updates.compactLabel({'S02E01', 'S02'}, false), 'S02');
    expect(
      updates.actionTooltip({'S02'}, false),
      'Новый сезон · S02 — смотреть',
    );
    expect(updates.compactLabel({'film'}, false), 'Фильм');
    expect(
      updates.actionTooltip({'film'}, true),
      'Film appeared on trackers — watch',
    );
    expect(updates.compactLabel({}, false), isNull);
  });

  test(
    'pendingFirst keeps filtered order and moves unacknowledged releases up',
    () {
      final sources = [
        release('S01E05', id: 'a'),
        release('S01E06', id: 'b'),
        release('S01E07', id: 'c'),
        release('S01E06', id: 'd'),
      ];
      final updates = TrackerUpdates(
        Tracker(),
        FavoritesController(),
        FavoritesController(),
      );
      addTearDown(updates.dispose);
      expect(
        updates.pendingEvents(film, sources.first),
        isEmpty,
        reason: 'no history yet',
      );
      final ordered = pendingFirst(
        sources,
        (source) => source.row.id == 'b' || source.row.id == 'c'
            ? {'S01E06'}
            : <String>{},
      );
      expect(ordered.map((s) => s.row.id), ['b', 'c', 'a', 'd']);
      final filtered = pendingFirst(
        sources.where((s) => s.row.id != 'a').toList(),
        (source) => source.row.id == 'b' ? {'S01E06'} : <String>{},
      );
      expect(filtered.map((s) => s.row.id), ['b', 'c', 'd']);
    },
  );
}
