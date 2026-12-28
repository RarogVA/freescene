import 'package:flutter/material.dart';

import '../android/remote_focus.dart';
import '../catalog/cached_poster.dart';
import '../catalog/catalog_models.dart';
import '../catalog/poster_cache.dart';
import '../history/watch_history.dart';
import 'catalog_style.dart';

part 'catalog_intro.dart';

const _lavender = Color(0xffc7bcff);
const _ink = Color(0xff211c38);
const _lightText = Color(0xfff7f5ff);
const _glass = Color(0xcc20232d);

String _episode(WatchEntry? entry, bool english) => [
  if (entry?.season case final season?)
    english ? 'Season $season' : 'Сезон $season',
  if (entry?.episode case final episode?)
    english ? 'Episode $episode' : 'Серия $episode',
].join(' · ');

String _time(WatchEntry entry, bool english) => [
  if (entry.positionLabel.isNotEmpty) entry.positionLabel,
  if (entry.durationLabel.isNotEmpty) entry.durationLabel,
].join(english ? ' of ' : ' из ');

/// A crop of the cached catalogue poster, without another network image or a
/// full-size placeholder icon while loading. Only the foreground has semantics.
class _Backdrop extends StatelessWidget {
  const _Backdrop(this.title, this.cache);
  final CatalogTitle title;
  final PosterDiskCache? cache;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      fit: BoxFit.cover,
      alignment: const Alignment(0, -.54),
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: 240,
        height: 360,
        child: CachedPoster(
          uri: title.poster!,
          fallback: title.posterFallback,
          cache: cache,
          decodeWidth: 240,
          placeholder: const SizedBox.shrink(),
        ),
      ),
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action({
    required this.id,
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.remote,
    this.primary = false,
    this.square = false,
    this.compact = false,
    this.home = false,
    super.key,
  });

  final String id, label;
  final IconData icon;
  final VoidCallback? onPressed;
  final RemoteFocus? remote;
  final bool primary, square, compact, home;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = primary
        ? home
              ? colors.primary
              : _lavender
        : home
        ? colors.surfaceContainerHigh
        : _glass;
    final foreground = primary
        ? home
              ? colors.onPrimary
              : _ink
        : home
        ? colors.onSurface
        : _lightText;
    final padding = square
        ? EdgeInsets.zero
        : EdgeInsets.symmetric(
            vertical: 8,
            horizontal: compact
                ? 6
                : primary
                ? 18
                : 15,
          );
    final child = square
        ? Icon(icon, size: 22)
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!compact || primary) ...[
                Icon(icon, size: primary ? 24 : 20),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Play',
                    fontSize: compact ? 14 : 16,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
              ),
            ],
          );
    final button = remote != null
        ? RemoteButton(
            id: id,
            focus: remote!,
            radius: 13,
            selected: true,
            selectedBackground: background,
            selectedForeground: foreground,
            padding: padding,
            onPressed: onPressed,
            child: child,
          )
        : OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: foreground,
              backgroundColor: background,
              minimumSize: const Size(48, 48),
              padding: padding,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              side: BorderSide(
                color: primary
                    ? Colors.transparent
                    : home
                    ? colors.outline
                    : Colors.white30,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
            child: child,
          );
    if (!square) return button;
    return Tooltip(
      message: label,
      child: SizedBox.square(dimension: 48, child: button),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(
    this.entry,
    this.english, {
    this.caption,
    this.tv = false,
    this.detail = false,
  });

  final WatchEntry entry;
  final bool english, tv, detail;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final progress = entry.progress;
    final text = _time(entry, english);
    final clock = Text(
      text,
      style: TextStyle(
        color: detail ? _lightText : colors.onSurface,
        fontSize: tv ? 16 : 13.5,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final bar = progress == null
        ? null
        : LinearProgressIndicator(
            key: ValueKey(detail ? 'resume-card-progress' : 'resume-progress'),
            value: progress,
            minHeight: 5,
            color: detail ? _lavender : colors.primary,
            backgroundColor: detail
                ? Colors.white24
                : colors.onSurface.withValues(alpha: .16),
            borderRadius: BorderRadius.circular(8),
            semanticsLabel: english
                ? 'Playback progress'
                : 'Прогресс просмотра',
          );
    if (detail && bar != null) {
      return LayoutBuilder(
        builder: (_, box) => Row(
          children: [
            Expanded(child: bar),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .65),
              child: clock,
            ),
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (caption != null)
              Text(
                caption!,
                style: TextStyle(
                  fontSize: 14.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            if (text.isNotEmpty) clock,
          ],
        ),
        if (bar != null) ...[const SizedBox(height: 8), bar],
      ],
    );
  }
}

/// Home-only continue watching panel. Opening the title, resuming playback and
/// hiding the panel are independent actions for keyboard, touch and TV remotes.
class ResumePanel extends StatelessWidget {
  const ResumePanel({
    required this.entry,
    required this.english,
    required this.onResume,
    required this.onDismiss,
    this.title,
    this.onOpen,
    this.cache,
    this.remote,
    this.tv = false,
    super.key,
  });

  final WatchEntry entry;
  final bool english, tv;
  final CatalogTitle? title;
  final VoidCallback? onOpen, onResume;
  final VoidCallback onDismiss;
  final PosterDiskCache? cache;
  final RemoteFocus? remote;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final work = title ?? entry.catalogTitle;
    final part = _episode(entry, english);
    final caption = part.isNotEmpty
        ? part
        : [
            if (work?.kind == CatalogKind.movies) english ? 'Film' : 'Фильм',
            if (work?.kind == CatalogKind.series) english ? 'Series' : 'Сериал',
            if (work?.year case final year?) '$year',
          ].join(' · ');
    final desktop = remote == null && !tv;
    final play = _Action(
      key: const ValueKey('resume-play'),
      id: 'resume',
      label: english ? 'Continue' : 'Продолжить',
      icon: Icons.play_arrow_rounded,
      onPressed: onResume,
      remote: remote,
      primary: true,
      home: true,
    );
    final dismiss = _Action(
      key: const ValueKey('resume-dismiss'),
      id: 'resume-dismiss',
      label: english ? 'Dismiss' : 'Закрыть',
      icon: Icons.close_rounded,
      onPressed: onDismiss,
      remote: remote,
      square: true,
      home: true,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final wide =
            (desktop || tv) &&
            box.maxWidth >= (tv ? 715 : 665) * scale.clamp(1, 2);
        final horizontal = wide && desktop;
        final posterWidth = horizontal
            ? 78.0
            : wide
            ? 76.0
            : 54.0;
        final summary = Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: posterWidth,
                height: horizontal ? 115 : posterWidth * 1.5,
                child: work != null
                    ? PosterArtwork(title: work, cache: cache)
                    : ColoredBox(
                        color: colors.surfaceContainerHigh,
                        child: const Icon(Icons.movie_outlined),
                      ),
              ),
            ),
            SizedBox(
              width: horizontal
                  ? 22
                  : wide
                  ? 18
                  : 12,
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 510),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (horizontal) ...[
                        Row(
                          children: [
                            Icon(
                              Icons.history_rounded,
                              size: 17,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                english
                                    ? 'CONTINUE WATCHING'
                                    : 'ПРОДОЛЖИТЬ ПРОСМОТР',
                                style: TextStyle(
                                  fontFamily: 'Play',
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.55,
                                  fontSize: 11,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                      ],
                      Text(
                        work?.title(english) ?? entry.title,
                        maxLines: horizontal ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Play',
                          fontWeight: FontWeight.bold,
                          height: 1.14,
                          color: colors.onSurface,
                          fontSize: horizontal
                              ? 26.5
                              : wide
                              ? 23
                              : 17,
                        ),
                      ),
                      if (horizontal) ...[
                        const SizedBox(height: 9),
                        _Progress(entry, english, caption: caption),
                      ] else if (caption.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          caption,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: tv ? 16 : 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
        final open = onOpen == null
            ? summary
            : remote == null
            ? InkWell(
                key: const ValueKey('resume-title'),
                onTap: onOpen,
                borderRadius: BorderRadius.circular(14),
                child: summary,
              )
            : RemoteButton(
                id: 'resume-title',
                focus: remote!,
                flat: true,
                radius: 14,
                padding: const EdgeInsets.all(4),
                onPressed: onOpen,
                child: summary,
              );
        final content = wide
            ? Row(
                children: [
                  Expanded(child: open),
                  if (tv) ...[
                    const SizedBox(width: 14),
                    SizedBox(
                      width: (box.maxWidth * .25).clamp(150, 300),
                      child: _Progress(entry, english, tv: true),
                    ),
                  ],
                  SizedBox(width: tv ? 24 : 40),
                  play,
                  const SizedBox(width: 10),
                  dismiss,
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  open,
                  const SizedBox(height: 8),
                  _Progress(entry, english, tv: tv),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: play),
                      const SizedBox(width: 8),
                      dismiss,
                    ],
                  ),
                ],
              );
        return Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(23),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (horizontal) ...[
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: dark
                            ? const [
                                Color(0xff2a293b),
                                Color(0xff20212a),
                                Color(0xff191c25),
                              ]
                            : const [Color(0xffeeecff), Color(0xfffaffff)],
                      ),
                    ),
                  ),
                ),
                if (work != null && work.poster != null)
                  Positioned.fill(
                    child: Align(
                      alignment: const Alignment(.55, 0),
                      child: FractionallySizedBox(
                        widthFactor: .52,
                        heightFactor: 1,
                        child: ShaderMask(
                          shaderCallback: (r) => LinearGradient(
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: dark ? .25 : .12),
                              Colors.black.withValues(alpha: dark ? .58 : .22),
                              Colors.transparent,
                            ],
                            stops: const [0, .41, .67, 1],
                          ).createShader(r),
                          blendMode: BlendMode.dstIn,
                          child: _Backdrop(work, cache),
                        ),
                      ),
                    ),
                  ),
              ],
              Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: horizontal
                      ? const EdgeInsets.fromLTRB(16, 16, 22, 16)
                      : wide
                      ? const EdgeInsets.fromLTRB(14, 8, 18, 8)
                      : const EdgeInsets.fromLTRB(12, 8, 12, 14),
                  child: content,
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(23),
                      border: Border.all(
                        color: horizontal
                            ? colors.primary.withValues(alpha: .21)
                            : colors.outlineVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
