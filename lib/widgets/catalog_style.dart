import 'package:flutter/material.dart';

import '../catalog/quality_check.dart';
import 'app_icons.dart';

import '../catalog/catalog_models.dart';
import '../catalog/cached_poster.dart';
import '../catalog/poster_cache.dart';
import '../catalog/watched.dart';

Duration motionDuration(BuildContext context, [int milliseconds = 180]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

// Android can scale the 15sp caption more than a single 60sp text run.
double posterCaptionHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(15) * 4 + 28;

IconData catalogKindIcon(CatalogKind kind) => switch (kind) {
  CatalogKind.movies => Icons.movie_outlined,
  CatalogKind.series => Icons.video_library_outlined,
  CatalogKind.games => Icons.sports_esports_outlined,
};

ValueKey<String> searchTileKey(CatalogTitle item) =>
    ValueKey('title-${item.kind.name}-${item.id}');

// Keep a visible tile and its keyboard focus when another section fills in.
int? Function(Key) searchTileIndex(List<CatalogTitle> items) {
  final indices = {
    for (final (index, item) in items.indexed) searchTileKey(item): index,
  };
  return (key) => indices[key];
}

class BrandIcon extends StatelessWidget {
  const BrandIcon({this.size = 52, super.key});
  final double size;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .21),
          clipBehavior: Clip.antiAlias,
          child: AnimatedSwitcher(
            duration: motionDuration(context),
            child: Transform.scale(
              key: ValueKey('tv-brand-${dark ? 'dark' : 'light'}'),
              scale: 1.18,
              child: Image.asset(
                dark
                    ? 'assets/branding/tv-preview-icon.png'
                    : 'assets/branding/tv-preview-icon-light.png',
                width: size,
                height: size,
                filterQuality: FilterQuality.high,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context) * 2)
                    .ceil(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Slide a fixed-size segment in the paint phase while labels stay in place.
class CatalogSelectionThumb extends StatelessWidget {
  const CatalogSelectionThumb({
    required this.index,
    required this.count,
    this.animate = true,
    this.color,
    super.key,
  });
  final int index, count;
  final bool animate;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final offset = Offset(index.toDouble(), 0);
    final thumb = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? Theme.of(context).colorScheme.onSurface,
        borderRadius: BorderRadius.circular(24),
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: 1 / count,
        heightFactor: 1,
        child: animate && !MediaQuery.disableAnimationsOf(context)
            ? AnimatedSlide(
                offset: offset,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: thumb,
              )
            : FractionalTranslation(translation: offset, child: thumb),
      ),
    );
  }
}

class PillSurface extends StatelessWidget {
  const PillSurface({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.surfaceContainerHigh, colors.surfaceContainerLow],
        ),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .65)),
      ),
      child: child,
    );
  }
}

/// Static surfaces keep the TV preview inexpensive on low-memory devices.
class PosterArtwork extends StatelessWidget {
  const PosterArtwork({
    required this.title,
    this.cache,
    this.decodeWidth = 240,
    super.key,
  });
  final CatalogTitle title;
  final PosterDiskCache? cache;
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.surfaceContainerHighest, colors.surfaceContainerLow],
        ),
      ),
      child: Center(
        child: Icon(
          catalogKindIcon(title.kind),
          size: 44,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    return title.poster == null
        ? placeholder
        : CachedPoster(
            uri: title.poster!,
            fallback: title.posterFallback,
            cache: cache,
            decodeWidth: decodeWidth,
            placeholder: placeholder,
          );
  }
}

