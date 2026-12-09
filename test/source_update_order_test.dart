import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/catalog_page.dart';
import 'package:freescene/catalog/favorites.dart';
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
                onUseSource: (value, watch) async => used.add((value, watch)),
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

      // Starting the release acknowledges the covered event and removes both
      // the button and the title-level mark.
      await tester.tap(find.byKey(const ValueKey('source-update-tracker/e06')));
      await tester.pumpAndSettle();
      expect(used.single.$1.row.id, 'e06');
      expect(used.single.$2, isTrue);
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
