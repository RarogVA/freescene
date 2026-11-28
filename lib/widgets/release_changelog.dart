import 'package:flutter/material.dart';

import 'catalog_style.dart';

/// A new set of release notes gets its own version and acknowledgement.
class ReleaseChangelog extends StatelessWidget {
  const ReleaseChangelog({
    required this.english,
    this.tv = false,
    this.mobile = false,
    super.key,
  });

  static const version = '2.0.5';
  final bool english, tv, mobile;

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme;
    final entries = [
      (
        Icons.add_rounded,
        english
            ? 'An orange plus in Favorites and Queue marks a film, season or episode newly available on trackers. It clears in both lists when the new source appears on the title page.'
            : 'Оранжевый плюс в «Избранном» и «Очереди» означает, что на трекерах появился фильм, сезон или серия. Плюс исчезнет в обоих списках, когда новая раздача появится в открытой карточке.',
      ),
      (
        Icons.search_rounded,
        english
            ? 'Search filters out sources dated before the premiere, so an older series with the same name is easier to distinguish.'
            : 'Поиск отсеивает источники с датой раньше премьеры. Так серии старого одноимённого сериала не попадут в карточку нового.',
      ),
      (
        Icons.check_rounded,
        english
            ? 'You can clear a manual Watched mark from the tile menu. Individual sources keep their own watched status.'
            : 'Ручную отметку «Просмотрено» можно снять через меню плитки. У отдельных источников сохраняются свои отметки.',
      ),
      if (!tv && !mobile)
        (
          Icons.videogame_asset_outlined,
          english
              ? 'Games appears on the home screen when at least one game provider is enabled.'
              : 'Раздел «Игры» появляется на главной, когда включён хотя бы один игровой провайдер.',
        ),
      if (!tv && !mobile)
        (
          Icons.video_library_outlined,
          english
              ? 'The Dock lists the player as a separate window. Select it to return to the video where you left off.'
              : 'Плеер появился в списке окон FreeScene в Dock. Выберите его, чтобы вернуться к открытому видео.',
        ),
    ];
    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          const BrandIcon(size: 44),
          const SizedBox(width: 14),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Changelog'),
                Text('FreeScene $version', style: title.bodyMedium),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      entry.$1,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(entry.$2)),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: Text(english ? 'Got it' : 'Понятно'),
        ),
      ],
    );
  }
}
