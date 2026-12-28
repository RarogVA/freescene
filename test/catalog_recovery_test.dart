import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_app.dart';
import 'package:freescene/android/android_runtime.dart';
import 'package:freescene/catalog/catalog_controller.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/catalog_page.dart';
import 'package:freescene/catalog/catalog_tile.dart';
import 'package:freescene/providers/demo.dart';
import 'package:freescene/settings/preferences.dart';

class _OfflineOnce extends DemoCatalog {
  int calls = 0;

  @override
  Future<CatalogPage<CatalogTitle>> list(
    CatalogKind kind, {
    String search = '',
    int start = 0,
    CatalogFilter filter = const CatalogFilter(),
  }) async {
    if (++calls == 1) throw const SocketException('offline');
    return super.list(kind, search: search, start: start, filter: filter);
  }
}

void main() {
  testWidgets(
    'a desktop listing restores only within the same browse session',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final c = CatalogController(DemoCatalog());
      addTearDown(c.dispose);
      await c.browse();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CatalogPageView(controller: c, english: false)),
        ),
      );
      await tester.pumpAndSettle();
      ScrollController grid() => tester
          .widget<CustomScrollView>(find.byType(CustomScrollView).first)
          .controller!;
      grid().jumpTo(450);
      await tester.pumpAndSettle();
      expect(grid().offset, 450);
      await tester.tap(find.byType(CatalogTile).hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('catalog-back')));
      await tester.pumpAndSettle();
      expect(grid().offset, 450);
      await c.resetToHome();
      await tester.pumpAndSettle();
      expect(grid().offset, 0);
      grid().jumpTo(250);
      await tester.pumpAndSettle();
      await c.browse(search: 'Демонстрация');
      await tester.pumpAndSettle();
      expect(grid().offset, 0);
    },
  );

  for (final tv in [false, true]) {
    testWidgets(
      'network failure shows an explicit retry and recovers on Android, tv=$tv',
      (tester) async {
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          AndroidRuntime.channel,
          (call) async => call.method == 'watchedSnapshot'
              ? <String, String>{}
              : {'available': false, 'entries': []},
        );
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(AndroidRuntime.channel, null),
        );
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = tv
            ? const Size(960, 540)
            : const Size(360, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = _OfflineOnce();
        await tester.pumpWidget(
          AndroidApp(
            runtime: AndroidRuntime(
              profile: Directory('/fixture'),
              cache: Directory('/fixture/cache'),
              tv: tv,
              lowRam: true,
              version: 'preview',
            ),
            initialPreferences: Preferences(),
            savePreferences: (_) async {},
            repository: repo,
            play: (_) async {},
          ),
        );
        await tester.pumpAndSettle();
        expect(repo.calls, 2);
        expect(find.text('Ничего не найдено'), findsNothing);
        final retry = find.text('Повторить');
        expect(retry.hitTestable(), findsOneWidget);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(repo.calls, 3);
        expect(retry, findsNothing);
        // The successful section stays visible while the failed one is retried.
        expect(
          find.byKey(const ValueKey('remote-title-series-demo:series:1')),
          findsOneWidget,
        );
        final grid = find.byKey(const PageStorageKey('android-grid'));
        final recovered = find.byKey(
          const ValueKey('remote-title-movies-demo:movies:1'),
        );
        await tester.dragUntilVisible(recovered, grid, const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(recovered, findsOneWidget);
      },
    );
  }
}
