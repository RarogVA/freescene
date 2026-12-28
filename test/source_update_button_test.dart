import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_theme.dart';
import 'package:freescene/android/remote_focus.dart';
import 'package:freescene/android/source_card.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/theme/freescene_theme.dart';

const title = CatalogTitle(
  id: 'series',
  kind: CatalogKind.series,
  name: 'Series',
);

CatalogSource source(String id) => CatalogSource(
  row: SourceRow(
    id: id,
    provider: const SourceProvider('fixture'),
    title: 'A release with a new episode S01E06',
    watch: SourceKind.magnet,
    download: DownloadKind.magnet,
    quality: '1920x1080',
    sizeBytes: 1400000000,
    season: 1,
    episode: 6,
    catalogueCounts: const PeerCounts(seeds: 24),
  ),
  uri: Uri.parse('magnet:?xt=urn:btih:$id'),
);

void main() {
  testWidgets('phone update button lives in the release card', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final remote = RemoteFocus(enabled: false);
    addTearDown(remote.dispose);
    var opened = 0, played = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: FreeSceneTheme.create(true),
        home: Scaffold(
          body: AndroidSourceCard(
            source: source('a'),
            title: title,
            focus: remote,
            english: false,
            series: true,
            onPlay: () => played++,
            updateLabel: 'S01E06',
            updateTooltip: 'Новая серия · S01E06 — смотреть',
            onUpdate: () => opened++,
          ),
        ),
      ),
    );
    final update = find.byKey(const ValueKey('remote-update-fixture-a'));
    expect(update, findsOneWidget);
    expect(find.text('S01E06'), findsOneWidget);
    final card = tester.getRect(
      find.byKey(const ValueKey('source-card-fixture-a')),
    );
    expect(card.contains(tester.getCenter(update)), isTrue);
    final eye = find.byKey(const ValueKey('remote-watched-fixture-a'));
    expect(tester.getRect(update).overlaps(tester.getRect(eye)), isFalse);
    await tester.tap(update);
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(played, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV update button is one focus stop before Watched', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final remote = RemoteFocus();
    addTearDown(remote.dispose);
    var opened = 0;
    final theme = androidTheme(dark: true, tv: true);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        shortcuts: {
          ...WidgetsApp.defaultShortcuts,
          const SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        },
        home: Scaffold(
          body: FocusTraversalGroup(
            policy: RemoteTraversalPolicy(remote),
            child: AndroidSourceCard(
              source: source('a'),
              title: title,
              focus: remote,
              english: true,
              series: true,
              onPlay: () {},
              updateLabel: 'S01E06',
              updateTooltip: 'New episode · S01E06 — watch',
              onUpdate: () => opened++,
            ),
          ),
        ),
      ),
    );
    final update = find.byKey(const ValueKey('remote-update-fixture-a'));
    final watched = find.byKey(const ValueKey('remote-watched-fixture-a'));
    expect(update, findsOneWidget);
    expect(watched, findsOneWidget);
    expect(
      tester.getRect(update).right,
      lessThanOrEqualTo(tester.getRect(watched).left),
    );
    // D-pad: from the row, Right reaches the update action before Watched.
    final row = find.byKey(const ValueKey('remote-source-fixture-a'));
    tester.widget<OutlinedButton>(row).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(remote.last, 'source-fixture-a');
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(remote.last, 'update-fixture-a');
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.text('1080p'), findsOneWidget);
    final node = tester.widget<OutlinedButton>(update).focusNode!;
    expect(node.hasPrimaryFocus, isTrue);
    final side = tester.widget<OutlinedButton>(update).style!.side!.resolve({
      WidgetState.focused,
    })!;
    expect(side.color, theme.colorScheme.primary);
    expect(side.width, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(opened, 1);
    // A long update action and large text leave very little room for details.
    await tester.binding.setSurfaceSize(const Size(446, 540));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(remote.last, 'source-fixture-a');
    final quality = find.byKey(const ValueKey('source-info-quality-fixture-a'));
    expect(tester.widget<Text>(quality).data, '1080p');
    expect(quality.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
