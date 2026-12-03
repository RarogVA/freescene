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

  static const version = '2.0.7';
  final bool english, tv, mobile;

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme;
    final entries = [
      (
        Icons.search_rounded,
        english
            ? (mobile || tv
                  ? 'One search now finds films and series together.'
                  : 'One search now finds films, series and games together.')
            : (mobile || tv
                  ? 'Один запрос теперь находит фильмы и сериалы вместе.'
                  : 'Один запрос теперь находит фильмы, сериалы и игры вместе.'),
      ),
      (
        Icons.sell_outlined,
        english
            ? 'Cards show the year on the left and a colour-coded title type on the right.'
            : 'На карточках слева показан год, а справа — тип с цветной меткой.',
      ),
      if (!tv && !mobile)
        (
          Icons.tune_rounded,
          english
              ? 'Appearance settings use purple switches. In Downloads, a rounded highlight follows the selected limit and keyboard focus.'
              : 'В разделе «Интерфейс» у переключателей фиолетовый акцент. В «Загрузках» у выбранного лимита и фокуса клавиатуры одинаковое скругление.',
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
