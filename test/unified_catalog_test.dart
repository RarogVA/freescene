import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_controller.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/favorites.dart';
import 'package:freescene/catalog/watch_queue.dart';

const _movies = CatalogKind.movies, _series = CatalogKind.series;
const _film = CatalogTitle(id: '1', kind: _movies, name: 'Северный ветер');
const _show = CatalogTitle(id: '1', kind: _series, name: 'На севере');
const _film2 = CatalogTitle(id: '2', kind: _movies, name: 'Лето');
const _show2 = CatalogTitle(id: '2', kind: _series, name: 'Зима');
const _film3 = CatalogTitle(id: '3', kind: _movies, name: 'Весна');
const _mixed = [_film, _show, _film2, _show2, _film3];

class _Listing extends CatalogRepository {
  final requests = <(CatalogKind, String, int)>[];
  int pageSize = 10;
  Completer<void>? delaySeries;

  @override
  Future<CatalogPage<CatalogTitle>> list(
    CatalogKind kind, {
    String search = '',
    int start = 0,
    CatalogFilter filter = const CatalogFilter(),
  }) async {
    requests.add((kind, search, start));
    if (kind == _series && search.isEmpty && delaySeries != null) {
      await delaySeries!.future;
    }
    final matches = const [_film, _film2, _film3, _show, _show2]
        .where(
          (t) =>
              t.kind == kind &&
              t.name.toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return CatalogPage(
      items: matches.skip(start).take(pageSize).toList(),
      total: matches.length,
      start: start,
    );
  }

  @override
  List<SourceProvider> providers(CatalogTitle title) => const [];

  @override
  Future<CatalogTitle> details(CatalogTitle title) async => title;

  @override
  Future<CatalogPage<CatalogSource>> sources(
    CatalogTitle title, {
    int start = 0,
  }) async => CatalogPage(items: const [], total: 0, start: start);
}

void main() {
  late _Listing repo;
  late CatalogController catalog;
  late FavoritesController favorites;
  late QueueController queue;

  setUp(() {
    repo = _Listing();
    favorites = FavoritesController();
    queue = QueueController();
    catalog = CatalogController(
      repo,
      searchGames: false,
      favorites: favorites,
      queue: queue,
    );
    addTearDown(() {
      catalog.dispose();
      favorites.dispose();
      queue.dispose();
    });
  });

  void expectListing(List<CatalogTitle> expected) {
    expect(catalog.error, isNull);
    expect(catalog.loading, isFalse);
    expect(catalog.loadingMore, isFalse);
    expect(catalog.items, expected);
    expect(catalog.total, expected.length);
    expect(catalog.hasMore, isFalse);
  }

  test(
    'default feed interleaves films and shows with shared numeric ids',
    () async {
      expect(catalog.typeFilter, isNull);
      await catalog.browse();
      expectListing(_mixed);
      expect(
        repo.requests,
        unorderedEquals([(_movies, '', 0), (_series, '', 0)]),
      );
      await catalog.open(_show);
      expect(catalog.selected?.kind, _series);
      catalog.back();
      expect(catalog.selected, isNull);
      expectListing(_mixed);
      expect(repo.requests, hasLength(2));
    },
  );

  test(
    'changing the type and clearing it does not depend on the last section',
    () async {
      await catalog.toggleType(_movies);
      expectListing([_film, _film2, _film3]);
      await catalog.toggleType(_series);
      expectListing([_show, _show2]);
      expect(repo.requests, [(_movies, '', 0), (_series, '', 0)]);
      await catalog.toggleType(_series);
      expectListing(_mixed);
    },
  );

  test(
    'search respects type changes, no results and clearing the query',
    () async {
      await catalog.browse(search: '  север  ');
      expect(catalog.items, unorderedEquals([_film, _show]));
      expect(catalog.total, 2);
      await catalog.toggleType(_series);
      expectListing([_show]);
      expect(repo.requests.last, (_series, 'север', 0));
      await catalog.toggleType(_movies);
      expectListing([_film]);
      await catalog.browse(search: 'Зима');
      expectListing([]);
      await catalog.toggleType(_movies);
      expectListing([_show2]);
      await catalog.browse(search: '');
      expectListing(_mixed);
    },
  );

  test('Home clears the active collection, search and type filter', () async {
    await queue.toggle(_show);
    await catalog.browse(kind: _series, queueOnly: true, search: 'север');
    expectListing([_show]);
    await catalog.open(_show);
    await catalog.resetToHome();
    expect(catalog.selected, isNull);
    expect(catalog.search, isEmpty);
    expect(catalog.typeFilter, isNull);
    expect(catalog.localCollectionOnly, isFalse);
    expectListing(_mixed);
    expect(queue.contains(_show), isTrue);
  });

  for (final inQueue in [false, true]) {
    test(
      '${inQueue ? 'queue' : 'favorites'} combines types and filters locally, including live changes',
      () async {
        final collection = inQueue ? queue : favorites;
        final other = inQueue ? favorites : queue;
        await other.toggle(_film3);
        for (final title in [_film, _show, _film2, _show2]) {
          await collection.toggle(title);
        }
        await catalog.browse(favoritesOnly: !inQueue, queueOnly: inQueue);
        expectListing(collection.titles);
        await catalog.toggleType(_movies);
        expectListing(inQueue ? [_film, _film2] : [_film2, _film]);
        await catalog.browse(search: 'СЕВЕР');
        expectListing([_film]);
        await catalog.toggleType(_series);
        expectListing([_show]);
        await collection.toggle(_show);
        expectListing([]);
        await collection.toggle(_show);
        expectListing([_show]);
        await catalog.toggleType(_series);
        expect(catalog.items, unorderedEquals([_film, _show]));
        await catalog.browse(search: '');
        expectListing(collection.titles);
        expect(repo.requests, isEmpty);
        await catalog.browse(favoritesOnly: false, queueOnly: false);
        expectListing(_mixed);
      },
    );
  }

  test(
    'pagination advances each type independently and exhausts the longer list',
    () async {
      repo.pageSize = 1;
      await catalog.browse();
      expect(catalog.items, [_film, _show]);
      expect(catalog.total, 5);
      expect(catalog.hasMore, isTrue);
      await catalog.loadMore();
      expect(catalog.items, [_film, _show, _film2, _show2]);
      expect(catalog.hasMore, isTrue);
      await catalog.loadMore();
      expectListing(_mixed);
      await catalog.loadMore();
      expect(
        repo.requests,
        unorderedEquals([
          (_movies, '', 0),
          (_series, '', 0),
          (_movies, '', 1),
          (_series, '', 1),
          (_movies, '', 2),
        ]),
      );
    },
  );

  test(
    'a late response from the mixed feed cannot undo a new type choice',
    () async {
      final delay = repo.delaySeries = Completer<void>();
      final loading = catalog.browse();
      expect(repo.requests, contains((_series, '', 0)));
      await catalog.browse(kind: _movies, search: 'Лето');
      expectListing([_film2]);
      delay.complete();
      await loading;
      expectListing([_film2]);
    },
  );
}
