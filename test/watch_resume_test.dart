import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/history/watch_history.dart';

const series = CatalogTitle(id: '42', kind: CatalogKind.series, name: 'Шоу');
const movie = CatalogTitle(id: '42', kind: CatalogKind.movies, name: 'Шоу');
const source = CatalogSource(
  row: SourceRow(
    id: 'episode',
    title: 'Шоу',
    provider: SourceProvider('fixture'),
    watch: SourceKind.embed,
    download: DownloadKind.unavailable,
  ),
);

Map<String, Object?> entry(
  int id, {
  int? time,
  Object? position = 834000,
  Object? duration = 3600000,
  CatalogTitle title = series,
}) => {
  ...sourceWatchHistory(title, source, false),
  'id': id.toRadixString(16).padLeft(64, '0'),
  'watchedAt': time ?? id,
  'season': 1,
  'episode': id,
  'positionMs': ?position,
  'durationMs': ?duration,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/watch-resume');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late WatchHistoryController history;
  late List<Map<String, Object?>> rows;
  var fail = false;
  setUp(() {
    rows = [];
    fail = false;
    history = WatchHistoryController(channel);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (fail) throw PlatformException(code: 'history_read');
      if (call.method == 'watchHistoryRemove') {
        final ids = (call.arguments as Map)['ids'] as List;
        rows.removeWhere((e) => ids.contains(e['id']));
        return {'removed': ids.length};
      }
      return {'entries': rows};
    });
  });
  tearDown(() {
    history.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'uses the exact catalogue and source identities with current artwork',
    () {
      final item = WatchEntry.parse(entry(4))!;
      final poster = CatalogTitle(
        id: series.id,
        kind: series.kind,
        name: series.name,
        poster: Uri.parse('https://fixture.invalid/poster'),
      );
      expect(item.resolveTitle([movie, poster]), same(poster));
      expect(item.resolveTitle([movie])!.poster, isNull);
      expect(item.matchesSource(source), isTrue);
      for (final fields in [
        {'sourceId': 'other'},
        {'sourceProvider': 'other'},
        {'sourceType': 'torrent'},
      ]) {
        expect(
          WatchEntry.parse({...entry(4), ...fields})!.matchesSource(source),
          isFalse,
        );
      }
      expect(item.progress, closeTo(834 / 3600, .0001));
      expect(item.resumeLabel(false), 'Сезон 1 · Серия 4 · 13:54');
      expect(item.resumeLabel(true), 'Season 1 · Episode 4 · 13:54');
      expect(item.durationLabel, '1:00:00');
    },
  );

  test(
    'unknown duration keeps time, invalid or completed data stays history only',
    () async {
      await history.refresh();
      expect(history.resumeEntry, isNull);
      rows = [
        entry(1, duration: null),
        entry(2, position: 0),
        entry(3, position: null),
        entry(4, position: 3600000),
        entry(5, position: 3700000),
        entry(6, duration: 604800001),
        entry(7, position: -1000),
        entry(8, position: true),
        entry(9, duration: '360000'),
        entry(10, position: 90000.1),
        entry(11, position: 999),
      ];
      await history.refresh();
      expect(history.entries.length, rows.length);
      final resume = history.resumeEntry!;
      expect(resume.episode, 1);
      expect(resume.progress, isNull);
      expect(resume.positionLabel, '13:54');
      expect(resume.durationLabel, isEmpty);
    },
  );

  test(
    'dismissal is local to the banner and expires on a new launch',
    () async {
      rows = [entry(2), entry(1, title: movie)];
      await history.refresh();
      history.dismissResume();
      expect(history.resumeEntry, isNull);
      expect(history.resumeDismissed, isTrue);
      expect(history.resumeFor(series)!.episode, 2);
      expect(history.resumeFor(movie)!.episode, 1);
      await history.refresh();
      expect(history.resumeEntry, isNull);
      history.restoreResume();
      expect(history.resumeEntry!.episode, 2);
      history.dismissResume();
      rows[0] = entry(2, time: 4, position: 1230000);
      await history.refresh();
      expect(history.resumeEntry!.positionMs, 1230000);
      await history.remove({history.resumeEntry!.id});
      expect(history.resumeFor(series), isNull);
      expect(history.resumeEntry!.episode, 1);
      fail = true;
      await history.refresh();
      expect(history.resumeEntry, isNull);
      expect(history.resumeFor(movie), isNull);
      expect(history.entries, hasLength(1));
    },
  );

  test('player close during a snapshot queues one follow-up read', () async {
    final first = Completer<void>();
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (++reads == 1) await first.future;
      return {
        'entries': [entry(reads)],
      };
    });
    final pending = history.refresh();
    await history.refresh();
    await history.refresh();
    first.complete();
    await pending;
    expect(reads, 2);
    expect(history.resumeEntry!.episode, 2);
  });

  test('a completed newer copy and deletion suppress stale progress', () async {
    rows = [entry(1), entry(1, time: 3, position: null)];
    await history.refresh();
    expect(history.resumeEntry, isNull);
    rows = [entry(1)];
    await history.refresh();
    history.dismissResume();
    rows.clear();
    await history.refresh();
    expect(history.resumeDismissed, isFalse);
    expect(history.resumeEntry, isNull);
  });
}
