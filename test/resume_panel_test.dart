import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_theme.dart';
import 'package:freescene/android/remote_focus.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/poster_cache.dart';
import 'package:freescene/history/watch_history.dart';
import 'package:freescene/theme/freescene_theme.dart';
import 'package:freescene/widgets/resume_panel.dart';

final show = CatalogTitle(
  id: 'show',
  name: 'Новая смена',
  englishName: 'Night shift',
  kind: CatalogKind.series,
  year: 2024,
  rating: 7.7,
  genres: 'драма, детектив',
  englishGenres: 'Drama, mystery',
  country: 'Россия',
  description: 'Новый <b>поворот</b> сюжета. ' * 12,
  englishDescription: 'A new twist. ' * 14,
  poster: Uri.https('example.test', '/show.jpg'),
);

WatchEntry entry({bool timed = true}) => WatchEntry.parse({
  'id': 'a' * 64,
  'title': show.name,
  'catalogId': show.id,
  'catalogName': show.name,
  'catalogKind': 'series',
  'sourceType': 'provider',
  'season': 1,
  'episode': 4,
  'watchedAt': 100000,
  'positionMs': 1394000,
  if (timed) 'durationMs': 3589000,
})!;

class _Cache extends Fake implements PosterDiskCache {
  final requests = <Uri>[];
  @override
  Future<File?> get(Uri url) async {
    requests.add(url);
    return null;
  }
}

Finder control(String key) => find.byKey(ValueKey(key));

Future<void> mount(
  WidgetTester tester,
  Widget child, {
  double width = 1080,
  bool dark = true,
  double scale = 1,
  RemoteFocus? remote,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: remote == null
          ? FreeSceneTheme.create(dark)
          : androidTheme(dark: dark, tv: remote.enabled),
      home: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Home opens details, resumes and dismisses independently', (
    tester,
  ) async {
    final cache = _Cache();
    final actions = <String>[];
    await mount(
      tester,
      ResumePanel(
        entry: entry(),
        title: show,
        cache: cache,
        english: false,
        onOpen: () => actions.add('open'),
        onResume: () => actions.add('resume'),
        onDismiss: () => actions.add('dismiss'),
      ),
    );
    expect(cache.requests.toSet(), {show.poster});
    expect(find.text('Сезон 1 · Серия 4'), findsOneWidget);
    expect(find.text('23:14 из 59:49'), findsOneWidget);
    expect(
      tester.widget<LinearProgressIndicator>(control('resume-progress')).value,
      closeTo(1394 / 3589, .00001),
    );
    expect(tester.getSize(control('resume-dismiss')), const Size.square(48));
    await tester.tap(find.text(show.name));
    await tester.tap(control('resume-play'));
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    expect(actions, ['open', 'resume', 'dismiss']);
  });

  testWidgets(
    'Details carry time and quality and keep provider filter on the right',
    (tester) async {
      final actions = <String>[];
      final cache = _Cache();
      await mount(
        tester,
        CatalogIntro(
          title: show,
          entry: entry(),
          english: false,
          cache: cache,
          onResume: () => actions.add('resume'),
          onTrailer: () => actions.add('trailer'),
          onProviders: () => actions.add('filter'),
          qualityBadge: const Text('Качество'),
        ),
      );
      expect(cache.requests.toSet(), {show.poster});
      expect(find.text('Продолжить · 23:14'), findsOneWidget);
      expect(find.text('Качество'), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
      expect(find.textContaining('<b>'), findsNothing);
      expect(
        tester.getRect(control('catalog-provider-filter')).left,
        greaterThan(tester.getRect(control('catalog-description')).right),
      );
      await tester.tap(control('detail-resume'));
      await tester.tap(control('catalog-trailer'));
      await tester.tap(find.byTooltip('Фильтр провайдеров'));
      expect(actions, ['resume', 'trailer', 'filter']);
      await tester.tap(find.text('Полное описание'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.tap(find.text('Свернуть'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
    },
  );

  testWidgets(
    'Unknown duration shows the timestamp without a synthetic progress bar',
    (tester) async {
      await mount(
        tester,
        Column(
          children: [
            ResumePanel(
              entry: entry(timed: false),
              english: true,
              onResume: () {},
              onDismiss: () {},
            ),
            CatalogIntro(title: show, english: true, cache: _Cache()),
          ],
        ),
        dark: false,
        width: 360,
      );
      expect(find.text('23:14'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Full description'), findsOneWidget);
      expect(find.byTooltip('Provider filter'), findsNothing);
      expect(control('catalog-trailer'), findsNothing);
      expect(control('detail-resume'), findsNothing);
    },
  );

  for (final tv in [false, true]) {
    testWidgets('Remote actions, phone and TV wrap at large text, TV=$tv', (
      tester,
    ) async {
      final remote = RemoteFocus(enabled: tv);
      addTearDown(remote.dispose);
      final cache = _Cache();
      var resumed = 0;
      for (final width
          in tv ? [740.0, 960.0, 1280.0] : [280.0, 320.0, 390.0, 600.0]) {
        for (final scale in [1.0, 2.0]) {
          final english = scale > 1;
          await mount(
            tester,
            Column(
              children: [
                ResumePanel(
                  entry: entry(),
                  title: show,
                  english: english,
                  cache: cache,
                  remote: remote,
                  tv: tv,
                  onOpen: () {},
                  onResume: () => resumed++,
                  onDismiss: () {},
                ),
                CatalogIntro(
                  title: show,
                  entry: entry(),
                  english: english,
                  cache: cache,
                  remote: remote,
                  tv: tv,
                  onResume: () => resumed++,
                  onProviders: () {},
                  onTrailer: () {},
                  qualityBadge: const Text('SD'),
                ),
              ],
            ),
            dark: !english,
            width: width,
            scale: scale,
            remote: remote,
          );
          expect(tester.takeException(), isNull, reason: '$width, $scale');
          for (final id in [
            'resume-title',
            'resume',
            'resume-dismiss',
            'detail-resume',
            'provider-filter',
            'trailer',
            'detail-description',
          ]) {
            expect(control('remote-$id'), findsOneWidget);
          }
          expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
        }
      }
      if (tv) {
        final start = tester.widget<OutlinedButton>(
          control('remote-detail-resume'),
        );
        start.focusNode!.requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(resumed, 1);
        await tester.tap(control('remote-detail-description'));
        await tester.pumpAndSettle();
        expect(find.text('Show less'), findsOneWidget);
        expect(
          (FocusManager.instance.primaryFocus as RemoteFocusNode).id,
          'detail-description',
        );
      }
    });
  }
}
