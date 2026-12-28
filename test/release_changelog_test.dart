import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/android/android_app.dart';
import 'package:freescene/android/android_runtime.dart';
import 'package:freescene/app.dart';
import 'package:freescene/providers/demo.dart';
import 'package:freescene/settings/preferences.dart';
import 'package:freescene/widgets/release_changelog.dart';

void main() {
  test(
    'changelog version order handles future versions and build metadata',
    () {
      expect(ReleaseChangelog.shouldShow('2.2.10'), isFalse);
      expect(ReleaseChangelog.shouldShow('v2.0.9+68'), isTrue);
      expect(ReleaseChangelog.shouldShow('v2.1.0+69'), isTrue);
      expect(ReleaseChangelog.shouldShow('v2.2.0+70'), isTrue);
      expect(ReleaseChangelog.shouldShow('v2.2.1+71'), isFalse);
      expect(ReleaseChangelog.shouldShow('1.10.11'), isTrue);
      expect(ReleaseChangelog.shouldShow(null), isTrue);
    },
  );
  for (final platform in ['macOS', 'mobile', 'TV']) {
    testWidgets(
      '$platform opens Changelog once for an existing profile on upgrade',
      (tester) async {
        final tv = platform == 'TV';
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = platform == 'mobile'
            ? const Size(320, 640)
            : const Size(960, 540);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              AndroidRuntime.channel,
              (call) async => call.method == 'watchedSnapshot'
                  ? <String, String>{}
                  : {'available': false},
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(AndroidRuntime.channel, null),
        );
        var profile = Preferences(
          language: AppLanguage.en,
          lastSeenChangelog: '2.0.6',
        ).toJson();
        Future<void> save(Preferences value) async {
          profile = value.toJson();
        }

        Future<void> launch() async {
          final prefs = Preferences.fromJson(profile);
          await tester.pumpWidget(
            platform == 'macOS'
                ? FreeSceneApp(
                    initialPreferences: prefs,
                    savePreferences: save,
                    showChangelogOnStartup: true,
                    catalogRepository: DemoCatalog(),
                  )
                : AndroidApp(
                    runtime: AndroidRuntime(
                      profile: Directory('/fixture'),
                      cache: Directory('/fixture/cache'),
                      tv: tv,
                      lowRam: tv,
                      version: ReleaseChangelog.version,
                    ),
                    initialPreferences: prefs,
                    savePreferences: save,
                    showChangelogOnStartup: true,
                    repository: DemoCatalog(),
                  ),
          );
          await tester.pumpAndSettle();
        }

        await launch();
        expect(find.text('Changelog'), findsOneWidget);
        expect(
          find.text('FreeScene ${ReleaseChangelog.version}'),
          findsOneWidget,
        );
        expect(find.text('FreeScene 2.0.7'), findsOneWidget);
        expect(find.text('FreeScene 2.0.8'), findsOneWidget);
        expect(find.text('FreeScene 2.0.6'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(profile['lastSeenChangelog'], '2.0.6');
        await tester.pumpWidget(const SizedBox());
        await launch();
        if (tv) {
          final scroll = tester.state<ScrollableState>(
            find.descendant(
              of: find.byType(ReleaseChangelog),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(scroll.position.pixels, greaterThan(0));
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
        } else {
          await tester.tap(find.text('Got it'));
        }
        await tester.pumpAndSettle();
        expect(find.text('Changelog'), findsNothing);
        expect(profile['lastSeenChangelog'], ReleaseChangelog.version);
        expect(profile['language'], 'en');
        await tester.pumpWidget(const SizedBox());
        await launch();
        expect(find.text('Changelog'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }
}
