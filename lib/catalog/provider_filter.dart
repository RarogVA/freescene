import 'package:flutter/material.dart';

import '../domain/provider_display.dart';
import 'catalog_models.dart';

Future<Set<SourceProvider>?> chooseProviders(
  BuildContext context,
  Iterable<SourceProvider> providers,
  Set<SourceProvider> hidden, {
  required bool english,
}) async {
  final list = providers.toSet().toList();
  final draft = hidden.intersection(list.toSet());
  return showDialog<Set<SourceProvider>>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .68),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final c = Theme.of(ctx).colorScheme;
        final n = list.length - draft.length;
        final small = MediaQuery.sizeOf(ctx).width < 435;
        return Dialog(
          backgroundColor: c.surfaceContainerLow,
          insetPadding: const EdgeInsets.all(14),
          shape: RoundedRectangleBorder(
            side: BorderSide(color: c.outlineVariant),
            borderRadius: BorderRadius.circular(23),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 416),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(small ? 17 : 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune_rounded, color: c.primary),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          (english ? 'Providers' : 'Провайдеры'),
                          style: TextStyle(
                            fontFamily: 'Play',
                            fontSize: small ? 20 : 23,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                        tooltip: (english ? 'Close' : 'Закрыть'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          n == 0
                              ? (english
                                    ? 'Select a provider'
                                    : 'Выберите провайдера')
                              : (english
                                    ? '$n of ${list.length} selected'
                                    : 'Выбрано $n из ${list.length}'),
                          style: TextStyle(
                            color: n == 0 ? c.error : c.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: draft.isEmpty
                            ? null
                            : () => update(draft.clear),
                        child: Text((english ? 'Select all' : 'Выбрать все')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  for (final provider in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: draft.contains(provider)
                            ? c.surfaceContainer
                            : Color.alphaBlend(
                                c.primary.withValues(alpha: .095),
                                c.surfaceContainer,
                              ),
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: CheckboxListTile(
                          key: ValueKey('provider-${provider.name}'),
                          autofocus: provider == list.first,
                          checkboxShape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5),
                          ),
                          title: Text(
                            providerDisplayLabel(provider),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15.5,
                            ),
                          ),
                          controlAffinity: ListTileControlAffinity.trailing,
                          value: !draft.contains(provider),
                          onChanged: (on) => update(() {
                            if (on == true) {
                              draft.remove(provider);
                            } else {
                              draft.add(provider);
                            }
                          }),
                        ),
                      ),
                    ),
                  const SizedBox(height: 13),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text((english ? 'Cancel' : 'Отмена')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          autofocus: false,
                          onPressed: n == 0
                              ? null
                              : () => Navigator.pop(ctx, draft),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                            backgroundColor: c.primary,
                            foregroundColor: c.onPrimary,
                          ),
                          child: Text(
                            (english ? 'Apply' : 'Применить'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
