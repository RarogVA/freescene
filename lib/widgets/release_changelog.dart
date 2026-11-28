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

  static const version = '2.0.6';
  final bool english, tv, mobile;

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme;
    final entries = [
      if (!tv && !mobile) ...[
        (
          Icons.videogame_asset_outlined,
          english
              ? 'Game titles keep their original spelling in the Russian interface. To show only Movies and Series on Home, turn on Hide Games button in Settings → Appearance.'
              : 'В русском интерфейсе названия игр показываются в оригинале. Чтобы на главной остались только «Фильмы» и «Сериалы», включите «Скрывать кнопку игр» в настройках интерфейса.',
        ),
        (
          Icons.info_outline,
          english
              ? 'Open About from the round button at the top right of Settings. Request permissions again is now under Notifications.'
              : 'Кнопка «О приложении...» теперь в правом верхнем углу настроек. Повторно запросить разрешения можно внизу блока «Уведомления».',
        ),
      ] else
        (
          Icons.desktop_mac_outlined,
          english
              ? 'This release updates the game catalog and Settings on macOS.'
              : 'В этой версии обновлены каталог игр и настройки FreeScene для macOS.',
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
