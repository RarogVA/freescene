import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/catalog_page.dart';
import 'package:freescene/catalog/favorites.dart';
import 'package:freescene/catalog/release_playback.dart';
import 'package:freescene/catalog/tracker_updates.dart';
import 'package:freescene/providers/demo.dart';
import 'package:freescene/theme/freescene_theme.dart';

const tracker = SourceProvider('tracker');
const series = CatalogTitle(
  id: 'dark',
  kind: CatalogKind.series,
  name: 'Тёмная материя',
  year: 2024,
);

CatalogSource source(String id, String title, {int? season, int? episode}) =>
    CatalogSource(
      row: SourceRow(
        id: id,
        provider: tracker,
        title: title,
        watch: SourceKind.magnet,
        download: DownloadKind.magnet,
        season: season,
        episode: episode,
      ),
      uri: Uri.parse('magnet:?xt=urn:btih:$id'),
    );

class Tracker extends DemoCatalog {
  List<CatalogSource> rows = [];
  @override
  List<SourceProvider> providers(CatalogTitle title) => [tracker];
  @override
  Future<CatalogPage<CatalogSource>> providerSources(
    CatalogTitle title,
    SourceProvider provider, {
    int start = 0,
  }) async => CatalogPage(
    items: rows.skip(start).take(1).toList(),
    total: rows.length,
    start: start,
  );
}

