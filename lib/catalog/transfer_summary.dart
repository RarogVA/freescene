import 'package:flutter/material.dart';

import '../domain/availability.dart';
import '../domain/provider_display.dart';
import 'catalog_models.dart';
import 'quality_check.dart';
import 'source_format.dart';
import 'source_metadata.dart';
import 'availability_indicator.dart';

class TransferSummary extends StatelessWidget {
  const TransferSummary(this.row, {required this.english, super.key});
  final SourceRow row;
  final bool english;
  @override
  Widget build(BuildContext context) {
    if (!row.isTorrent) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    final counts = row.visibleCounts;
    final bars = TorrentAvailability(counts).bars;
    final color = bars == null
        ? c.onSurfaceVariant
        : bars >= 4
        ? const Color(0xff84d9ad)
        : bars >= 2
        ? const Color(0xffedc471)
        : const Color(0xffff9a88);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AvailabilityIndicator(source: row, english: english),
        const SizedBox(width: 10),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              english
                  ? (bars == null
                        ? 'Availability unknown'
                        : 'Availability $bars/5')
                  : (bars == null
                        ? 'Доступность неизвестна'
                        : 'Доступность $bars/5'),
              style: TextStyle(
                fontFamily: 'Play',
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              english
                  ? 'Seeds ${counts.seedsLabel}  ·  Peers ${counts.peersLabel}'
                  : 'Сиды ${counts.seedsLabel}  ·  Пиры ${counts.peersLabel}',
              style: TextStyle(
                fontSize: 12.5,
                color: c.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String sourceQuality(CatalogSource s) {
  if (s.row.provider.descriptor?.qualityInPlayer == true) return '';
  final raw = s.row.quality?.trim() ?? '';
  if (RegExp(r'^\d{3,4}[pP]$').hasMatch(raw)) return raw;
  return compactQuality(raw) ?? '';
}

String sourceCaption(CatalogSource s, bool english) {
  final audio = s.audio?.trim() ?? '';
  if (audio.isEmpty) {
    final channel = s.channel?.trim() ?? '';
    return channel.isEmpty ? s.row.title : channel;
  }
  return switch (audio.toLowerCase()) {
    'english' || 'eng' || 'en' => english ? 'English' : 'Английский',
    'ru' || 'rus' || 'russian' => english ? 'Russian' : 'Русский',
    'дублированный перевод' || 'дубляж' => english ? 'Dubbed' : 'Дубляж',
    _ => audio[0].toUpperCase() + audio.substring(1),
  };
}

String sourceDetails(
  CatalogSource s,
  CatalogTitle? title,
  bool english, {
  bool series = false,
}) {
  final row = s.row;
  final size = catalogBytes(row.sizeBytes);
  final episode = series || title?.kind == CatalogKind.series
      ? sourceEpisodeDisplay(s)
      : '—';
  return [
    providerDisplayLabel(row.provider),
    if (title != null && cameraSource(s, title))
      english ? 'CAM copy' : 'Экранная запись',
    if ((row.durationSeconds ?? 0) > 0) sourceDuration(row.durationSeconds),
    if (row.sizeBytes != null)
      english
          ? size
          : size
                .replaceAll('GB', 'ГБ')
                .replaceAll('MB', 'МБ')
                .replaceAll('.', ','),
    if (episode != '—') episode,
  ].join('  ·  ');
}
