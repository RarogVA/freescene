import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/catalog_page.dart';
import 'package:freescene/catalog/source_link_dialog.dart';
import 'package:freescene/catalog/source_policy.dart';
import 'package:freescene/catalog/source_results.dart';
import 'package:freescene/catalog/tracker_updates.dart';

const movie = CatalogTitle(
  id: 'm',
  name: 'Дюна',
  englishName: 'Dune',
  kind: CatalogKind.movies,
  year: 2021,
  runtimeMinutes: 155,
);
const series = CatalogTitle(
  id: 's',
  name: 'Тёмная материя',
  englishName: 'Dark Matter',
  kind: CatalogKind.series,
  year: 2024,
  runtimeMinutes: 45,
);
const alpha = SourceProvider('alpha'), beta = SourceProvider('beta');
const hash = 'fedcba9876543210fedcba9876543210fedcba98';
const uri = 'magnet:?xt=urn:btih:$hash';

CatalogSource video(
  String name, {
  SourceProvider provider = alpha,
  int? seconds,
  int? year,
  DateTime? published,
  int? episode,
  String? quality,
  String? channel,
  String? audio,
}) => CatalogSource(
  row: SourceRow(
    id: name,
    provider: provider,
    title: name,
    watch: SourceKind.embed,
    download: DownloadKind.unavailable,
    durationSeconds: seconds,
    releaseYear: year,
    publishedDate: published,
    episode: episode,
    quality: quality,
  ),
  audio: audio,
  channel: channel,
);

CatalogSource release(
  String id, {
  SourceProvider provider = alpha,
  String link = uri,
  String name = 'Дюна',
  String quality = '1080p',
  String audio = 'DUB',
  int size = 1234,
  int? seeds,
  int? season,
  bool restricted = false,
  List<String> episodes = const [],
}) => CatalogSource(
  row: SourceRow(
    id: id,
    provider: provider,
    title: name,
    watch: SourceKind.magnet,
    download: DownloadKind.magnet,
    quality: quality,
    sizeBytes: size,
    season: season,
    catalogueCounts: PeerCounts(seeds: seeds),
  ),
  uri: Uri.parse(link),
  audio: audio,
  episodes: episodes,
  restriction: restricted ? 'subscription' : null,
);

class _Updates extends Fake implements TrackerUpdates {
  @override
  Set<String> pendingEvents(CatalogTitle title, CatalogSource source) =>
      source.row.provider == beta ? {'film'} : {};
}

class _Links implements SourceLinkCatalog {
  @override
  Future<CatalogPage<CatalogSource>> fromLink(
    String link, {
    int start = 0,
  }) async => CatalogPage(
    items: [
      video('Shared'),
      video('Shared'),
      video('Shared', provider: beta),
    ],
    total: 3,
    start: start,
  );
  @override
  void close() {}
  @override
  void cancel() {}
}

