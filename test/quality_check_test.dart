import 'package:flutter_test/flutter_test.dart';
import 'package:freescene/catalog/catalog_models.dart';
import 'package:freescene/catalog/quality_check.dart';

void main() {
  test('localized badges', () {
    expect(WarningKind.camera.label(true), 'CAM copy');
    expect(WarningKind.camera.label(false), 'Экранка');
    expect(WarningKind.standard.label(true), 'SD only');
    expect(WarningKind.low.label(true), 'Low quality');
  });
  final movie = CatalogTitle(kind: CatalogKind.movies, id: '1', name: 'Фильм');
  CatalogSource source(String name, String? res) => CatalogSource(
    row: SourceRow(
      id: name,
      provider: const SourceProvider('test'),
      title: name,
      quality: res,
      watch: SourceKind.direct,
      download: DownloadKind.unavailable,
    ),
  );
  final ts = source("Title.2026.TS.1080p.mkv", "1920x800"),
      hd = source("Title.WEB.mkv", "1280x536"),
      sd = source("Title.DVD", "720x302"),
      unknown = source('Новая версия', null);
  test('cam markers, including HDTS and Cyrillic', () {
    for (final word in [
      'CAM',
      'screen',
      'screen-rip',
      'screenrip',
      'SCREEN',
      'TS',
      'tele-sync',
      'TSRip',
      'HDTS1080p',
      'TS 720p',
      'HDTS',
      'HDCAM',
      'CAMRip',
      'экранка',
      'HD-TS',
      'HD.TS',
      'Telesync',
    ]) {
      expect(screenCopy('Title.$word.2026.mkv'), isTrue, reason: word);
    }
    for (final word in [
      'cinema.ts',
      'Best.Stunts.mp4',
      'камера',
      'TELECINE',
      'Webcam',
      'screenplay',
      'widescreen',
      'Titans',
      'Lights',
      'фильм.screenwriter.mkv',
      'can’t see',
    ]) {
      expect(screenCopy(word), isFalse, reason: word);
    }
    expect(screenCopy('CAM.2020.mp4', ['CAM']), isFalse);
    expect(
      screenCopy('The.Blue.Screen.2025.mp4', ['The Blue Screen']),
      isFalse,
    );
    expect(
      screenCopy('The.Blue.Screen.2025.TS.mkv', ['The Blue Screen']),
      isTrue,
    );
  });
  test('a high-resolution recording is still TS', () {
    expect(
      lowLabel([ts, source("Two.CAM.avi", "360p")], movie),
      WarningKind.camera,
    );
  });
  test('a high quality option clears the badge', () {
    expect(lowLabel([ts, hd, sd], movie), isNull);
    expect(lowLabel([sd, hd], movie), isNull);
  });
  test('no warning with missing data', () {
    expect(lowLabel([sd, unknown], movie), isNull);
    expect(lowLabel([ts, unknown], movie), isNull);
    expect(lowLabel([ts], movie, complete: false), isNull);
    expect(lowLabel([], movie), isNull);
  });
  test('SD only and mixed low cases are distinct', () {
    expect(lowLabel([sd], movie), WarningKind.standard);
    expect(lowLabel([ts, sd], movie), WarningKind.low);
  });
}
