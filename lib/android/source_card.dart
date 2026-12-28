import '../widgets/app_icons.dart';

import 'package:flutter/material.dart';

import '../catalog/source_metadata.dart';
import '../catalog/source_quality_control.dart';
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
    final id = '${row.provider.name}-${row.id}';
    final quality = sourceQuality(source);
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
    final watchedIcon = Tooltip(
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
    // A disabled eye still owns its touch target. Do not let a tap there
    // bubble up to playback on the enclosing row.
    final watchedButton = title == null || watched == null
        ? GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: watchedIcon,
          )
        : watchedIcon;
    if (focus.enabled) {
      final details = sourceDetails(source, title, english, series: series);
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
              // The enclosing row owns OK. An action inside it (Watched or
              // a release update) has its own focus and must restore quality.
              final reveal =
                  onPlay != null && Focus.of(context).hasPrimaryFocus;
              return Row(
                children: [
                  SourceQualityControl(
                    key: ValueKey('source-quality-$id'),
                    quality: quality,
                    english: english,
                    revealed: reveal,
                    onPlay: onPlay,
                    tv: true,
                    width: compact ? 64 : 76,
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
                        if (details.isNotEmpty || reveal) ...[
                          const SizedBox(height: 4),
                          _tvDetails(
                            colors,
                            id,
                            details,
                            focusedQuality: reveal ? quality : null,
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
    final preview = row.provider.descriptor?.showThumbnail == true;
    final channel = [
      source.channel,
      source.audio,
    ].whereType<String>().join(' · ');
    final episode = series ? sourceEpisodeDisplay(source) : '—';
    return _PhoneSource(
      key: ValueKey('source-card-$id'),
      id: id,
      quality: quality,
      english: english,
      onPlay: onPlay,
      onDownload: onDownload,
      builder: (control, revealed) => RemoteButton(
        id: 'source-$id',
        focus: focus,
        onPressed: onPlay,
        selected: hasUpdate,
        selectedBackground: Color.alphaBlend(
          const Color(0x22703b1b),
          colors.surfaceContainerLow,
        ),
        selectedForeground: colors.onSurface,
        alignment: Alignment.centerLeft,
        child: Semantics(
          label: onPlay == null ? null : tr('Смотреть', 'Watch'),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final narrow = box.maxWidth < 160 + 150 * scale;
              final wide = box.maxWidth > 420 * scale;
              final caption = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: row.title,
                    child: Text(
                      row.title,
                      maxLines: narrow ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (channel.isNotEmpty)
                    Text(
                      channel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                ],
              );
              final metadata = SourceMetadata(
                source: source,
                english: english,
                singleLine: true,
                showQuality: revealed,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      control,
                      const SizedBox(width: 10),
                      if (preview && wide) ...[
                        _preview(context, box.maxWidth >= 600 ? 120 : 80),
                        const SizedBox(width: 10),
                      ],
                      Expanded(child: caption),
                      if (!narrow) ...[const SizedBox(width: 8), watchedButton],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (preview && !wide) ...[
                        _preview(context, 72),
                        const SizedBox(width: 10),
                      ],
                      Expanded(child: metadata),
                      if (narrow) ...[const SizedBox(width: 6), watchedButton],
                    ],
                  ),
                  if (episode != '—') ...[
                    const SizedBox(height: 6),
                    Text(
                      "${tr('Сезон / серия', 'Season / episode')}: $episode",
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ],
                  if (updateButton != null) ...[
                    const SizedBox(height: 8),
                    updateButton,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _tvDetails(
    ColorScheme colors,
    String id,
    String details, {
    required String? focusedQuality,
  }) {
    final info = TruncatedText(
      details,
      textKey: ValueKey('source-info-$id'),
      tooltipOrder: 1,
      style: TextStyle(
        fontFamily: 'Play',
        fontSize: 15,
        color: colors.onSurfaceVariant,
      ),
    );
    if (focusedQuality == null) return info;

    // Keep the resolution visible even when the episode list is ellipsized.
    final label = Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        focusedQuality.isEmpty ? '—' : focusedQuality,
        key: ValueKey('source-info-quality-$id'),
        semanticsLabel: focusedQuality.isEmpty
            ? tr('Качество неизвестно', 'Unknown quality')
            : null,
        style: TextStyle(
          fontFamily: 'Play',
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: colors.primary,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: bounds.maxWidth),
            child: FittedBox(fit: BoxFit.scaleDown, child: label),
          ),
          Expanded(child: info),
        ],
      ),
    );
  }
}

/// Keep disclosure local to this source, including when a late result reorders
/// the list. Tapping outside the badge still performs the tapped action.
class _PhoneSource extends StatefulWidget {
  const _PhoneSource({
    required this.builder,
    required this.id,
    required this.quality,
    required this.english,
    required this.onPlay,
    required this.onDownload,
    super.key,
  });
  final Widget Function(Widget control, bool revealed) builder;
  final String id, quality;
  final bool english;
  final VoidCallback? onPlay, onDownload;

  @override
  State<_PhoneSource> createState() => _PhoneSourceState();
}

class _PhoneSourceState extends State<_PhoneSource> {
  bool revealed = false;

  void reveal(bool value) {
    if (revealed != value) setState(() => revealed = value);
  }

  VoidCallback? action(VoidCallback? run) => run == null
      ? null
      : () {
          reveal(false);
          run();
        };

  @override
  Widget build(BuildContext context) {
    final control = TapRegion(
      enabled: revealed,
      onTapOutside: (_) => reveal(false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: reveal,
        child: SourceQualityControl(
          key: ValueKey('source-quality-${widget.id}'),
          quality: widget.quality,
          english: widget.english,
          width: 96,
          revealed: revealed,
          onReveal: () => reveal(true),
          onPlay: action(widget.onPlay),
          onDownload: action(widget.onDownload),
          playKey: ValueKey('source-play-${widget.id}'),
          downloadKey: ValueKey('remote-download-${widget.id}'),
        ),
      ),
    );
    return widget.builder(control, revealed);
  }
}
