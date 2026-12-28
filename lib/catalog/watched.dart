import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'catalog_models.dart';

/// Catalogue identities remain stable across temporary stream URLs and retries.
Map<String, String> watchedIdentity(
  CatalogTitle? title,
  CatalogSource source,
) => title == null || title.kind == CatalogKind.games
    ? {}
    : {
        'watchedTitle': jsonEncode([title.kind.name, title.id]),
        'watchedSource': jsonEncode([
          title.kind.name,
          title.id,
          source.row.provider.name,
          source.row.id,
        ]),
      };

class WatchedController extends ChangeNotifier {
  WatchedController(this.channel);
  final MethodChannel channel;
  Map<String, String> _entries = {};
  Set<String> _titles = {};
  bool _refreshPending = false;
  final _saving = <String>{};
  bool _disposed = false, _loading = false;
  int _revision = 0;

  void _drainRefresh() {
    if (_refreshPending && !_loading && _saving.isEmpty && !_disposed) {
      unawaited(refresh());
    }
  }

  bool titleWatched(CatalogTitle title) =>
      _titles.contains(jsonEncode([title.kind.name, title.id]));
  bool manuallyWatched(CatalogTitle title) =>
      _entries.containsKey(jsonEncode([title.kind.name, title.id]));
  bool sourceWatched(CatalogTitle title, CatalogSource source) =>
      _entries.containsKey(watchedIdentity(title, source)['watchedSource']);
  Future<void> refresh() async {
    if (_disposed) return;
    if (_loading || _saving.isNotEmpty) {
      _refreshPending = true;
      return;
    }
    _refreshPending = false;
    _loading = true;
    final revision = _revision;
    try {
      final raw = await channel.invokeMapMethod<Object?, Object?>(
        'watchedSnapshot',
      );
      final result = raw == null
          ? null
          : <String, String>{
              for (final entry in raw.entries)
                if (entry.key is String && entry.value is String)
                  entry.key as String: entry.value as String,
            };
      if (!_disposed &&
          revision == _revision &&
          result != null &&
          (result.length != _entries.length ||
              result.entries.any((e) => _entries[e.key] != e.value))) {
        _entries = result;
        _titles = result.values.toSet();
        notifyListeners();
      }
    } on MissingPluginException {
      // Allows catalogue-only hosts.
    } on PlatformException {
      // Retain the last successfully read state.
    } finally {
      _loading = false;
      _drainRefresh();
    }
  }

  Future<void> markTitle(CatalogTitle title) async {
    if (titleWatched(title) || title.kind == CatalogKind.games) return;
    final key = jsonEncode([title.kind.name, title.id]);
    await _set({'watchedTitle': key, 'watchedSource': key}, true);
  }

  Future<void> removeTitleMark(CatalogTitle title) async {
    if (!manuallyWatched(title)) return;
    final key = jsonEncode([title.kind.name, title.id]);
    await _set({'watchedTitle': key, 'watchedSource': key}, false);
  }

  Future<void> toggle(CatalogTitle title, CatalogSource source) async {
    final identity = watchedIdentity(title, source);
    if (identity.isEmpty) return;
    await _set(identity, !sourceWatched(title, source));
  }

  Future<void> _set(Map<String, String> identity, bool marked) async {
    final sourceKey = identity['watchedSource']!;
    if (!_saving.add(sourceKey)) return;
    if (_loading) _refreshPending = true;
    ++_revision;
    try {
      await channel.invokeMethod<void>('setWatched', {
        ...identity,
        'watched': marked,
      });
      if (_disposed) return;
      if (marked) {
        _entries[sourceKey] = identity['watchedTitle']!;
      } else {
        _entries.remove(sourceKey);
      }
      _titles = _entries.values.toSet();
      notifyListeners();
    } finally {
      _saving.remove(sourceKey);
      _drainRefresh();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class WatchedScope extends InheritedNotifier<WatchedController> {
  const WatchedScope({
    required WatchedController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);
  static WatchedController? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WatchedScope>()?.notifier;
}

class TitleMetadata extends StatelessWidget {
  const TitleMetadata({required this.title, required this.english, super.key});
  final CatalogTitle title;
  final bool english;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          [
            if (title.year != null) '${title.year}',
            if (title.rating != null) '★ ${title.rating!.toStringAsFixed(1)}',
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      if (WatchedScope.of(context)?.titleWatched(title) == true) ...[
        const SizedBox(width: 6),
        Tooltip(
          message: english ? 'Watched' : 'Просмотрено',
          child: Icon(
            Icons.visibility_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ],
    ],
  );
}
