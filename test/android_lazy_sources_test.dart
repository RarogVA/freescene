import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_app.dart';
import 'package:freescene/android/android_runtime.dart';
import 'package:freescene/android/remote_focus.dart';
import 'package:freescene/android/source_card.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/providers/demo.dart';
import 'package:freescene/settings/preferences.dart';

const _hash = '1234567890123456789012345678901234567890';
const _tile = 'title-movies-fixture';

class _SourceCatalog extends DemoCatalog {
  _SourceCatalog({this.total = 200, this.pageSize = 200, this.grouped = false});

  final int total, pageSize;
  final bool grouped;
  final requests = <int>[];
  final plays = <String>[];

  @override
  Future<CatalogPage<CatalogTitle>> list(
    CatalogKind kind, {
    String search = '',
    CatalogFilter filter = const CatalogFilter(),
    int start = 0,
  }) async => CatalogPage(
    start: 0,
    total: 1,
    items: [CatalogTitle(id: 'fixture', kind: kind, name: 'Фильм', year: 2018)],
  );

  @override
  List<SourceProvider> providers(CatalogTitle title) => [demoProvider];

  CatalogSource _source(int i) {
    final magnet = grouped && i < 2;
    return CatalogSource(
      row: SourceRow(
        id: '$i',
        provider: demoProvider,
        title: 'Фильм · вариант $i',
        releaseYear: grouped && i == 2 ? 2024 : 2018,
        watch: magnet ? SourceKind.magnet : SourceKind.direct,
        download: DownloadKind.unavailable,
      ),
      uri: magnet
          ? Uri.parse('magnet:?xt=urn:btih:$_hash')
          : Uri.https('example.test', '/$i.mp4'),
    );
  }

  @override
  Future<CatalogPage<CatalogSource>> sources(
    CatalogTitle title, {
    int start = 0,
  }) async {
    requests.add(start);
    return CatalogPage(
      start: start,
      total: total,
      items: [
        for (var i = start; i < math.min(start + pageSize, total); i++)
          _source(i),
      ],
    );
  }
}

Finder _control(String id) =>
    find.byKey(ValueKey('remote-$id'), skipOffstage: false);