void main() {
  test('film results keep sequels, shows, distant years and runtimes behind a disclosure', () {
    final exact = [
      video('Дюна / Dune: Part One (2021) 4K', seconds: 9327),
      video('Дюна 1 (2022) 1920 х 1080'),
      video('Дюна 4К 5.1', published: DateTime.utc(2025)),
      video('Дюна 18+', seconds: 0),
      video('Дюна 2020'),
    ];
    final other = [
      video('Дюна: Часть вторая'),
      video('Дюна. Глава III'),
      video('Фильм Дюна 2 фантастика'),
      video('Dune | Part Three'),
      video('Дюна: Пророчество · сезон 1 серия 2'),
      video('Dune S01E01'),
      video('Дюна мини-сериал'),
      video('Дюна 1984'),
      video('Дюна 10.02.2025'),
      video('Dune', year: 1984),
      video('Дюна', seconds: 3600),
      video('Dune UHD', seconds: 16400),
    ];
    final all = [...other, ...exact];
    for (final s in all) {
      expect(
        includeCatalogSource(movie.kind, s, title: movie),
        isTrue,
        reason: s.row.title,
      );
    }
    final result = sourceResults(all, title: movie);
    expect(result.rows.map((r) => r.source), [...exact, null]);
    expect(result.similarCount, other.length);
    final toggle = result.rows.last;
    expect(toggle.label(false), 'Показать похожие (${other.length})');
    final opened = sourceResults(all, title: movie, expanded: {toggle.key});
    expect(opened.rows.map((r) => r.source), [...exact, null, ...other]);
    expect(sourceResults(other, title: movie).rows.single.key, toggle.key);
    expect(
      includeCatalogSource(
        movie.kind,
        video('Дюна', published: DateTime.utc(2020)),
        title: movie,
      ),
      isFalse,
    );
  });

  test(
    'a number, sequel or series marker inside the selected title is protected',
    () {
      for (final (name, label) in [
        ('1917', '1917 (2019) 1920x1080'),
        ('Сезон охоты', 'Сезон охоты (2019)'),
        ('Дюна: Часть вторая', 'Дюна 2'),
        ('Dune Part Two', 'Dune Part II'),
        ('Дюна 2', 'Дюна: часть вторая'),
      ]) {
        final work = CatalogTitle(
          id: '2',
          kind: CatalogKind.movies,
          name: name,
          year: 2019,
        );
        expect(
          SourceMatcher(work).similar(video(label)),
          isFalse,
          reason: label,
        );
      }
    },
  );

  test(
    'series keep brief episodes, later seasons and long packs, not commentary',
    () {
      final episodes = [
        video('Тёмная материя S02E03 (2026)', seconds: 240),
        video('Dark Matter. Выпуск 4', seconds: 480),
        video('Dark Matter', episode: 2, seconds: 360),
        video('Тёмная материя 1 сезон все серии', seconds: 12000),
      ];
      for (final item in episodes) {
        expect(
          includeCatalogSource(series.kind, item, title: series),
          isTrue,
          reason: item.row.title,
        );
      }
      expect(sourceResults(episodes, title: series).similarCount, 0);
      expect(
        SourceMatcher(series).similar(video('Тёмная материя 2015')),
        isTrue,
      );
      expect(
        includeCatalogSource(
          series.kind,
          video('Dark Matter S01E01 — обзор', seconds: 300),
          title: series,
        ),
        isFalse,
      );
      expect(
        includeCatalogSource(
          series.kind,
          video('Dark Matter', seconds: 300),
          title: series,
        ),
        isFalse,
      );
      expect(
        includeCatalogSource(
          movie.kind,
          video('Дюна', seconds: 300),
          title: movie.copyWith(runtimeMinutes: 5),
        ),
        isTrue,
      );
    },
  );

  test('query tokens can span title, quality, provider, channel and audio', () {
    final selected = video(
      'Тёмная_материя',
      quality: '3840x2160',
      channel: 'Канал',
      audio: 'Дубляж',
    );
    for (final quality in ['4k', '4К']) {
      expect(
        sourceResults([
          selected,
          video('Темная материя'),
        ], query: 'ДУБЛ канал $quality alpha темная').rows.single.source,
        selected,
      );
    }
    expect(
      sourceResults([selected], query: 'канал', hiddenProviders: {alpha}).rows,
      isEmpty,
    );
    expect(
      sourceResults([
        video('Source a'),
        video('Source c'),
      ], query: 'SOURCE C').rows.single.source!.row.title,
      'Source c',
    );
  });

  test('only an unambiguous magnet identity groups providers, preserving original rows', () {
    final a = release('one', seeds: 2);
    final b = release(
      'one',
      provider: beta,
      seeds: 6,
      link: 'magnet:?dn=X&xt=URN%3ABTIH%3A${hash.toUpperCase()}',
    );
    final result = sourceResults([a, b]);
    expect(result.matchedCount, 2);
    expect(result.uniqueCount, 1);
    expect(result.rows.first.source, same(b));
    final key = result.rows.last.key;
    expect(sourceResults([a, b], expanded: {key}).rows.map((r) => r.source), [
      b,
      null,
      a,
    ]);
    expect(sourceResults([a, b], query: 'alpha').rows.single.source, a);
    expect(
      sourceResults([a, b], hiddenProviders: {beta}).rows.single.source,
      a,
    );
    expect(
      sourceResults([a, release('x', seeds: 50, restricted: true)])
          .rows
          .first
          .source,
      a,
    );
    expect(
      sourceResults(
        [a, release('x', seeds: 1, provider: beta)],
        title: movie,
        updates: _Updates(),
      ).rows.first.source!.row.provider,
      beta,
    );
    expect(infoHash(Uri.parse('$uri&xt=urn:btih:${'0' * 40}')), isNull);
    expect(infoHash(Uri.parse('magnet:?xt=urn:btih:not-a-hash')), isNull);
    expect(
      infoHash(Uri.parse('https://example.test/?xt=urn:btih:$hash')),
      isNull,
    );
    expect(
      sourceResults([video('1917'), video('1917', provider: beta)]).uniqueCount,
      2,
    );
  });

  test('conflicting metadata, episode lists or packs remain separate', () {
    final a = release('a', name: 'S01E05');
    for (final other in [
      release('b', name: 'S01E05', quality: '720p'),
      release('b', name: 'S01E05', size: 1500),
      release('b', name: 'S01E05', audio: 'MVO'),
      release('b', name: 'S01E06'),
      release('b', name: 'S01E05-E11'),
      release('b', name: 'S02E05'),
      release('b', name: 'S01E05', link: 'https://example.test'),
    ]) {
      final results = sourceResults([a, other], title: series);
      expect(results.uniqueCount, 2);
      expect(results.rows.map((r) => r.source), [a, other]);
    }
    expect(
      sourceResults([
        release('a', season: 1, name: 'S01E05'),
        release('b', season: 1, name: 'S01E06'),
      ], title: series).uniqueCount,
      2,
    );
    expect(
      sourceResults([
        release('a', episodes: ['S01E01', 'S01E02', 'S01E04']),
        release('b', episodes: ['S01E01', 'S01E03', 'S01E04']),
      ], title: series).uniqueCount,
      2,
    );
    final filtered = sourceResults(
      [a, release('b', name: 'S02E05'), release('c', name: 'S01E05')],
      title: series,
      season: 1,
      episode: 5,
    );
    expect(filtered.matchedCount, 2);
    expect(filtered.uniqueCount, 1);
  });

  testWidgets(
    'desktop exposes alternatives and expands them after a failed launch',
    (tester) async {
      final a = release('a'), b = release('b', provider: beta);
      final played = <CatalogSource>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourceTable(
              english: false,
              game: false,
              series: false,
              title: movie,
              sources: [a, b, video('Дюна 2')],
              onUseSource: (source, watch) async {
                played.add(source);
                if (source == a) throw StateError('unavailable');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final second = find.byKey(const ValueKey('source-beta-b'));
      expect(find.text('Найдено: 3 / 3 · Уникальных: 2'), findsOneWidget);
      expect(second, findsNothing);
      await tester.tap(find.text('Ещё варианты (1)'));
      await tester.pumpAndSettle();
      expect(second, findsOneWidget);
      await tester.tap(find.text('Скрыть варианты'));
      await tester.pumpAndSettle();
      expect(second, findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      addTearDown(mouse.removePointer);
      for (final s in [a, b]) {
        final row = find.byKey(
          ValueKey('source-${s.row.provider.name}-${s.row.id}'),
        );
        expect(row, findsOneWidget);
        await mouse.moveTo(tester.getCenter(row));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            ValueKey('source-watch-${s.row.provider.name}/${s.row.id}'),
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(played, [a, b]);
      expect(find.text('Дюна 2'), findsNothing);
      await tester.tap(find.text('Показать похожие (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Дюна 2'), findsOneWidget);
    },
  );

  testWidgets('link results only deduplicate matching provider and id pairs', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SourceLinkDialog(english: true, catalog: _Links()),
        ),
      ),
    );
    await tester.tap(find.text('Load videos'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('source-alpha-Shared')), findsOneWidget);
    expect(find.byKey(const ValueKey('source-beta-Shared')), findsOneWidget);
  });
}
