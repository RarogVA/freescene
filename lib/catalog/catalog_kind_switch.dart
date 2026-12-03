import 'package:flutter/material.dart';

import '../widgets/desktop_segmented_control.dart';
import 'catalog_models.dart';

class CatalogKindSwitch extends StatelessWidget {
  const CatalogKindSwitch({
    required this.value,
    required this.onChanged,
    required this.english,
    this.kinds = CatalogKind.values,
    super.key,
  });
  final CatalogKind value;
  final ValueChanged<CatalogKind> onChanged;
  final bool english;
  final List<CatalogKind> kinds;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 520),
    child: DesktopSegmentedControl<CatalogKind>(
      value: value,
      accentSelection: false,
      onChanged: onChanged,
      segments: [
        for (final kind in kinds)
          DesktopSegment(
            kind,
            switch (kind) {
              CatalogKind.movies => english ? 'Films' : 'Фильмы',
              CatalogKind.series => english ? 'Series' : 'Сериалы',
              CatalogKind.games => english ? 'Games' : 'Игры',
            },
            icon: switch (kind) {
              CatalogKind.movies => Icons.local_movies_outlined,
              CatalogKind.series => Icons.tv_outlined,
              CatalogKind.games => Icons.sports_esports_outlined,
            },
            key: ValueKey('catalog-kind-${kind.name}'),
          ),
      ],
    ),
  );
}
