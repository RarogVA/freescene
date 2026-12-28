import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_controller.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/source_policy.dart';

const provider = SourceProvider('fixture');
CatalogSource source(String id, {String? name, int? seconds}) => CatalogSource(
  row: SourceRow(
    id: id,
    provider: provider,
    title: name ?? 'Film $id',
    watch: SourceKind.direct,
    download: DownloadKind.file,
    durationSeconds: seconds,
  ),
);
CatalogTitle title(CatalogKind kind) =>
    CatalogTitle(id: 'title', kind: kind, name: 'Film');

class Pages extends CatalogRepository {
  final requests = <int>[];
  final pages = <int, CatalogPage<CatalogSource>>{};
  bool failNext = false;
  Completer<CatalogTitle>? delayedDetails;
  Completer<CatalogPage<CatalogSource>>? pending;
  @override
  List<SourceProvider> providers(CatalogTitle title) => [provider];
  @override
  Future<CatalogPage<CatalogTitle>> list(
    CatalogKind kind, {
    String search = '',
    CatalogFilter filter = const CatalogFilter(),
    int start = 0,
  }) async => CatalogPage(items: [], total: 0, start: start);
  @override
  Future<CatalogTitle> details(CatalogTitle title) async =>
      delayedDetails?.future ?? title;
  @override
  Future<CatalogPage<CatalogSource>> sources(
    CatalogTitle title, {
    int start = 0,
  }) async {
    requests.add(start);
    if (failNext && start > 0) {
      failNext = false;
      throw StateError('offline');
    }
    return pending?.future ?? pages[start]!;
  }
}

