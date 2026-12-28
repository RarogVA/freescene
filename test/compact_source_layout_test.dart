import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_theme.dart';
import 'package:freescene/android/remote_focus.dart';
import 'package:freescene/android/source_card.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/catalog_page.dart';
import 'package:freescene/catalog/watched.dart';
import 'package:freescene/catalog/truncated_text.dart';
import 'package:freescene/catalog/transfer_summary.dart';

const title = CatalogTitle(
  id: 'series',
  kind: CatalogKind.series,
  name: 'Series',
);
CatalogSource source(String id) => CatalogSource(
  row: SourceRow(
    id: id,
    provider: const SourceProvider('fixture'),
    title: 'A long release title with audio information S01E02',
    watch: SourceKind.magnet,
    download: DownloadKind.magnet,
    quality: '1920x800',
    sizeBytes: 3400000000,
    durationSeconds: 3600,
    season: 1,
    episode: 2,
    catalogueCounts: const PeerCounts(seeds: 20),
  ),
  uri: Uri.parse('https://example.test/video.torrent'),
);
void main() {
  for (final dark in [true, false]) {
    testWidgets(
      'TV swaps quality for play only while the row owns OK dark=$dark',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(960, 540));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const channel = MethodChannel('fixture/compact');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final writes = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          writes.add(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final watched = WatchedController(channel), remote = RemoteFocus();
        var plays = 0;
        final theme = androidTheme(dark: dark, tv: true);
        await tester.pumpWidget(
          WatchedScope(
            controller: watched,
            child: MaterialApp(
              theme: theme,
              shortcuts: {
                ...WidgetsApp.defaultShortcuts,
                const SingleActivator(LogicalKeyboardKey.select):
                    ActivateIntent(),
              },
              home: Scaffold(
                body: FocusTraversalGroup(
                  policy: RemoteTraversalPolicy(remote),
                  child: Column(
                    children: [
                      for (final id in ['a', 'b'])
                        AndroidSourceCard(
                          source: source(id),
                          title: title,
                          focus: remote,
                          english: true,
                          series: true,
                          onPlay: () => plays++,
                          onDownload: () => fail('No downloads on TV'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final row = find.byKey(const ValueKey('remote-source-fixture-a'));
        final eye = find.byKey(const ValueKey('remote-watched-fixture-a'));
        final quality = find.byKey(const ValueKey('source-quality-fixture-a'));
        final resolution = find.descendant(
          of: quality,
          matching: find.text('1080p'),
        );
        final infoQuality = find.byKey(
          const ValueKey('source-info-quality-fixture-a'),
        );
        final info = find.byKey(const ValueKey('source-info-fixture-a'));
        final original = tester.getRect(quality);
        final originalRow = tester.getRect(row);
        expect(resolution, findsOneWidget);
        expect(infoQuality, findsNothing);
        tester.widget<OutlinedButton>(row).focusNode!.requestFocus();
        await tester.pumpAndSettle();
        final accent = BorderSide(color: theme.colorScheme.primary, width: 3);
        final neutral = BorderSide(color: theme.colorScheme.outlineVariant);
        BorderSide buttonBorder(Finder button) => tester
            .widget<OutlinedButton>(button)
            .style!
            .side!
            .resolve({WidgetState.focused})!;
        final bounds = tester.getRect(row);
        final eyeBounds = tester.getRect(eye);
        expect(bounds.contains(eyeBounds.center), isTrue);
        expect(tester.getSize(row).height, lessThanOrEqualTo(90));
        final center = tester.getCenter(row).dy;
        expect(tester.getCenter(quality).dy, closeTo(center, 1));
        expect(tester.getRect(quality), original);
        expect(resolution, findsNothing);
        expect(
          find.descendant(
            of: quality,
            matching: find.byIcon(Icons.play_arrow_rounded),
          ),
          findsOneWidget,
        );
        expect(bounds, originalRow);
        expect(tester.widget<Text>(infoQuality).data, '1080p');
        expect(
          tester.widget<Text>(infoQuality).style!.color,
          theme.colorScheme.primary,
        );
        expect(
          tester.getRect(infoQuality).right,
          lessThan(tester.getRect(info).left),
        );
        expect(
          tester.getCenter(infoQuality).dy,
          closeTo(tester.getCenter(info).dy, 1),
        );
        final metadata = tester.widget<Text>(info).data!;
        expect(metadata, contains('S01E02'));
        expect(metadata, isNot(contains('1080p')));
        expect(metadata, contains('1:00:00'));
        expect(metadata, contains('GB'));
        expect(find.byType(TransferSummary), findsNWidgets(2));
        expect(tester.getCenter(eye).dy, closeTo(center, 1));
        expect(find.text('Watch'), findsNothing);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(find.byTooltip('Download'), findsNothing);
        expect(
          find.descendant(of: row, matching: find.byType(OutlinedButton)),
          findsOneWidget,
        );
        expect(buttonBorder(row), accent);
        expect(buttonBorder(eye), neutral);
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        expect(plays, 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(buttonBorder(row), neutral);
        expect(buttonBorder(eye), accent);
        expect(tester.getRect(row), bounds);
        expect(tester.getRect(quality), original);
        expect(resolution, findsOneWidget);
        expect(infoQuality, findsNothing);
        expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
        expect(
          tester.widget<OutlinedButton>(eye).focusNode!.hasPrimaryFocus,
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pump();
        expect(writes.single.method, 'setWatched');
        expect(watched.sourceWatched(title, source('a')), isTrue);
        expect(plays, 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const ValueKey('remote-watched-fixture-b')),
              )
              .focusNode!
              .hasPrimaryFocus,
          isTrue,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        watched.dispose();
        remote.dispose();
      },
    );
  }
  testWidgets(
    'TV aligns mixed episode labels and reveals full overflowing text on focus',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(540, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final remote = RemoteFocus();
      const fullTitle =
          'A very long release title that cannot fit beside the metadata and the series information';
      const fullEpisode =
          'Seasons 1, 3, 5, 7, 9, 11, 13 / Episodes 1 through 999';
      await tester.pumpWidget(
        MaterialApp(
          theme: androidTheme(dark: true, tv: true),
          home: Scaffold(
            body: Column(
              children: [
                for (final id in ['a', 'b', 'c'])
                  AndroidSourceCard(
                    title: title,
                    source: CatalogSource(
                      row: SourceRow(
                        id: id,
                        provider: const SourceProvider('fixture'),
                        title: id == 'a' ? fullTitle : 'Short',
                        quality: id == 'b' ? null : '1080p',
                        sizeBytes: 500000000,
                        watch: SourceKind.direct,
                        download: DownloadKind.unavailable,
                      ),
                      episodes: id == 'a'
                          ? [fullEpisode]
                          : id == 'b'
                          ? ['S01E01']
                          : [],
                    ),
                    focus: remote,
                    english: true,
                    series: true,
                    onPlay: () {},
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      double badgeRight(String id) => tester
          .getRect(find.byKey(ValueKey('source-quality-fixture-$id')))
          .right;
      for (final id in ['b', 'c']) {
        expect(badgeRight(id), badgeRight('a'));
      }
      final first = find.byKey(const ValueKey('remote-source-fixture-a'));
      tester.widget<OutlinedButton>(first).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      final details = tester
          .widget<Text>(find.byKey(const ValueKey('source-info-fixture-a')))
          .data!;
      expect(details, contains(fullEpisode));
      Finder infoQuality(String id) =>
          find.byKey(ValueKey('source-info-quality-fixture-$id'));
      expect(tester.widget<Text>(infoQuality('a')).data, '1080p');
      expect(infoQuality('a').hitTestable(), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(first).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      expect(
        find.text('$fullTitle\n$details', findRichText: true),
        findsOneWidget,
      );
      final second = find.byKey(const ValueKey('remote-source-fixture-b'));
      tester.widget<OutlinedButton>(second).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      expect(infoQuality('a'), findsNothing);
      expect(tester.widget<Text>(infoQuality('b')).data, '—');
      expect(
        tester.widget<Text>(infoQuality('b')).semanticsLabel,
        'Unknown quality',
      );
      expect(
        find.descendant(
          of: second,
          matching: find.byIcon(Icons.play_arrow_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.text('$fullTitle\n$details', findRichText: true),
        findsNothing,
      );
      expect(
        tester.widget<OutlinedButton>(second).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      remote.dispose();
    },
  );
  testWidgets('hover tooltip is present only while a label is truncated', (
    tester,
  ) async {
    const text = 'Full episode information which needs a tooltip';
    for (final width in [80.0, 700.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(width: width, child: const TruncatedText(text)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip(text), width == 80 ? findsOneWidget : findsNothing);
    }
  });
  testWidgets('desktop actions keep stable content through hover and focus', (
    tester,
  ) async {
    final actions = <bool>[];
    for (final width in [1100.0, 800.0]) {
      await tester.binding.setSurfaceSize(Size(width, 700));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourceTable(
              sources: [source('a'), source('b')],
              english: true,
              game: false,
              series: true,
              onUseSource: (_, watch) async => actions.add(watch),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('source-fixture-a'));
      final name = find.byKey(const ValueKey('source-name-fixture/a'));
      final badge = find.byKey(const ValueKey('source-quality-fixture/a'));
      final watch = find.byKey(const ValueKey('source-watch-fixture/a'));
      final download = find.byKey(const ValueKey('source-download-fixture/a'));
      final before = [
        tester.getRect(name),
        tester.getRect(badge),
        tester.getRect(row),
      ];
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      expect(watch.hitTestable(), findsNothing);
      expect(download.hitTestable(), findsNothing);
      await mouse.moveTo(tester.getCenter(name));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('source-info-quality-fixture/a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('source-watch-fixture/b')).hitTestable(),
        findsNothing,
      );
      await mouse.moveTo(tester.getTopLeft(watch) + const Offset(16, 16));
      await tester.pump(const Duration(milliseconds: 100));
      expect([
        tester.getRect(name),
        tester.getRect(badge),
        tester.getRect(row),
      ], before);
      expect(tester.getRect(watch).right, tester.getRect(download).left);
      await tester.pumpAndSettle();
      expect(tester.getSize(badge), const Size(88, 44));
      expect(
        tester.getRect(watch).expandToInclude(tester.getRect(download)),
        tester.getRect(badge),
      );
      for (final action in [watch, download]) {
        final rect = tester.getRect(action);
        final card = tester.getRect(row);
        expect(rect.size, const Size.square(44));
        expect(rect.top - card.top, closeTo(card.bottom - rect.bottom, .01));
      }
      // Click the play icon and the adjacent download action.
      await tester.tapAt(tester.getTopLeft(watch) + const Offset(16, 16));
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getTopLeft(download) + const Offset(16, 16));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(download) + const Offset(16, 16));
      await tester.pumpAndSettle();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(watch.hitTestable(), findsNothing);
      expect(download.hitTestable(), findsNothing);
      expect([
        tester.getRect(name),
        tester.getRect(badge),
        tester.getRect(row),
      ], before);
      // Actions remain reachable by keyboard.
      Focus.of(
        tester.element(
          find.descendant(of: watch, matching: find.byType(Icon)).first,
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      expect(watch.hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect([
        tester.getRect(name),
        tester.getRect(badge),
        tester.getRect(row),
      ], before);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    }
    expect(actions, [true, false, true, true, false, true]);
    await tester.binding.setSurfaceSize(null);
  });
  testWidgets('desktop row plays, except for download and watched', (
    tester,
  ) async {
    const channel = MethodChannel('fixture/desktop-row');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setWatched');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final watched = WatchedController(channel);
    addTearDown(watched.dispose);
    final calls = <bool>[];
    final pending = Completer<void>();
    final item = source('a');
    await tester.pumpWidget(
      WatchedScope(
        controller: watched,
        child: MaterialApp(
          home: Scaffold(
            body: SourceTable(
              title: title,
              sources: [item],
              english: true,
              game: false,
              series: true,
              onUseSource: (s, watch) async {
                calls.add(watch);
                if (!watch) await pending.future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final eye = find.byKey(const ValueKey('source-watched-fixture/a'));
    final name = find.byKey(const ValueKey('source-name-fixture/a'));
    final download = find.byKey(const ValueKey('source-download-fixture/a'));
    await mouse.moveTo(tester.getCenter(eye));
    await tester.pumpAndSettle();
    for (final mark in [true, false]) {
      await tester.tap(eye);
      await tester.pumpAndSettle();
      expect(watched.sourceWatched(title, item), mark);
      expect(calls, isEmpty);
    }
    for (final target in [
      name,
      find.textContaining('Seeds 20'),
      find.textContaining('S01E02').last,
    ]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    expect(calls, [true, true, true]);
    await tester.tapAt(
      tester.getRect(download).centerLeft + const Offset(.5, 0),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(name);
    await tester.tap(download);
    expect(calls, [true, true, true, false]);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
  testWidgets(
    'unknown video quality uses the dash and playback fills a single slot',
    (tester) async {
      final item = CatalogSource(
        row: const SourceRow(
          id: 'web',
          provider: SourceProvider('fixture'),
          title: 'Unknown',
          watch: SourceKind.embed,
          download: DownloadKind.unavailable,
        ),
        uri: Uri.parse('https://example.test/video'),
      );
      final calls = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SourceTable(
              sources: [item],
              english: false,
              game: false,
              series: false,
              onUseSource: (_, watch) async => calls.add(watch),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final badge = find.byKey(const ValueKey('source-quality-fixture/web'));
      final watch = find.byKey(const ValueKey('source-watch-fixture/web'));
      expect(
        find.bySemanticsLabel(RegExp('Качество неизвестно')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: badge,
          matching: find.byIcon(Icons.video_library_outlined),
        ),
        findsNothing,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(badge));
      await tester.pumpAndSettle();
      expect(tester.getRect(watch), tester.getRect(badge));
      expect(
        find.byKey(const ValueKey('source-download-fixture/web')),
        findsNothing,
      );
      await tester.tap(watch);
      await tester.pumpAndSettle();
      expect(calls, [true]);
    },
  );
}