void main() {
  setUp(
    () => SourceProvider.register([
      const ProviderDescriptor(tracker, 'Tracker', torrentTracker: true),
    ]),
  );

  test(
    'a cancelled or superseded launch cannot clear an episode pack',
    () async {
      final favorites = FavoritesController(), queue = FavoritesController();
      addTearDown(favorites.dispose);
      addTearDown(queue.dispose);
      await favorites.toggle(series);
      final repo = Tracker()..rows = [source('pack', 'S01E01-E05')];
      final updates = TrackerUpdates(repo, favorites, queue)
        ..configure({tracker})
        ..sync();
      addTearDown(updates.dispose);
      await updates.refresh();
      final pack = source('pack', 'S01E01-E07');
      final second = source('new', 'S02E01-E02');
      repo.rows = [pack, second];
      await updates.refresh();

      final playback = ReleasePlayback(updates);
      final cancelled = playback.begin(series, pack);
      playback.cancel();
      playback.started({'session': cancelled, 'file': 'S01E06.mp4'});
      final stale = playback.begin(series, pack);
      final session = playback.begin(series, pack);
      playback.started({'session': stale, 'file': 'S01E06.mp4'});
      playback.started({'session': session, 'file': 'S01E05.mp4'});
      playback.started({'session': session, 'file': '2x06.mp4'});
      playback.started({'session': session, 'file': 'S01E01-E07/unknown.mkv'});
      playback.started({'session': session, 'file': 'S01E01-E07.mkv'});
      expect(updates.pendingEvents(series, pack), {'S01E06', 'S01E07'});
      playback.started({'session': session, 'file': 'S01E01-E07/6 серия.mp4'});
      playback.started({'session': session, 'file': 'S01E06.mp4'});
      expect(updates.pendingEvents(series, pack), {'S01E07'});
      playback.started({'session': session, 'file': 'E07.mkv'});
      expect(updates.pendingEvents(series, pack), isEmpty);
      expect(updates.pendingEvents(series, second), {
        'S02',
        'S02E01',
        'S02E02',
      });
      final nextSession = playback.begin(series, second);
      playback.started({'session': nextSession, 'file': 'Сезон 2/02.mkv'});
      expect(updates.pendingEvents(series, second), {'S02E01'});
      playback.started({'session': nextSession, 'file': '2x01.mkv'});
      expect(updates.pendingEvents(series, second), isEmpty);
    },
  );

  test('movie badge survives a player opening without a first frame', () async {
    const film = CatalogTitle(
      id: 'movie',
      kind: CatalogKind.movies,
      name: 'Фильм',
      year: 2024,
    );
    final favorites = FavoritesController(), queue = FavoritesController();
    addTearDown(favorites.dispose);
    addTearDown(queue.dispose);
    await favorites.toggle(film);
    final repo = Tracker();
    final updates = TrackerUpdates(repo, favorites, queue)
      ..configure({tracker})
      ..sync();
    addTearDown(updates.dispose);
    await updates.refresh();
    final release = source('movie', 'Фильм (2024)');
    repo.rows = [release];
    await updates.refresh();
    final playback = ReleasePlayback(updates);
    final session = playback.begin(film, release);
    expect(updates.pendingEvents(film, release), {'film'});
    playback.started({'session': session, 'file': 'movie.mkv'});
    expect(updates.pendingEvents(film, release), isEmpty);
  });

  testWidgets(
    'unacknowledged releases stay on top, respect filters and clear after play',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final favorites = FavoritesController();
      final queue = FavoritesController();
      await favorites.toggle(series);

      final old = source('e05', 'S01E05', season: 1, episode: 5);
      final next = source('e06', 'S01E06', season: 1, episode: 6);
      final second = source('s02', 'S02E01', season: 2, episode: 1);
      final repo = Tracker()..rows = [old, second];
      final updates = TrackerUpdates(repo, favorites, queue)
        ..configure({tracker})
        ..sync();
      await updates.refresh();
      expect(updates.label(series, false), isNull);

      repo.rows = [old, next, second];
      await updates.refresh();
      expect(updates.label(series, false), 'Новая серия · S01E06');
      expect(updates.pendingEvents(series, next), {'S01E06'});
      expect(updates.pendingEvents(series, old), isEmpty);

      final used = <(CatalogSource, bool)>[];
      final playback = ReleasePlayback(updates);
      String? session;
      await tester.pumpWidget(
        MaterialApp(
          theme: FreeSceneTheme.create(true),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: updates,
              builder: (context, _) => SourceTable(
                key: const ValueKey('source-table'),
                title: series,
                updates: updates,
                english: false,
                game: false,
                series: true,
                sources: [old, next, second],
                onUseSource: (value, watch) async {
                  used.add((value, watch));
                  if (watch) session = playback.begin(series, value);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      double top(String id) =>
          tester.getTopLeft(find.byKey(ValueKey('source-tracker-$id'))).dy;
      expect(top('e06'), lessThan(top('e05')));
      expect(top('e05'), lessThan(top('s02')));
      expect(
        find.byKey(const ValueKey('source-update-tracker/e06')),
        findsOneWidget,
      );

      // A season filter hides releases from other seasons; the matching new
      // release keeps its place above the older one.
      await tester.tap(find.byKey(const ValueKey('source-season')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сезон 2').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('source-tracker-e06')), findsNothing);
      expect(find.byKey(const ValueKey('source-tracker-s02')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('source-season')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сезон 1').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('source-tracker-e06')), findsOneWidget);
      expect(top('e06'), lessThan(top('e05')));
      expect(find.byKey(const ValueKey('source-tracker-s02')), findsNothing);

      // Clearing the filter restores the complete section, new on top again.
      await tester.tap(find.byKey(const ValueKey('source-season')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Любой сезон').last);
      await tester.pumpAndSettle();
      expect(top('e06'), lessThan(top('e05')));
      expect(find.byKey(const ValueKey('source-tracker-s02')), findsOneWidget);

      // A search that excludes the new release hides it, clearing brings it back.
      await tester.enterText(
        find.byKey(const ValueKey('source-search')),
        'S01E05',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('source-tracker-e06')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('source-search-clear')));
      await tester.pumpAndSettle();
      expect(top('e06'), lessThan(top('e05')));

      // Returning from preparePlayer is not proof that playback started.
      await tester.tap(find.byKey(const ValueKey('source-update-tracker/e06')));
      await tester.pumpAndSettle();
      expect(used.single.$1.row.id, 'e06');
      expect(used.single.$2, isTrue);
      expect(updates.pendingEvents(series, next), {'S01E06'});
      playback.started({'session': session, 'file': 'episode.mp4'});
      await tester.pumpAndSettle();
      expect(updates.pendingEvents(series, next), isEmpty);
      expect(updates.label(series, false), isNull);
      expect(
        find.byKey(const ValueKey('source-update-tracker/e06')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      updates.dispose();
      favorites.dispose();
      queue.dispose();
    },
  );
}
