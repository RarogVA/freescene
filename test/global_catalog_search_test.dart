import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/app.dart';
import 'package:freescene/catalog/catalog_controller.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/favorites.dart';
import 'package:freescene/providers/demo.dart';
import 'package:freescene/settings/preferences.dart';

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
  final partials = <void Function(List<CatalogTitle>)>[];

  @override
  Future<CatalogPage<CatalogTitle>> searchPage(
    CatalogKind kind, {
    required String search,
    required CatalogFilter filter,
    required int start,
    required void Function(List<CatalogTitle>) onPartial,
  }) {
    partials.add(onPartial);
    return super.searchPage(
      kind,
      search: search,
      filter: filter,
      start: start,
      onPartial: onPartial,
    );
  }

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
  test('a provider page is visible before a section finishes and stale previews are ignored', () async {
    final repo = _Catalog();
    final controller = CatalogController(repo, searchGames: false);
    addTearDown(controller.dispose);
    final old = controller.browse(search: 'прив');
    const card = CatalogTitle(
      id: '1',
      name: 'Привет',
      kind: CatalogKind.movies,
    );
    repo.partials.first([card]);
    expect(controller.items, [card]);
    final current = controller.browse(search: 'один');
    repo.partials.first([card]);
    expect(controller.items, isEmpty);
    for (final r in repo.requests) {
      r.finish(r.query == 'один' ? ['new'] : ['old']);
    }
    await Future.wait([old, current]);
    expect(controller.items.map((t) => t.id), ['new', 'new']);
    expect(repo.requests.any((r) => r.kind == CatalogKind.games), isFalse);
  });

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
    final retry = controller.retryFailed();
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
    'healthy pages advance while another section awaits explicit retry',
    () async {
      final repo = _Catalog();
      final controller = CatalogController(repo, searchGames: false);
      addTearDown(controller.dispose);
      final first = controller.browse(search: 'Дюна');
      repo.requests.singleWhere((r) => r.kind == CatalogKind.movies).finish([
        'first',
      ], next: 7);
      repo.requests
          .singleWhere((r) => r.kind == CatalogKind.series)
          .result
          .completeError(StateError('offline'));
      await first;
      expect(controller.hasMore, isTrue);
      final more = controller.loadMore();
      expect(repo.requests, hasLength(3));
      final request = repo.requests.last;
      expect((request.kind, request.start), (CatalogKind.movies, 7));
      request.finish(['second']);
      await more;
      expect(controller.hasMore, isFalse);
      expect(controller.error, isNotNull);
      expect(controller.items.map((t) => t.id), ['first', 'second']);
      final retry = controller.retryFailed();
      expect(repo.requests, hasLength(4));
      expect(
        (repo.requests.last.kind, repo.requests.last.start),
        (CatalogKind.series, 0),
      );
      repo.requests.last.finish(['restored']);
      await retry;
      expect(controller.error, isNull);
      expect(controller.items.map((t) => t.id), [
        'first',
        'second',
        'restored',
      ]);
    },
  );

  testWidgets('a desktop search shows usable cards while other sections load', (
    tester,
  ) async {
    final repo = _Catalog();
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      FreeSceneApp(
        initialPreferences: Preferences(),
        savePreferences: (_) async {},
        catalogRepository: repo,
      ),
    );
    for (final section in repo.requests) {
      section.finish(['initial']);
    }
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('catalog-search'));
    await tester.enterText(field, 'Ведьмак');
    await tester.pump(const Duration(milliseconds: 250));
    final requests = {
      for (final request in repo.requests.where((r) => r.query == 'Ведьмак'))
        request.kind: request,
    };
    expect(requests.keys, unorderedEquals(CatalogKind.values));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    requests[CatalogKind.movies]!.finish(['1']);
    await tester.pump();
    final movie = find.byKey(const ValueKey('title-movies-1'));
    expect(movie.hitTestable(), findsOneWidget);
    final tile = tester.element(movie);
    expect(find.text('Ничего не найдено'), findsNothing);
    requests[CatalogKind.series]!.finish(['1']);
    await tester.pump();
    expect(find.byKey(const ValueKey('title-series-1')), findsOneWidget);
    expect(tester.element(movie), same(tile));
    requests[CatalogKind.games]!.finish(['1']);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('title-games-1')), findsOneWidget);
    expect(repo.requests.length, 5); // Initial browse and one per search kind.
  });

  test(
    'hiding games during a search drops pending game results and cursors',
    () async {
      final repo = _Catalog();
      final controller = CatalogController(
        repo,
        enabledProviders: {demoProvider},
      );
      addTearDown(controller.dispose);
      final original = controller.browse(search: 'Ведьмак');
      final previous = repo.requests.toList();
      final hidden = controller.configureProviders({
        demoProvider,
      }, searchGames: false);
      final current = repo.requests.skip(previous.length).toList();
      expect(
        current.map((r) => r.kind),
        unorderedEquals([CatalogKind.movies, CatalogKind.series]),
      );
      for (final request in current) {
        request.finish(['visible']);
      }
      await hidden;
      for (final request in previous) {
        request.finish(['stale'], next: 7);
      }
      await original;
      expect(controller.items.map((t) => t.id), ['visible', 'visible']);
      expect(controller.hasMore, isFalse);
      expect(controller.searchIncludesGames, isFalse);
      final restored = controller.configureProviders({
        demoProvider,
      }, searchGames: true);
      for (final request in repo.requests.skip(
        previous.length + current.length,
      )) {
        request.finish(['restored']);
      }
      await restored;
      expect(
        controller.items.map((t) => t.kind),
        unorderedEquals(CatalogKind.values),
      );
    },
  );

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
      final search = controller.browse(search: ' left ', allTypes: true);
      final pending = repo.requests.skip(1).toList();
      expect(pending.every((r) => r.query == 'left'), isTrue);
      expect(controller.filter.genre, isNull);
      expect(controller.filter.year, 2000);
      pending.first.finish(['early']);
      await Future<void>.delayed(Duration.zero);
      expect(controller.items.single.id, 'early');
      expect(controller.loading, isTrue);
      await controller.loadMore();
      expect(repo.requests.length, 4);
      final cleared = controller.browse(search: ' ', kind: CatalogKind.series);
      repo.requests.last.finish(['restored']);
      await cleared;
      for (final request in pending.skip(1)) {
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
      final controller = CatalogController(
        repo,
        favorites: saved,
        searchGames: false,
      );
      addTearDown(controller.dispose);
      addTearDown(saved.dispose);
      for (final kind in CatalogKind.values) {
        await saved.toggle(CatalogTitle(id: '1', kind: kind, name: 'Ведьмак'));
      }
      await controller.browse(favoritesOnly: true, search: 'ведьмак');
      expect(controller.items, hasLength(2));
      await controller.browse(search: '');
      expect(
        controller.items.map((t) => t.kind),
        unorderedEquals([CatalogKind.movies, CatalogKind.series]),
      );
      await controller.toggleType(CatalogKind.movies);
      expect(controller.items.single.kind, CatalogKind.movies);
      expect(repo.requests, isEmpty);
    },
  );
}
