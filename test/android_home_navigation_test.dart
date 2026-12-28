import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_app.dart';
import 'package:freescene/android/android_runtime.dart';
import 'package:freescene/android/remote_focus.dart';
import 'package:freescene/providers/demo.dart';
import 'package:freescene/settings/preferences.dart';

class _NonlinearTextScaler extends TextScaler {
  const _NonlinearTextScaler();
  @override
  double get textScaleFactor => 1.5;
  @override
  double scale(double fontSize) => fontSize < 24 ? fontSize * 1.5 : fontSize;
}

void main() {
  Finder control(String id) => find.byKey(ValueKey('remote-$id'));
  Future<void> tap(WidgetTester tester, String id) async {
    await tester.ensureVisible(control(id));
    await tester.pumpAndSettle();
    await tester.tap(control(id));
    await tester.pumpAndSettle();
  }

  Future<void> launch(
    WidgetTester tester, {
    required bool tv,
    Size? size,
    TextScaler? scale,
    List<MethodCall>? playback,
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(AndroidRuntime.channel, (call) async {
      if (call.method == 'watchedSnapshot') return <String, String>{};
      if (call.method == 'torrentHistoryPlay') playback?.add(call);
      if (call.method == 'torrentTasks') return [];
      if (call.method == 'watchHistorySnapshot' && playback != null) {
        return {
          'entries': [
            {
              'id': 'a' * 64,
              'watchedAt': 100000,
              'title': 'Демонстрация 1',
              'catalogKind': 'movies',
              'catalogId': 'demo:movies:1',
              'sourceType': 'torrent',
              'sourceProvider': 'demo',
              'sourceId': 'release',
              'positionMs': 1394000,
              'durationMs': 3589000,
            },
          ],
        };
      }
      return {'available': false, 'entries': []};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(AndroidRuntime.channel, null),
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize =
        size ?? (tv ? const Size(960, 540) : const Size(390, 844));
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final app = AndroidApp(
      runtime: AndroidRuntime(
        profile: Directory('/fixture'),
        cache: Directory('/fixture/cache'),
        tv: tv,
        lowRam: true,
        version: 'test',
      ),
      initialPreferences: Preferences(),
      savePreferences: (_) async {},
      repository: DemoCatalog(),
      play: (_) async {},
    );
    await tester.pumpWidget(
      scale == null
          ? app
          : MediaQuery(
              data: MediaQueryData.fromView(tester.view)
                  .copyWith(textScaler: scale),
              child: app,
            ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'A narrow phone keeps all navigation in the drawer and returns to the selected card',
    (tester) async {
      await launch(
        tester,
        tv: false,
        size: const Size(320, 660),
        scale: const _NonlinearTextScaler(),
      );
      expect(find.byType(NavigationBar), findsNothing);
      expect(control('kind-movies'), findsNothing);
      expect(
        MediaQuery.textScalerOf(tester.element(control('menu'))).scale(15),
        22.5,
      );
      expect(tester.takeException(), isNull);
      await tap(tester, 'menu');
      for (final id in [
        'home',
        'kind-movies',
        'kind-series',
        'history',
        'downloads',
        'settings',
        'favorites',
        'queue',
      ]) {
        expect(control(id), findsOneWidget);
      }
      for (final id in ['kind-movies', 'kind-series']) {
        expect(tester.widget<ListTile>(control(id)).selected, isFalse);
      }
      await tester.drag(find.byType(Drawer), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(control('about-brand').hitTestable(), findsOneWidget);
      await tap(tester, 'kind-series');
      expect(control('title-movies-demo:movies:1'), findsNothing);
      await tap(tester, 'title-series-demo:series:1');
      for (final section in ['history', 'settings', 'downloads']) {
        await tap(tester, 'menu');
        await tap(tester, section);
        expect(control('detail-back'), findsNothing);
        await tap(tester, 'menu');
        expect(tester.widget<ListTile>(control(section)).selected, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(Drawer), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(control('detail-back'), findsOneWidget);
      }
      await tap(tester, 'menu');
      await tap(tester, 'kind-series');
      expect(control('title-movies-demo:movies:1'), findsOneWidget);
      expect(control('title-series-demo:series:1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final tv in [false, true]) {
    testWidgets(
      'Dismiss hides Resume only on Home, preserving playback on the card TV=$tv',
      (tester) async {
        final playback = <MethodCall>[];
        await launch(tester, tv: tv, playback: playback);
        await tap(tester, 'resume-title');
        expect(control('detail-resume'), findsOneWidget);
        expect(control('resume-dismiss'), findsNothing);
        await tap(tester, 'detail-back');
        if (tv) {
          expect(
            (FocusManager.instance.primaryFocus as RemoteFocusNode).id,
            'resume-title',
          );
        }
        await tap(tester, 'resume');
        expect(playback.single.arguments['owner'], 'a' * 64);
        await tap(tester, 'resume-dismiss');
        expect(control('resume'), findsNothing);
        if (tv) {
          expect(
            (FocusManager.instance.primaryFocus as RemoteFocusNode).id,
            'search',
          );
        }
        await tap(tester, 'title-movies-demo:movies:1');
        await tap(tester, 'detail-resume');
        expect(playback, hasLength(2));
        expect(playback.last.arguments['owner'], 'a' * 64);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'Home clears the visible and stored grid offset, Back keeps it, TV=$tv',
      (tester) async {
        await launch(tester, tv: tv);
        final grid = find.byKey(const PageStorageKey('android-grid'));
        ScrollController scroll() =>
            tester.widget<CustomScrollView>(grid).controller!;
        Future<void> lastRow() async {
          scroll().jumpTo(scroll().position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(scroll().offset, greaterThan(0));
        }

        Future<void> openLast() async {
          await tester.tap(
            find.byKey(const ValueKey('remote-title-movies-demo:movies:12')),
          );
          await tester.pumpAndSettle();
          expect(grid, findsNothing);
        }

        Future<void> menu() async {
          if (tv) return;
          await tester.tap(find.byKey(const ValueKey('remote-menu')));
          await tester.pumpAndSettle();
        }

        Future<void> home() async {
          await menu();
          final button = find.byKey(const ValueKey('remote-home'));
          if (tv) {
            tester.widget<OutlinedButton>(button).focusNode!.requestFocus();
            await tester.pumpAndSettle();
            await tester.sendKeyEvent(LogicalKeyboardKey.select);
          } else {
            await tester.tap(button);
          }
          await tester.pumpAndSettle();
          expect(scroll().offset, 0);
          expect(
            find
                .byKey(const ValueKey('remote-title-movies-demo:movies:1'))
                .hitTestable(),
            findsOneWidget,
          );
          if (tv) {
            expect(
              (FocusManager.instance.primaryFocus as RemoteFocusNode).id,
              'home',
            );
          }
        }

        await lastRow();
        final offset = scroll().offset;
        await openLast();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(scroll().offset, closeTo(offset, 0.1));
        await home();
        await lastRow();
        await openLast();
        await home();
        await lastRow();
        await home();
        await menu();
        await tester.tap(find.byKey(const ValueKey('remote-kind-series')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('remote-title-series-demo:series:1')),
          findsOneWidget,
        );
        await lastRow();
        await home();
      },
    );
  }
}
