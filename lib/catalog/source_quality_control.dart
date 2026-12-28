import 'package:flutter/material.dart';

import '../widgets/app_icons.dart';
import '../widgets/catalog_style.dart';

/// The quality label and its controls always occupy the same rectangle.
/// A TV row owns activation and focus, including the highlighted play glyph.
class SourceQualityControl extends StatelessWidget {
  const SourceQualityControl({
    required this.quality,
    required this.english,
    required this.revealed,
    required this.onPlay,
    this.onDownload,
    this.onReveal,
    this.tv = false,
    this.width = 88,
    this.playKey,
    this.downloadKey,
    this.disabled = false,
    this.busyWatch,
    super.key,
  });

  final String quality;
  final bool english, revealed, tv, disabled;
  final VoidCallback? onPlay, onDownload, onReveal;
  final Key? playKey, downloadKey;
  final double width;

  /// True while starting playback, false while adding a download.
  final bool? busyWatch;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final play = english ? 'Watch' : 'Смотреть';
    final download = english ? 'Download' : 'Скачать';
    final label = quality.isNotEmpty
        ? quality
        : english
        ? 'Unknown quality'
        : 'Качество неизвестно';
    final show =
        (revealed || busyWatch != null) &&
        (onPlay != null || (!tv && onDownload != null));
    const radius = BorderRadius.all(Radius.circular(12));
    final duration = motionDuration(context, 155);
    final badge = Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        borderRadius: radius,
        color: colors.surfaceContainerHigh,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: quality.isEmpty
          ? Semantics(
              label: label,
              child: Container(
                width: 29,
                height: 19,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: colors.onSurface, width: 2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.onSurface,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const SizedBox(width: 11, height: 2.5),
                ),
              ),
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                quality,
                style: TextStyle(
                  fontFamily: 'Play',
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: colors.onSurface,
                ),
              ),
            ),
    );
    if (tv) {
      return SizedBox(
        width: width,
        height: 44,
        child: show
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: radius,
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 29,
                  color: colors.onPrimary,
                  semanticLabel: play,
                ),
              )
            : badge,
      );
    }

    Widget action(bool watch) {
      final callback = watch ? onPlay : onDownload;
      final available = !disabled && busyWatch == null;
      final busy = busyWatch == watch;
      final tint = watch ? colors.onPrimary : colors.primary;
      final fill = watch
          ? colors.primary
          : Color.alphaBlend(
              colors.primary.withValues(alpha: .21),
              colors.surfaceContainer,
            );
      final both = onPlay != null && onDownload != null;
      final shape = !both
          ? radius
          : BorderRadius.horizontal(
              left: watch ? radius.topLeft : Radius.zero,
              right: watch ? Radius.zero : radius.topRight,
            );
      return Expanded(
        child: Tooltip(
          message: watch ? play : download,
          child: FilledButton(
            key: watch ? playKey : downloadKey,
            onPressed: available ? callback : null,
            style: FilledButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              backgroundColor: fill,
              foregroundColor: tint,
              disabledBackgroundColor: busy
                  ? fill
                  : colors.surfaceContainerHighest,
              disabledForegroundColor: busy ? tint : colors.onSurfaceVariant,
              shape: RoundedRectangleBorder(borderRadius: shape),
              side: watch
                  ? null
                  : BorderSide(color: colors.primary.withValues(alpha: .45)),
            ),
            child: busy
                ? SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tint,
                    ),
                  )
                : Icon(
                    watch ? Icons.play_arrow_rounded : AppIcons.download,
                    size: watch ? 24 : 20,
                  ),
          ),
        ),
      );
    }

    return SizedBox(
      width: width,
      height: 44,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: show,
            child: AnimatedOpacity(
              duration: duration,
              opacity: show ? 0 : 1,
              child: onReveal == null || (onPlay == null && onDownload == null)
                  ? badge
                  : Semantics(
                      button: true,
                      hint: english ? 'Show actions' : 'Показать действия',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onReveal,
                        child: badge,
                      ),
                    ),
            ),
          ),
          // Keep the focus targets mounted even before a keyboard user tabs in.
          IgnorePointer(
            ignoring: !show,
            child: AnimatedOpacity(
              duration: duration,
              opacity: show ? 1 : 0,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onPlay != null) action(true),
                  if (onDownload != null) action(false),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
