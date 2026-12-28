import '../widgets/app_icons.dart';

import 'package:flutter/material.dart';

import '../catalog/source_metadata.dart';
import '../catalog/watched.dart';
import '../catalog/truncated_text.dart';
import '../catalog/catalog_models.dart';
import '../catalog/cached_poster.dart';
import '../catalog/poster_cache.dart';
import '../catalog/source_format.dart';
import 'remote_focus.dart';
import '../catalog/transfer_summary.dart';

/// Source metadata and remote/touch actions share one card boundary.
class AndroidSourceCard extends StatelessWidget {
  const AndroidSourceCard({
    required this.source,
    required this.focus,
    required this.english,
    required this.series,
    required this.onPlay,
    this.onDownload,
    this.title,
    this.posterCache,
    this.previewDecodeWidth = 240,
    this.updateLabel,
    this.updateTooltip,
    this.onUpdate,
    this.previouslyPlayed = false,
    super.key,
  });
  final CatalogSource source;
  final CatalogTitle? title;
  final RemoteFocus focus;
  final bool english, series, previouslyPlayed;
  final VoidCallback? onPlay, onDownload;
  final PosterDiskCache? posterCache;
  final int previewDecodeWidth;
  final String? updateLabel, updateTooltip;
  final VoidCallback? onUpdate;
  String tr(String ru, String en) => english ? en : ru;

  Widget _preview(BuildContext context, double width) {
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.ondemand_video, size: 28)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: source.thumbnail == null
            ? placeholder
            : CachedPoster(
                uri: source.thumbnail!,
                cache: posterCache,
                decodeWidth: previewDecodeWidth,
                placeholder: placeholder,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = source.row;
    final colors = Theme.of(context).colorScheme;
    final watched = WatchedScope.of(context);
    final marked =
        title != null && watched?.sourceWatched(title!, source) == true;
    final updateButton = updateLabel == null || onUpdate == null
        ? null
        : Tooltip(
            message: updateTooltip ?? updateLabel!,
            child: RemoteButton(
              id: 'update-${row.provider.name}-${row.id}',
              focus: focus,
              radius: 24,
              selected: true,
              selectedBackground: const Color(0xff703b1b),
              selectedForeground: const Color(0xffffc18a),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              onPressed: onUpdate,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(AppIcons.trackerUpdate, size: 18),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      updateLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          );
    final hasUpdate = updateLabel != null;
    final watchedButton = Tooltip(
      message: tr('Просмотрено', 'Watched'),
      child: RemoteButton(
        id: 'watched-${row.provider.name}-${row.id}',
        focus: focus,
        radius: 24,
        selected: marked,
        selectedForeground: colors.primary,
        onPressed: title == null || watched == null
            ? null
            : () async {
                try {
                  await watched.toggle(title!, source);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          tr(
                            'Не удалось сохранить отметку',
                            'Could not save watched status',
                          ),
                        ),
                      ),
                    );
                  }
                }
              },
        child: Icon(Icons.visibility_outlined, size: 22),
      ),
    );
    if (focus.enabled) {
      final quality = sourceQuality(source);
      final subtitle = sourceDetails(source, title, english);
      final id = '${row.provider.name}-${row.id}';
      return OverflowTooltip(
        child: RemoteButton(
          key: ValueKey('source-card-$id'),
          id: 'source-$id',
          focus: focus,
          onPressed: onPlay,
          radius: 16,
          selected: hasUpdate,
          selectedBackground: Color.alphaBlend(
            const Color(0x22703b1b),
            colors.surfaceContainerLow,
          ),
          selectedForeground: colors.onSurface,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < 700;
              final large = MediaQuery.textScalerOf(context).scale(14) > 17;
              return Row(
                children: [
                  Container(
                    key: ValueKey('source-quality-$id'),
                    width: compact ? 58 : 70,
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHigh,
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: quality.isEmpty
                        ? Icon(
                            Icons.video_library_outlined,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          )
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              quality,
                              style: const TextStyle(
                                fontFamily: 'Play',
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                  ),
                  SizedBox(width: compact ? 10 : 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: TruncatedText(
                                sourceCaption(source, english),
                                style: const TextStyle(
                                  fontFamily: 'Play',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            if (previouslyPlayed) ...[
                              const SizedBox(width: 8),
                              Icon(
                                Icons.check_rounded,
                                color: colors.primary,
                                size: 16,
                                semanticLabel: compact || large
                                    ? tr('Вы смотрели', 'Previously played')
                                    : null,
                              ),
                              if (!compact && !large) ...[
                                const SizedBox(width: 4),
                                Text(
                                  tr('Вы смотрели', 'Previously played'),
                                  style: TextStyle(
                                    color: colors.primary,
                                    fontFamily: 'Play',
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          TruncatedText(
                            subtitle,
                            textKey: ValueKey('source-info-$id'),
                            tooltipOrder: 1,
                            style: TextStyle(
                              fontFamily: 'Play',
                              fontSize: 15,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (row.isTorrent) ...[
                    const SizedBox(width: 10),
                    SizedBox(
                      width: (box.maxWidth * (updateButton == null ? .29 : .23))
                          .clamp(100.0, large ? 280.0 : 205.0),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: TransferSummary(row, english: english),
                      ),
                    ),
                  ],
                  if (updateButton != null) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .24),
                      child: updateButton,
                    ),
                  ],
                  const SizedBox(width: 8),
                  watchedButton,
                ],
              );
            },
          ),
        ),
      );
    }
    Widget action(
      String id,
      IconData icon,
      String label,
      VoidCallback? onPressed,
    ) => RemoteButton(
      id: id,
      focus: focus,
      onPressed: onPressed,
      radius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 20), const SizedBox(width: 6), Text(label)],
      ),
    );
    return Container(
      key: ValueKey('source-card-${row.provider.name}-${row.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: hasUpdate
            ? Color.alphaBlend(
                const Color(0x22703b1b),
                colors.surfaceContainerLow,
              )
            : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasUpdate ? const Color(0x66ffc18a) : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final name = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: row.title,
                    child: Text(
                      row.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (source.channel != null || source.audio != null)
                    Text(
                      [
                        source.channel,
                        source.audio,
                      ].whereType<String>().join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              );
              return Row(
                children: [
                  if (row.provider.descriptor?.showThumbnail == true) ...[
                    _preview(context, box.maxWidth >= 600 ? 120 : 72),
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: name),
                  if (series && box.maxWidth >= 620)
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: SizedBox(
                        width: 100,
                        child: Text(
                          '${tr('Сезон / серия', 'Season / episode')}\n${sourceEpisodeDisplay(source)}',
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          SourceMetadata(source: source, english: english, singleLine: true),
          if (series)
            LayoutBuilder(
              builder: (context, box) => box.maxWidth >= 620
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${tr('Сезон / серия', 'Season / episode')}: ${sourceEpisodeDisplay(source)}',
                      ),
                    ),
            ),
          if (updateButton != null) ...[
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerLeft, child: updateButton),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    action(
                      'source-${row.provider.name}-${row.id}',
                      Icons.play_arrow,
                      tr('Смотреть', 'Watch'),
                      onPlay,
                    ),
                    if (onDownload != null)
                      action(
                        'download-${row.provider.name}-${row.id}',
                        AppIcons.download,
                        tr('Скачать', 'Download'),
                        onDownload,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              watchedButton,
            ],
          ),
        ],
      ),
    );
  }
}
