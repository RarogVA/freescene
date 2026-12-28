import 'package:flutter_test/flutter_test.dart';
import 'package:freescene_provider_api/freescene_provider_api.dart';

void main() {
  test(
    'camera metadata defaults to unknown and survives detail enrichment',
    () {
      const title = CatalogTitle(
        id: '1',
        name: 'Movie',
        kind: CatalogKind.movies,
      );
      expect(title.hasOnlyCamReleases, isFalse);
      final checked = title.copyWith(hasOnlyCamReleases: true);
      expect(checked.copyWith(year: 2026).hasOnlyCamReleases, isTrue);
      expect(
        checked.copyWith(hasOnlyCamReleases: false).hasOnlyCamReleases,
        isFalse,
      );
    },
  );

  test('the TS container and official names are not camera copy tags', () {
    for (final caption in [
      'The.Blue.Screen.2026.TS',
      'The Blue Screen (2026) .ts?track=2',
      'Камрип / The Blue Screen (2026).mp4',
      'Movie.2026.TELECINE.mkv',
      'Movie.2026.m2ts',
    ]) {
      expect(
        screenCopy(caption, ['Камрип', 'The Blue Screen']),
        isFalse,
        reason: caption,
      );
    }
    for (final caption in [
      'The.Blue.Screen.2026.HDTS.1080p.mkv',
      'The.Blue.Screen.2026.TS.ts',
      'Камрип / The Blue Screen (2026).TS.mp4',
      'Movie.2026.Telesync.avi',
    ]) {
      expect(
        screenCopy(caption, ['Камрип', 'The Blue Screen']),
        isTrue,
        reason: caption,
      );
    }
  });
}
