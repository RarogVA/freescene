import 'catalog_models.dart';
import 'source_metadata.dart';

export 'catalog_models.dart' show screenCopy;

enum WarningKind {
  camera('Экранка', 'CAM copy'),
  standard('Только SD', 'SD only'),
  low('Низкое качество', 'Low quality');

  const WarningKind(this.ru, this.en);
  final String ru, en;
  String label(bool english) => english ? en : ru;
}

bool cameraSource(CatalogSource source, CatalogTitle title) =>
    screenCopy(source.row.title, [
      title.name,
      ?title.englishName,
      ?title.originalName,
    ]) ||
    screenCopy(source.row.quality ?? '');

WarningKind? lowLabel(
  List<CatalogSource> entries,
  CatalogTitle title, {
  bool complete = true,
}) {
  final list = entries.where((s) => s.canWatch).toList();
  if (!complete || list.isEmpty) return null;
  bool cam(CatalogSource s) => cameraSource(s, title);
  bool sd(CatalogSource s) =>
      s.row.provider.descriptor?.qualityInPlayer != true &&
      const ['360p', '480p'].contains(compactQuality(s.row.quality));
  if (list.every(cam)) return WarningKind.camera;
  if (list.every(sd)) return WarningKind.standard;
  if (list.every((s) => cam(s) || sd(s))) return WarningKind.low;
  return null;
}
