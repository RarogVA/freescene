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

  static const version = '2.0.8';
  final bool english, tv, mobile;

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme;
    final entries = [
      (
        Icons.search_rounded,
        english
            ? 'The first matching titles appear as soon as a catalogue responds. Other results join them as they arrive.'
            : 'Первые карточки появляются, как только ответит один из каталогов. Остальные результаты добавляются по мере загрузки.',
      ),
      if (!tv && !mobile)
        (
          Icons.sports_esports_outlined,
          english
              ? 'Hiding Games in Settings also excludes games from search.'
              : 'Если скрыть игры в настройках, поиск будет искать только фильмы и сериалы.',
        ),
      if (!tv && !mobile)
        (
          Icons.keyboard_return_rounded,
          english
              ? 'Search starts sooner after typing. Pressing Enter keeps results that have already arrived for the same query.'
              : 'Поиск начинается быстрее после ввода. Нажатие Enter сохраняет уже найденные карточки для того же запроса.',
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
