import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_controller.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/favorites.dart';
import 'package:freescene/providers/demo.dart';

class _Request {
  _Request(this.kind, this.query, this.start);
  final CatalogKind kind;
  final String query;
  final int start;
  final result = Completer<CatalogPage<CatalogTitle>>();

  void finish(List<String> ids, {int? next}) {
    result.complete(
      CatalogPage(
        items: [
          for (final id in ids) CatalogTitle(id: id, kind: kind, name: query),
        ],
        total: next == null ? start + ids.length : next + 1,
        start: start,
        nextStart: next,
      ),
    );
  }
}

class _Catalog extends DemoCatalog {
  final requests = <_Request>[];
  bool closed = false;
  @override
  Future<CatalogPage<CatalogTitle>> list(
    CatalogKind kind, {
    String search = '',
    int start = 0,
    CatalogFilter filter = const CatalogFilter(),
  }) {
    final request = _Request(kind, search, start);
    requests.add(request);
    return request.result.future;
  }

  @override
  void close() => closed = true;
}

void main() {
  test('concurrent searches keep independent cursors and retry only failed sections', () async {
    final main = _Catalog(), sessions = <_Catalog>[];
    final controller = CatalogController(
      main,
      createSearchRepository: () {
        final session = _Catalog();
        sessions.add(session);
        return session;
      },
      enabledProviders: {demoProvider},
    );
    addTearDown(() {
      controller.dispose();
      expect([main, ...sessions].every((repo) => repo.closed), isTrue);
    });
    final first = controller.browse(search: 'Ведьмак');
    final byKind = {
      for (final repo in sessions) repo.requests.single.kind: repo,
    };
    expect(byKind.keys.toSet(), CatalogKind.values.toSet());
    expect(main.requests, isEmpty);
    byKind[CatalogKind.movies]!.requests.single.finish(['1'], next: 7);
    byKind[CatalogKind.games]!.requests.single.result.completeError(
      StateError('offline'),
    );
    byKind[CatalogKind.series]!.requests.single.finish(['1']);
    await first;
    expect(controller.items.map((t) => t.kind), [
      CatalogKind.series,
      CatalogKind.movies,
    ]);
    expect(controller.error, isNotNull);
    final retry = controller.loadMore();
    final game = byKind[CatalogKind.games]!.requests.last;
    expect(game.start, 0);
    game.finish(['1'], next: 4);
    await retry;
    expect(controller.error, isNull);
    expect(byKind[CatalogKind.movies]!.requests.length, 1);
    expect(controller.items, hasLength(3));
    final more = controller.loadMore();
    expect(byKind[CatalogKind.movies]!.requests.last.start, 7);
    expect(byKind[CatalogKind.games]!.requests.last.start, 4);
    byKind[CatalogKind.movies]!.requests.last.finish(['1', '2']);
    byKind[CatalogKind.games]!.requests.last.finish([]);
    await more;
    expect(controller.items.map((t) => (t.kind, t.id)).toSet(), {
      (CatalogKind.movies, '1'),
      (CatalogKind.series, '1'),
      (CatalogKind.games, '1'),
      (CatalogKind.movies, '2'),
    });
    expect(controller.hasMore, isFalse);
  });

  test(
    'late global results cannot replace a restored section or its filter',
    () async {
      final repo = _Catalog(), controller = CatalogController(repo);
      addTearDown(controller.dispose);
      final start = controller.browse(
        kind: CatalogKind.series,
        filter: const CatalogFilter(genre: '1', year: 2000),
      );
      repo.requests.single.finish(['initial']);
      await start;
      final search = controller.browse(search: ' left ');
      final pending = repo.requests.skip(1).toList();
      expect(pending.every((r) => r.query == 'left'), isTrue);
      expect(controller.filter.genre, isNull);
      expect(controller.filter.year, 2000);
      final cleared = controller.browse(search: ' ');
      repo.requests.last.finish(['restored']);
      await cleared;
      for (final request in pending) {
        request.finish(['stale']);
      }
      await search;
      expect(controller.items.single.id, 'restored');
      expect(controller.kind, CatalogKind.series);
      expect(controller.filter.genre, '1');
      expect(controller.globalSearch, isFalse);
    },
  );

  test(
    'a saved-list search matches across kinds without contacting a provider',
    () async {
      final repo = _Catalog(), saved = FavoritesController();
      final controller = CatalogController(repo, favorites: saved);
      addTearDown(controller.dispose);
      addTearDown(saved.dispose);
      for (final kind in [CatalogKind.movies, CatalogKind.series]) {
        await saved.toggle(CatalogTitle(id: '1', kind: kind, name: 'Ведьмак'));
      }
      await controller.browse(favoritesOnly: true, search: 'ведьмак');
      expect(controller.items, hasLength(2));
      await controller.browse(search: '');
      expect(controller.items.single.kind, CatalogKind.movies);
      expect(repo.requests, isEmpty);
    },
  );
}