String get _current =>
    (FocusManager.instance.primaryFocus as RemoteFocusNode).id;

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.tap(_control('source-search'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const ValueKey('android-search-input')),
    query,
  );
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<void> _launch(
  WidgetTester tester,
  _SourceCatalog catalog, {
  required bool tv,
  bool failFirst = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = tv ? const Size(960, 540) : const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    AndroidApp(
      runtime: AndroidRuntime(
        profile: Directory('/fixture'),
        cache: Directory('/fixture/cache'),
        tv: tv,
        lowRam: true,
        version: 'test',
      ),
      initialPreferences: Preferences(),
      savePreferences: (_) async {},
      repository: catalog,
      play: (source) async {
        catalog.plays.add(source.row.id);
        if (failFirst && catalog.plays.length == 1) {
          throw const SocketException('Unavailable source');
        }
      },
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(_control(_tile));
  await tester.pumpAndSettle();
  if (tv) {
    tester
        .widget<OutlinedButton>(_control('source-demo-0'))
        .focusNode!
        .requestFocus();
    await tester.pumpAndSettle();
  }
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          AndroidRuntime.channel,
          (call) async => call.method == 'watchedSnapshot'
              ? <String, String>{}
              : {'available': false, 'entries': []},
        );
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AndroidRuntime.channel, null),
  );

  testWidgets('phone only mounts cards around the viewport', (tester) async {
    await _launch(tester, _SourceCatalog(), tv: false);
    final cards = find.byType(AndroidSourceCard, skipOffstage: false);
    expect(cards.evaluate().length, inInclusiveRange(1, 15));
    expect(_control('source-demo-0'), findsOneWidget);
    expect(_control('source-demo-199'), findsNothing);
    final list = tester.widget<CustomScrollView>(
      find.byKey(const ValueKey('sources-movies-fixture')),
    );
    final scroll = list.controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(cards.evaluate().length, inInclusiveRange(1, 15));
    expect(_control('source-demo-0'), findsNothing);
    expect(_control('source-demo-199'), findsOneWidget);

    await _search(tester, 'ВАРИАНТ 157');
    expect(scroll.offset, 0);
    expect(cards, findsOneWidget);
    expect(_control('source-demo-157'), findsOneWidget);
    await tester.ensureVisible(_control('provider-filter'));
    await tester.tap(_control('provider-filter'));
    await tester.pumpAndSettle();
    final provider = find.byKey(const ValueKey('provider-demo'));
    expect(tester.widget<CheckboxListTile>(provider).value, isTrue);
    await tester.tap(provider);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Применить'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(_control('source-demo-157'), findsOneWidget);
    await tester.tap(_control('source-clear'));
    await tester.pumpAndSettle();
    expect(_control('source-demo-0'), findsOneWidget);
    expect(_control('source-demo-157'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_control(_tile), findsOneWidget);
  });

  testWidgets(
    'a landscape phone reveals the search result below the synopsis',
    (tester) async {
      await _launch(tester, _SourceCatalog(), tv: false);
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      await _search(tester, 'Вариант 170');
      final list = tester.getRect(
        find.byKey(const ValueKey('sources-movies-fixture')),
      );
      final card = tester.getRect(find.byType(AndroidSourceCard));
      expect(list.contains(card.topCenter), isTrue);
      expect(_control('source-demo-170'), findsOneWidget);
    },
  );

  testWidgets(
    'TV pages with D-pad and Back restores an evicted first row then the tile',
    (tester) async {
      final catalog = _SourceCatalog(total: 32, pageSize: 8);
      await _launch(tester, catalog, tv: true);
      for (var i = 1; i < 32; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_current, 'source-demo-$i');
      }
      expect(catalog.requests, [0, 8, 16, 24]);
      expect(_control('source-demo-0'), findsNothing);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_current, 'source-demo-30');
      await _press(tester, LogicalKeyboardKey.select);
      expect(catalog.plays, ['30']);
      expect(_current, 'source-demo-30');
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_current, 'source-demo-0');
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_current, _tile);
    },
  );

  testWidgets('a failed source reveals alternatives for this visit', (
    tester,
  ) async {
    final catalog = _SourceCatalog(total: 2, grouped: true);
    await _launch(tester, catalog, tv: true, failFirst: true);
    expect(_control('source-demo-1'), findsNothing);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.byType(AlertDialog), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_current, 'source-demo-0');
    expect(_control('source-demo-1'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(_current, _tile);
    await _press(tester, LogicalKeyboardKey.select);
    expect(_control('source-demo-0'), findsOneWidget);
    expect(_control('source-demo-1'), findsNothing);
  });

  for (final tv in [true, false]) {
    testWidgets(
      'expand alternatives and similar videos, play the selected source TV=$tv',
      (tester) async {
        final catalog = _SourceCatalog(total: 3, grouped: true);
        await _launch(tester, catalog, tv: tv);
        Future<void> activate(String id) async {
          if (tv) {
            await _press(tester, LogicalKeyboardKey.arrowDown);
            expect(_current, id);
            await _press(tester, LogicalKeyboardKey.select);
            expect(_current, id);
          } else {
            await tester.ensureVisible(_control(id));
            await tester.pumpAndSettle();
            await tester.tap(_control(id));
            await tester.pumpAndSettle();
          }
        }

        expect(_control('source-demo-1'), findsNothing);
        expect(_control('source-demo-2'), findsNothing);
        await activate('source-expand-duplicates-$_hash');
        await activate('source-demo-1');
        expect(catalog.plays, ['1']);
        await activate('source-expand-similar');
        await activate('source-demo-2');
        expect(catalog.plays, ['1', '2']);
      },
    );
  }
}
