import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'catalog_style.dart';
import 'release_notes.dart';

class ReleaseChangelog extends StatefulWidget {
  const ReleaseChangelog({
    required this.english,
    this.lastSeen,
    this.tv = false,
    this.mobile = false,
    super.key,
  });

  static const version = currentReleaseVersion;
  final String? lastSeen;
  final bool english, tv, mobile;

  static List<int>? _parts(String version) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$')
        .firstMatch(version);
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 3; i++) int.tryParse(match[i]!)];
    return parts.contains(null) ? null : parts.cast<int>();
  }

  static bool _isNewer(String version, String lastSeen) {
    final previous = _parts(lastSeen);
    if (previous == null) return true;
    final current = _parts(version)!;
    for (var i = 0; i < current.length; i++) {
      if (current[i] != previous[i]) return current[i] > previous[i];
    }
    return false;
  }

  static bool shouldShow(String? lastSeen) =>
      lastSeen == null || _isNewer(version, lastSeen);

  @override
  State<ReleaseChangelog> createState() => _ReleaseChangelogState();
}

class _ReleaseChangelogState extends State<ReleaseChangelog> {
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void scrollPage(int direction) {
    if (!scroll.hasClients) return;
    final p = scroll.position;
    scroll.jumpTo(
      (p.pixels + direction * p.viewportDimension * 0.8).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notes = releaseNotes(
      english: widget.english,
      tv: widget.tv,
      mobile: widget.mobile,
    );
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: {
        if (widget.tv) ...{
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              scrollPage(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              scrollPage(-1),
        },
      },
      child: AlertDialog(
        title: Row(
          children: [
            const BrandIcon(size: 44),
            const SizedBox(width: 14),
            Flexible(child: Text(widget.english ? 'Changelog' : 'Что нового')),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            controller: scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final release in notes.entries)
                  if (widget.lastSeen == null
                      ? release.key == ReleaseChangelog.version
                      : ReleaseChangelog._isNewer(
                          release.key,
                          widget.lastSeen!,
                        )) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'FreeScene ${release.key}',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    for (final (icon, text) in release.value)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              icon,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text(text)),
                          ],
                        ),
                      ),
                  ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(widget.english ? 'Got it' : 'Понятно'),
          ),
        ],
      ),
    );
  }
}