CatalogPage<CatalogSource> page(
  int start,
  List<CatalogSource> rows, {
  int? next,
  int total = 10,
}) => CatalogPage(
  items: rows,
  total: total,
  start: start,
  nextStart: next ?? start,
);
void main() {
  test(
    'late runtime and aliases restore valid sources without a second request',
    () async {
      final details = Completer<CatalogTitle>();
      final repo = Pages()
        ..delayedDetails = details
        ..pages[0] = page(0, [
          source('short', name: 'Film', seconds: 300),
          source('alias', name: 'Особое мнение'),
          source('reaction', name: 'Реакция на Особое мнение'),
          source('old', name: 'Film (1999)'),
        ], total: 4);
      final c = CatalogController(repo);
      addTearDown(c.dispose);
      final completion = c.open(title(CatalogKind.movies));
      await Future<void>.delayed(Duration.zero);
      expect(c.sources.map((s) => s.row.id), ['old']);
      expect(c.detailsLoading, isTrue);
      details.complete(
        title(CatalogKind.movies).copyWith(
          originalName: 'Особое мнение',
          runtimeMinutes: 5,
          year: 2024,
        ),
      );
      await completion;
      expect(c.sources.map((s) => s.row.id), ['short', 'alias', 'old']);
      expect(c.providerStates[provider]!.items, c.sources);
      expect(c.sourceTotal, 3);
      expect(repo.requests, [0]);
    },
  );

  for (final kind in [CatalogKind.movies, CatalogKind.series]) {
    test('$kind ignores commentary outside the complete title only', () {
      final selected = CatalogTitle(
        kind: kind,
        id: 'm',
        name: 'Особое мнение',
        englishName: 'Minority Report',
      );
      for (final watch in [SourceKind.direct, SourceKind.embed]) {
        bool accepts(String name, [CatalogTitle? work]) => includeCatalogSource(
          kind,
          CatalogSource(
            row: SourceRow(
              id: 'm',
              provider: provider,
              title: name,
              watch: watch,
              download: DownloadKind.unavailable,
              durationSeconds: 7200,
            ),
          ),
          title: work ?? selected,
        );
        for (final label in [
          'РЕАКЦИЯ на «Особое мнение»',
          'Особое мнение | с реакцией',
          'Моё мнение о фильме «Особое мнение»',
          'Особое мнение — мнение зрителя',
          'Особое мнение_кинообзор',
          'Особое мнение / разбор концовки',
          'Рецензия на Особое мнение',
          'Особое мнение за 15 минут',
          'Все грехи фильма «Особое мнение»',
          'Minority Report — пересказ сюжета',
          'Minority Report | movie REVIEW',
          'Minority Report | reaction',
        ]) {
          expect(accepts(label), isFalse, reason: label);
        }
        for (final label in [
          'Особое_МНЕНИЕ (2002) / Minority Report',
          '«Особое — мнение» S01E03',
          'Особое мнение • PreviewStudio • 1080p',
          'Особое мнение • неразборчивый',
        ]) {
          expect(accepts(label), isTrue, reason: label);
        }
        final other = CatalogTitle(
          id: '2',
          kind: kind,
          name: 'Цепная реакция',
          englishName: 'The Review',
          originalName: 'Обзор недели',
        );
        expect(accepts('Цепная реакция / The Review', other), isTrue);
        expect(accepts('Обзор недели — серия 2', other), isTrue);
        expect(accepts('Обзор недели — обзор', other), isFalse);
        expect(accepts('Реакция на «Цепная реакция»', other), isFalse);
      }
    });
  }

  test('commentary-only pages keep the cursor for the full episode', () async {
    final repo = Pages()
      ..pages[0] = page(
        0,
        [
          source('discussion', name: 'Film S01E02 — мнения'),
          source('reaction', name: 'Film S01E02 | реакции'),
        ],
        next: 30,
        total: 3,
      )
      ..pages[30] = page(30, [
        source('episode', name: 'Film S01E02'),
      ], total: 3);
    final c = CatalogController(repo);
    addTearDown(c.dispose);
    await c.open(title(CatalogKind.series));
    expect(repo.requests, [0, 30]);
    expect(c.sources.single.row.id, 'episode');
    expect(c.sourceTotal, 1);
  });

  test('exclude dates preceding a premiere while preserving numeric titles and dimensions', () {
    final selected = CatalogTitle(
      id: '1',
      kind: CatalogKind.series,
      name: 'Тёмная материя',
      englishName: 'Dark Matter',
      premiere: DateTime.utc(2024, 5, 8),
    );
    bool accepts(
      String name, {
      CatalogTitle? title,
      int? year,
      DateTime? published,
    }) => includeCatalogSource(
      CatalogKind.series,
      CatalogSource(
        row: SourceRow(
          id: 'r',
          provider: provider,
          title: name,
          releaseYear: year,
          publishedDate: published,
          watch: SourceKind.magnet,
          download: DownloadKind.magnet,
        ),
      ),
      title: title ?? selected,
    );
    expect(
      accepts('Dark Matter (2015) S03E01', published: DateTime.utc(2026)),
      isFalse,
    );
    expect(accepts('Dark Matter', year: 2015), isFalse);
    expect(accepts('Dark Matter 07.05.2024'), isFalse);
    expect(accepts('Dark Matter 2024-05-08'), isTrue);
    expect(accepts('Dark Matter 2024 S01E01 · 1920 x 1080'), isTrue);
    expect(accepts('Dark Matter S02E01 (2026)'), isTrue);
    expect(accepts('Dark Matter S01E01'), isTrue);
    expect(
      accepts(
        '1917 (2019)',
        title: const CatalogTitle(
          id: '2',
          kind: CatalogKind.movies,
          name: '1917',
          year: 2019,
        ),
      ),
      isTrue,
    );
  });

  for (final kind in [CatalogKind.movies, CatalogKind.series]) {
    test(
      '$kind excludes either short duration or forbidden title, independent of other metadata',
      () {
        for (final seconds in [1, 60, 599]) {
          expect(
            includeCatalogSource(kind, source('short', seconds: seconds)),
            isFalse,
          );
        }
        for (final seconds in [null, 0, 600, 601, 7200]) {
          expect(
            includeCatalogSource(kind, source('full', seconds: seconds)),
            isTrue,
          );
        }
        for (final name in [
          'Фильм: Обзор',
          'ОБЗОР фильма',
          'Кино_тИзЕр_2026',
          'Фильм — Трейлер №2',
          'Обзоры новых серий',
        ]) {
          for (final seconds in [null, 600, 7200]) {
            expect(
              includeCatalogSource(
                kind,
                source('clip', name: name, seconds: seconds),
              ),
              isFalse,
              reason: name,
            );
          }
        }
        expect(
          includeCatalogSource(
            kind,
            source('full', name: 'Фильм — серия 1', seconds: 600),
          ),
          isTrue,
        );
      },
    );
    test(
      '$kind filters initial pages and later pages without losing provider cursor or totals',
      () async {
        final repo = Pages();
        repo.pages[0] = page(
          0,
          [
            source('short', seconds: 599),
            source('review', name: 'Обзор фильма', seconds: 900),
          ],
          next: 20,
          total: 6,
        );
        repo.pages[20] = page(
          20,
          [source('exact', seconds: 600), source('unknown')],
          next: 40,
          total: 6,
        );
        repo.pages[40] = page(40, [
          source('teaser', name: 'Тизер'),
          source('long', seconds: 3600),
        ], total: 6);
        final c = CatalogController(repo);
        addTearDown(c.dispose);
        await c.open(title(kind));
        expect(repo.requests, [0, 20]);
        expect(c.sources.map((s) => s.row.id), ['exact', 'unknown']);
        expect(c.providerStates[provider]!.next, 40);
        expect(c.providerStates[provider]!.hasMore, isTrue);
        await c.loadMoreSources(provider);
        expect(c.sources.map((s) => s.row.id), ['exact', 'unknown', 'long']);
        expect(c.providerStates[provider]!.items, c.sources);
        expect(c.sourceTotal, 3);
        expect(c.moreSources, isFalse);
      },
    );
  }
  test('games are not filtered by video rules', () async {
    final rows = [source('game', name: 'Трейлер — обзор игры', seconds: 30)];
    final repo = Pages()..pages[0] = page(0, rows, total: 1);
    final c = CatalogController(repo);
    addTearDown(c.dispose);
    await c.open(title(CatalogKind.games));
    expect(c.sources, rows);
  });
  test(
    'repeated rejected page cannot loop, even with an advancing cursor',
    () async {
      final rows = [source('clip', seconds: 10)];
      final repo = Pages()
        ..pages[0] = page(0, rows, next: 10)
        ..pages[10] = page(10, rows, next: 20);
      final c = CatalogController(repo);
      addTearDown(c.dispose);
      await c.open(title(CatalogKind.movies));
      expect(repo.requests, [0, 10]);
      expect(c.sources, isEmpty);
      expect(c.moreSources, isFalse);
    },
  );
  test(
    'empty batches remain bounded and can continue on the next request',
    () async {
      final repo = Pages();
      for (var i = 0; i < 4; i++) {
        repo.pages[i * 10] = page(i * 10, [
          source('$i', seconds: 60),
        ], next: (i + 1) * 10);
      }
      repo.pages[40] = page(40, [source('film', seconds: 600)], total: 5);
      final c = CatalogController(repo);
      addTearDown(c.dispose);
      await c.open(title(CatalogKind.movies));
      expect(repo.requests, [0, 10, 20]);
      expect(c.moreSources, isTrue);
      await c.loadMoreSources(provider);
      expect(repo.requests, [0, 10, 20, 30, 40]);
      expect(c.sources.single.row.id, 'film');
    },
  );
  test(
    'failed page retries at its raw cursor after an excluded page',
    () async {
      final repo = Pages()
        ..failNext = true
        ..pages[0] = page(0, [source('short', seconds: 5)], next: 20)
        ..pages[20] = page(20, [source('film', seconds: 600)], total: 2);
      final c = CatalogController(repo);
      addTearDown(c.dispose);
      await c.open(title(CatalogKind.series));
      expect(c.sourcesError, isNotNull);
      expect(c.providerStates[provider]!.next, 20);
      await c.loadMoreSources(provider);
      expect(repo.requests, [0, 20, 20]);
      expect(c.sources.single.row.id, 'film');
      expect(c.sourcesError, isNull);
    },
  );
  test(
    'late results after leaving details do not start another request',
    () async {
      final repo = Pages()..pending = Completer<CatalogPage<CatalogSource>>();
      final c = CatalogController(repo);
      addTearDown(c.dispose);
      final opening = c.open(title(CatalogKind.movies));
      c.back();
      repo.pending!.complete(page(0, [source('short', seconds: 5)], next: 20));
      await opening;
      expect(repo.requests, [0]);
      expect(c.sources, isEmpty);
    },
  );
}
