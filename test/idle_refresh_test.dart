import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/watched.dart';
import 'package:freescene/torrent/native_torrent.dart';

class _Service extends NativeTorrentService {
  int reads = 0;
  bool active = false;
  Completer<void>? hold;
  @override
  Future<dynamic> call(String method, [Map<String, dynamic>? args]) async {
    if (method != 'status') return null;
    reads++;
    final wasActive = active;
    if (hold case final pending?) await pending.future;
    return {
      'tasks': [
        if (wasActive)
          {
            'id': 'a',
            'title': 'Example',
            'origin': {'local': 'magnet'},
            'phase': 'downloading',
            'done': 0,
            'total': 5,
            'rate': 1,
            'error': '',
            'event': '',
            'metadata': true,
            'files': [],
          },
      ],
    };
  }
}

void main() {
  testWidgets('a command during an idle poll requests a fresh snapshot', (
    tester,
  ) async {
    final service = _Service()..hold = Completer<void>();
    final controller = TorrentController(service, () => {});
    controller.start();
    await tester.pump();
    expect(service.reads, 1);
    service.active = true;
    final resumed = controller.command('resume');
    await tester.pump();
    service.hold!.complete();
    await resumed;
    expect(controller.tasks.single.id, 'a');
    expect(service.reads, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(service.reads, 3);
    controller.dispose();
  });

  testWidgets(
    'idle checks slow down, an action resumes fast polling and shutdown stops it',
    (tester) async {
      final service = _Service();
      final controller = TorrentController(service, () => {});
      var events = 0;
      controller.addListener(() => events++);
      addTearDown(controller.dispose);
      controller.start();
      await tester.pump();
      expect(events, 1);
      await tester.pump(const Duration(seconds: 14));
      expect(service.reads, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(service.reads, 2);
      expect(events, 1);
      service.active = true;
      await controller.command('resume');
      expect(service.reads, 3);
      await tester.pump(const Duration(seconds: 1));
      expect(service.reads, 4);
      service.active = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 10));
      expect(service.reads, 5);
      controller.stopForShutdown();
      await tester.pump(const Duration(seconds: 30));
      expect(service.reads, 5);
    },
  );
  testWidgets(
    'an automatic mark during a snapshot is coalesced and never lost',
    (tester) async {
      const channel = MethodChannel('fixture/changes');
      final pending = Completer<Map<String, String>>();
      final messenger = tester.binding.defaultBinaryMessenger;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (++reads == 1) return pending.future;
        return {'variant': '["movies","a"]'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final controller = WatchedController(channel);
      addTearDown(controller.dispose);
      final first = controller.refresh();
      await tester.pump();
      await controller.refresh();
      await controller.refresh();
      pending.complete({});
      await first;
      await tester.pump();
      expect(
        controller.titleWatched(
          const CatalogTitle(id: 'a', kind: CatalogKind.movies, name: 'A'),
        ),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 30));
      expect(reads, 2);
    },
  );
}