class PosterCardContent extends StatelessWidget {
  const PosterCardContent({
    required this.title,
    required this.english,
    required this.favorite,
    required this.queued,
    this.compactCaption = false,
    this.warning,
    this.updateLabel,
    this.cache,
    super.key,
  });
  final CatalogTitle title;
  final bool english, favorite, queued, compactCaption;
  final WarningKind? warning;
  final String? updateLabel;
  final PosterDiskCache? cache;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final marked = WatchedScope.of(context)?.titleWatched(title) == true;
    final quality = warning?.label(english);
    final camera = warning == WarningKind.camera;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                PosterArtwork(title: title, cache: cache),
                if (title.poster != null)
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, .45, 1],
                        colors: [
                          Color(0x33000000),
                          Colors.transparent,
                          Color(0x66000000),
                        ],
                      ),
                    ),
                  ),
                if (quality != null && !camera)
                  Positioned(
                    left: 10,
                    right: 10,
                    top: title.rating == null && updateLabel == null ? 10 : 48,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: QualityChip(quality),
                      ),
                    ),
                  ),
                if (title.rating != null || camera)
                  Positioned(
                    left: 10,
                    top: 10,
                    child: _PosterBadge(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 15,
                            color: Color(0xffefbd88),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            title.rating?.toStringAsFixed(1) ?? '—',
                            semanticsLabel: title.rating == null
                                ? (english ? 'Not rated' : 'Пока нет оценки')
                                : null,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (updateLabel case final label?)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Tooltip(
                      message: label,
                      child: _PosterBadge(
                        background: const Color(0xff703b1b),
                        child: const Icon(
                          AppIcons.trackerUpdate,
                          size: 18,
                          color: Color(0xffffc18a),
                        ),
                      ),
                    ),
                  ),
                if (camera)
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: _CameraBadge(quality!),
                  ),
                if (favorite || queued || marked)
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: _PosterBadge(
                      accent: favorite || queued || marked,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (marked)
                            Icon(
                              Icons.visibility_outlined,
                              size: 16,
                              color: colors.primary,
                            ),
                          if (marked && (favorite || queued))
                            const SizedBox(width: 6),
                          if (favorite)
                            Icon(
                              Icons.favorite,
                              size: 16,
                              color: colors.primary,
                            ),
                          if (favorite && queued) const SizedBox(width: 6),
                          if (queued)
                            Icon(
                              Icons.playlist_play,
                              size: 18,
                              color: colors.primary,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: posterCaptionHeight(context) - (compactCaption ? 10 : 0),
            child: Padding(
              padding: compactCaption
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
                  : const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: title.title(english),
                    child: Text(
                      title.title(english),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.2,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const Spacer(),
                  _CaptionBadges(title: title, english: english),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraBadge extends StatelessWidget {
  const _CameraBadge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final message = '$label. ${_qualityExplanation(label)}';
    return Semantics(
      label: message,
      child: Tooltip(
        preferBelow: false,
        message: label,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0xff9f682b)),
          color: const Color(0xff432b14),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        textStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xffffcc83),
        ),
        excludeFromSemantics: true,
        triggerMode: TooltipTriggerMode.longPress,
        waitDuration: const Duration(milliseconds: 210),
        child: const _PosterBadge(
          background: Color(0xf04e252a),
          child: Icon(
            Icons.warning_amber_rounded,
            size: 17,
            applyTextScaling: true,
            color: Color(0xffffc475),
          ),
        ),
      ),
    );
  }
}

class _PosterBadge extends StatelessWidget {
  const _PosterBadge({
    required this.child,
    this.accent = false,
    this.background,
  });
  final Widget child;
  final bool accent;
  final Color? background;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
    decoration: BoxDecoration(
      color:
          background ??
          (accent
              ? Theme.of(context).colorScheme.primaryContainer
              : const Color(0xd9101216)),
      borderRadius: BorderRadius.circular(7),
    ),
    child: child,
  );
}

class _CaptionBadges extends StatelessWidget {
  const _CaptionBadges({required this.title, required this.english});
  final CatalogTitle title;
  final bool english;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final (label, ink, fill) = switch (title.kind) {
      CatalogKind.movies => (
        english ? 'Film' : 'Фильм',
        dark ? const Color(0xffb3d4ff) : const Color(0xff28547f),
        dark ? const Color(0xff2b4057) : const Color(0xffdfedfc),
      ),
      CatalogKind.series => (
        english ? 'Series' : 'Сериал',
        dark ? const Color(0xff9edbc3) : const Color(0xff245e49),
        dark ? const Color(0xff294438) : const Color(0xffdbefe5),
      ),
      CatalogKind.games => (
        english ? 'Game' : 'Игра',
        dark ? const Color(0xfff3c599) : const Color(0xff774a23),
        dark ? const Color(0xff4c392b) : const Color(0xfff7e6d5),
      ),
    };
    Text caption(String text, Color color) => Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.15,
        color: color,
      ),
    );
    return Row(
      children: [
        if (title.year case final year?) ...[
          Flexible(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _PosterBadge(
                  accent: true,
                  child: caption('$year', colors.primary),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _PosterBadge(
                background: fill,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(catalogKindIcon(title.kind), size: 14, color: ink),
                    const SizedBox(width: 4),
                    caption(label, ink),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _qualityExplanation(String label) => switch (label) {
  'Экранка' => 'Во всех найденных вариантах указана экранная запись. Метки в названии могут быть ошибочными.',
  'CAM copy' => 'Every listed source is marked as a camera recording. Release tags may be inaccurate.',
  'Только SD' =>
    'Среди найденных вариантов нет HD. Лучшее указанное разрешение — SD.',
  'SD only' => 'The highest listed resolution is SD.',
  'Low quality' => 'Only camera recordings or SD copies were found.',
  _ => 'Среди найденных вариантов есть только экранные записи или SD.',
};

class QualityChip extends StatelessWidget {
  const QualityChip(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: _qualityExplanation(label),
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 210),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xff402913),
          border: Border.all(color: const Color(0x99ecae55)),
          borderRadius: BorderRadius.circular(9),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 16,
              color: Color(0xffffc475),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Color(0xffffd195),
                fontSize: 12.5,
                fontFamily: 'Play',
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget? qualityBadge(WarningKind? warning, bool english) =>
    warning == null ? null : QualityChip(warning.label(english));
