import 'package:flutter/material.dart';

import 'catalog_style.dart';

class DesktopSegment<T> {
  const DesktopSegment(
    this.value,
    this.label, {
    this.icon,
    this.tooltip,
    this.key,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? tooltip;
  final Key? key;
}

/// The desktop catalogue and settings share one track and a sliding selection.
class DesktopSegmentedControl<T> extends StatelessWidget {
  const DesktopSegmentedControl({
    required this.segments,
    required this.value,
    required this.onChanged,
    this.accentSelection = true,
    super.key,
  });

  final List<DesktopSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final bool accentSelection;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .5)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 270;
          return Stack(
            children: [
              CatalogSelectionThumb(
                index: segments.indexWhere((segment) => segment.value == value),
                count: segments.length,
                color: accentSelection ? colors.primary : colors.onSurface,
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final segment in segments)
                    Expanded(
                      child: TextButton(
                        key: segment.key,
                        onPressed: () => onChanged(segment.value),
                        style: TextButton.styleFrom(
                          foregroundColor: segment.value == value
                              ? (accentSelection
                                    ? colors.onPrimary
                                    : colors.surface)
                              : colors.onSecondaryContainer,
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.standard,
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 0 : 8,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        child: Semantics(
                          selected: segment.value == value,
                          inMutuallyExclusiveGroup: true,
                          child: Tooltip(
                            message:
                                segment.tooltip ??
                                (compact && segment.icon != null
                                    ? segment.label
                                    : ''),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (segment.icon != null) ...[
                                  Icon(segment.icon, size: 19),
                                  if (!compact) const SizedBox(width: 8),
                                ],
                                if (!compact || segment.icon == null)
                                  Flexible(
                                    child: Text(
                                      segment.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
