import '../widgets/app_icons.dart';
import '../widgets/mobile_catalog_search.dart';
import '../widgets/catalog_style.dart';
import '../navigation/catalog_section_swipe.dart';
import '../widgets/release_changelog.dart';
import '../history/watch_history.dart';
import '../history/watch_history_page.dart';
import '../history/history_playback.dart';
import '../catalog/watched.dart';
import '../catalog/tracker_updates.dart';
import '../catalog/release_playback.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../catalog/catalog_controller.dart';
import '../catalog/catalog_models.dart';
import '../catalog/title_context_menu.dart';
import '../catalog/source_seasons.dart';
import '../catalog/source_results.dart';
import '../catalog/catalog_filter_dialog.dart';
import '../catalog/cached_poster.dart';
import '../catalog/favorites.dart';
import '../catalog/poster_cache.dart';
import '../domain/provider_display.dart';
import '../catalog/watch_queue.dart';
import '../settings/preferences.dart';
import '../settings/settings_store.dart';
import 'android_runtime.dart';

import 'package:freescene_provider_api/freescene_provider_api.dart';

import 'android_torrents.dart';
import 'android_downloads.dart';
import 'android_search_dialog.dart';
import 'android_voice_dialog.dart';
import 'android_theme.dart';
import 'android_updates.dart';
import 'remote_focus.dart';
import 'source_card.dart';
import 'tv_widgets.dart';

class AndroidBootstrap extends StatefulWidget {
  const AndroidBootstrap({super.key});
  @override
  State<AndroidBootstrap> createState() => _AndroidBootstrapState();
}

class _AndroidBootstrapState extends State<AndroidBootstrap> {
  late Future<_AndroidSession> session = _AndroidSession.open();
  @override
  Widget build(BuildContext context) => FutureBuilder<_AndroidSession>(
    future: session,
    builder: (context, snapshot) {
      final value = snapshot.data;
      if (value != null) {
        return AndroidApp(
          runtime: value.runtime,
          showChangelogOnStartup: true,
          initialPreferences: value.preferences,
          savePreferences: value.store.save,
          repository: value.repository,
          createSearchRepository: () =>
              ProviderSetup.current.createCatalog(android: true),
          updates: value.updates,
          favorites: value.favorites,
          queue: value.queue,
          posterCache: value.cache,
        );
      }
      return MaterialApp(
        home: Scaffold(
          body: Center(
            child: snapshot.hasError
                ? FilledButton(
                    onPressed: () =>
                        setState(() => session = _AndroidSession.open()),
                    child: const Text('Не удалось открыть профиль. Повторить'),
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    },
  );
}

class _AndroidSession {
  _AndroidSession(
    this.runtime,
    this.store,
    this.preferences,
    this.favorites,
    this.queue,
    this.cache,
  );
  final AndroidRuntime runtime;
  final SettingsStore store;
  final Preferences preferences;
  final FavoritesController favorites;
  final QueueController queue;
  final PosterDiskCache cache;
  final repository = ProviderSetup.current.createCatalog(android: true);
  late final updates = TrackerUpdates(
    ProviderSetup.current.createCatalog(android: true),
    favorites,
    queue,
    file: File('${runtime.profile.path}/tracker-updates.json'),
  );
  static Future<_AndroidSession> open() async {
    final runtime = await AndroidRuntime.load();
    final budget = AndroidBudget.forDevice(runtime);
    PaintingBinding.instance.imageCache.maximumSizeBytes =
        budget.imageMemoryBytes;
    PaintingBinding.instance.imageCache.maximumSize = budget.lite ? 64 : 160;
    final store = SettingsStore(runtime.profile);
    final preferences = await store.load();
    await AndroidRuntime.channel.invokeMethod<void>(
      'configurePlaybackLanguage',
      {'english': preferences.english},
    );
    final favorites = FavoritesController(
      store: FavoritesStore(runtime.profile),
    );
    final queue = QueueController(store: QueueStore(runtime.profile));
    await Future.wait([favorites.restore(), queue.restore()]);
    return _AndroidSession(
      runtime,
      store,
      preferences,
      favorites,
      queue,
      PosterDiskCache(
        Directory('${runtime.cache.path}/posters'),
        maxBytes: budget.diskCacheBytes,
        maxEntries: budget.lite ? 200 : 500,
        maxConcurrent: budget.concurrentPosters,
      ),
    );
  }
}

class _BackIntent extends Intent {
  const _BackIntent();
}

/// Separate compact/mobile and remote-first TV shell over shared catalogue data.
/// A lazy grid keeps remote navigation reachable without retaining every poster.
class AndroidApp extends StatefulWidget {
  const AndroidApp({
    required this.runtime,
    required this.initialPreferences,
    required this.savePreferences,
    required this.repository,
    this.createSearchRepository,
    this.favorites,
    this.queue,
    this.posterCache,
    this.updates,
    this.showChangelogOnStartup = false,
    this.play,
    this.voice,
    this.exit,
    this.trailerFactory,
    super.key,
  });
  final AndroidRuntime runtime;
  final Preferences initialPreferences;
  final Future<void> Function(Preferences) savePreferences;
  final CatalogRepository repository;
  final CatalogRepository Function()? createSearchRepository;
  final FavoritesController? favorites;
  final QueueController? queue;
  final PosterDiskCache? posterCache;
  final TrackerUpdates? updates;
  final bool showChangelogOnStartup;
  final Future<void> Function(CatalogSource)? play;
  final Future<String?> Function()? voice;
  final VoidCallback? exit;
  final TrailerResolver Function()? trailerFactory;
  @override
  State<AndroidApp> createState() => _AndroidAppState();
}

class _AndroidAppState extends State<AndroidApp> with WidgetsBindingObserver {
  late final watchHistory = WatchHistoryController(AndroidRuntime.channel);
  late final releasePlayback = ReleasePlayback(widget.updates);
  final historyPage = GlobalKey<WatchHistoryPageState>();
  late final watched = WatchedController(AndroidRuntime.channel)..refresh();

  final navigator = GlobalKey<NavigatorState>();
  String? sourceBackTarget;
  late final remote = RemoteFocus(
    enabled: widget.runtime.tv,
    onSelected: (id) {
      if (sourceBackTarget != id) sourceBackTarget = null;
    },
  );
  late final traversal = RemoteTraversalPolicy(
    remote,
    horizontalGroups: const [
      [
        'kind-movies',
        'kind-series',
        'favorites',
        'queue',
        'search',
        'voice',
        'filter',
        'refresh',
        'clear-search',
      ],
      [
        'detail-back',
        'source-search',
        'source-clear',
        'source-season',
        'source-episode',
        'kind-movies',
        'kind-series',
        'favorite-title',
        'queue-title',
      ],
    ],
    verticalGroups: widget.runtime.tv
        ? const [
            ['home', 'history', 'settings', 'about-brand'],
          ]
        : const [],
  );
  late final favorites = widget.favorites ?? FavoritesController();
  late final queue = widget.queue ?? QueueController();
  late final catalog = CatalogController(
    widget.repository,
    createSearchRepository: widget.createSearchRepository,
    searchGames: false,
    enabledProviders: preferences.providers.intersection(
      SourceProvider.values.toSet(),
    ),
    english: preferences.english,
    updates: widget.updates,
    favorites: favorites,
    queue: queue,
  );
  late Preferences preferences = widget.initialPreferences;
  late final budget = AndroidBudget.forDevice(widget.runtime);
  String screen = 'catalog';
  String? returnTile;
  final expandedSources = <String>{};
  final hiddenSourceProviders = <SourceProvider>{};
  String sourceQuery = '';
  int? sourceSeason, sourceEpisode;
  bool get tvDetails => widget.runtime.tv && catalog.selected != null;
  late final darkTheme = androidTheme(dark: true, tv: widget.runtime.tv);
  late final lightTheme = androidTheme(dark: false, tv: widget.runtime.tv);
  bool modal = false, playing = false, backBusy = false;
  int playbackEpoch = 0;
  TrailerResolver? trailerClient;
  final gridScroll = ScrollController();
  final sourcesScroll = ScrollController();
  final _sourceFilters = GlobalKey();
  bool sourceLoadScheduled = false;
  String? updateOffer;
  String tr(String ru, String en) => preferences.english ? en : ru;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.updates?.configure(preferences.providers);
    if (widget.updates != null) {
      AndroidRuntime.channel.setMethodCallHandler((call) async {
        if (call.method == 'releasePlaybackStarted') {
          releasePlayback.started(call.arguments);
        }
      });
    }
    catalog.addListener(_changed);
    gridScroll.addListener(loadNearEnd);
    sourcesScroll.addListener(scheduleSourceLoad);
    unawaited(catalog.browse());
    remote.restore('home');
    if (widget.showChangelogOnStartup &&
        ReleaseChangelog.shouldShow(preferences.lastSeenChangelog)) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final acknowledged = await dialog<bool>(
          ReleaseChangelog(
            english: preferences.english,
            lastSeen: preferences.lastSeenChangelog,
            tv: widget.runtime.tv,
            mobile: !widget.runtime.tv,
          ),
          restore: 'home',
        );
        if (!mounted) return;
        if (acknowledged == true) {
          await save(
            preferences.copyWith(lastSeenChangelog: ReleaseChangelog.version),
          );
        }
        if (mounted) await checkStartupUpdate();
      });
    } else {
      unawaited(checkStartupUpdate());
    }
  }

  Future<void> checkStartupUpdate() async {
    if (const bool.fromEnvironment('FREESCENE_PREVIEW')) return;
    try {
      final result = await AndroidUpdates().check();
      if (!mounted || result['available'] != true) return;
      updateOffer = result['version'] as String?;
      offerUpdate();
    } catch (_) {
      /* Startup checks are silent when offline or unauthenticated. */
    }
  }

  void offerUpdate() {
    if (!mounted ||
        modal ||
        playing ||
        updateOffer == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final version = updateOffer;
    updateOffer = null;
    unawaited(
      dialog<void>(
        AndroidAboutDialog(
          version: widget.runtime.version,
          english: preferences.english,
          tv: widget.runtime.tv,
          offeredVersion: version,
        ),
      ),
    );
  }

  Future<void> about() => dialog<void>(
    AndroidAboutDialog(
      version: widget.runtime.version,
      english: preferences.english,
      tv: widget.runtime.tv,
    ),
  );

  Future<void> filters() async {
    final result = await dialog<CatalogFilter>(
      CatalogFilterDialog(
        initial: catalog.filter,
        tv: widget.runtime.tv,
        english: preferences.english,
        kind: catalog.globalSearch ? null : catalog.kind,
      ),
    );
    if (result != null && mounted) {
      await catalog.browse(filter: result);
      remote.restore('filter');
    }
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !modal && !playing) remote.repair();
      loadNearEnd();
      loadSourcesNearEnd();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      watched.refresh();
      unawaited(widget.updates?.refresh(force: false));
      if (screen == 'history') watchHistory.refresh();
    }
    if (state == AppLifecycleState.resumed && !modal) {
      remote.restore(remote.last);
      offerUpdate();
    }
    if (state == AppLifecycleState.paused && budget.lite) {
      PaintingBinding.instance.imageCache.clear();
    }
  }

  @override
  void dispose() {
    if (widget.updates != null) {
      AndroidRuntime.channel.setMethodCallHandler(null);
    }
    watchHistory.dispose();
    watched.dispose();
    ++playbackEpoch;
    trailerClient?.close();
    WidgetsBinding.instance.removeObserver(this);
    catalog.removeListener(_changed);
    catalog.dispose();
    favorites.dispose();
    queue.dispose();
    widget.posterCache?.close();
    remote.dispose();
    gridScroll.dispose();
    sourcesScroll.dispose();
    super.dispose();
  }

  Widget button(
    String id,
    String label,
    VoidCallback? action, {
    IconData? icon,
    bool selected = false,
  }) => RemoteButton(
    key: ValueKey(id),
    id: id,
    focus: remote,
    onPressed: action,
    selected: selected,
    radius: widget.runtime.tv ? 24 : 12,
    child: icon == null
        ? Text(label, textAlign: TextAlign.center)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
  );

  Future<void> browse({
    CatalogKind? kind,
    bool? saved,
    bool? queued,
    String? search,
  }) async {
    cancelPlayback();
    if (screen != 'catalog') setState(() => screen = 'catalog');
    final target = kind == null ? remote.last : 'kind-${kind.name}';
    final current = FocusManager.instance.primaryFocus;
    if (current is! RemoteFocusNode || current.id != target) {
      remote.restore(target);
    }
    final request = catalog.browse(
      kind: kind,
      favoritesOnly: saved,
      queueOnly: queued,
      search: search,
      filter: kind != null || saved != null || queued != null
          ? const CatalogFilter()
          : null,
    );
    if (mounted && gridScroll.hasClients && gridScroll.offset != 0) {
      gridScroll.jumpTo(0);
    }
    await request;
  }

  void home() {
    cancelPlayback();
    setState(() {
      screen = 'catalog';
    });
    remote.restore('home');
    unawaited(catalog.resetToHome());
  }

  void open(CatalogTitle title) {
    sourceBackTarget = null;
    returnTile = 'title-${title.kind.name}-${title.id}';
    expandedSources.clear();
    hiddenSourceProviders.clear();
    sourceQuery = '';
    sourceSeason = sourceEpisode = null;
    unawaited(catalog.open(title));
    remote.restore('detail-back');
  }

  Future<void> titleMenu(CatalogTitle title) async {
    final tile = 'title-${title.kind.name}-${title.id}';
    final eligible = FavoritesController.eligible(title);
    final result = await dialog<String>(
      TitleContextMenu(
        title: title,
        english: preferences.english,
        favorite: eligible ? favorites.contains(title) : null,
        queued: eligible ? queue.contains(title) : null,
        watched: eligible ? watched.titleWatched(title) : null,
        manuallyWatched: watched.manuallyWatched(title),
      ),
      restore: tile,
    );
    if (!mounted) return;
    switch (result) {
      case 'watch':
        open(title);
      case 'favorite':
        await toggle(favorites, title, tile);
      case 'queue':
        await toggle(queue, title, tile);
      case 'unwatch':
      case 'watched':
        try {
          if (result == 'unwatch') {
            await watched.removeTitleMark(title);
          } else {
            await watched.markTitle(title);
          }
        } catch (_) {
          if (mounted) {
            await message(
              tr(
                'Не удалось сохранить отметку',
                'Could not save watched status',
              ),
            );
          }
        }
    }
  }

  Future<T?> dialog<T>(Widget child, {String? restore}) async {
    final target = restore ?? remote.last;
    modal = true;
    try {
      return await showDialog<T>(
        context: navigator.currentContext!,
        animationStyle:
            !preferences.tvAnimations ||
                MediaQuery.disableAnimationsOf(navigator.currentContext!)
            ? AnimationStyle.noAnimation
            : null,
        builder: (_) => child,
      );
    } finally {
      modal = false;
      if (mounted) remote.restore(target);
    }
  }

  Future<void> back() async {
    if (backBusy || modal || watchHistory.removing) return;
    if (screen == 'history' &&
        historyPage.currentState?.exitSelection() == true) {
      return;
    }
    if (widget.runtime.tv && screen == 'catalog' && catalog.selected != null) {
      final node = FocusManager.instance.primaryFocus;
      final id = node is RemoteFocusNode ? node.id : null;
      final rows = sourceRows;
      final inList = rows.any((row) {
        final source = row.source;
        if (source == null) return id == _sourceControl(row);
        final suffix = '${source.row.provider.name}-${source.row.id}';
        return id == 'source-$suffix' ||
            id == 'update-$suffix' ||
            id == 'watched-$suffix';
      });
      if (inList && id != sourceBackTarget) {
        final first = rows.firstWhere(
          (row) => row.source?.canWatch ?? true,
          orElse: () => rows.first,
        );
        sourceBackTarget = _sourceControl(first);
        resetSourceScroll();
        remote.restore(sourceBackTarget, fallback: 'source-search');
        return;
      }
    }
    sourceBackTarget = null;
    cancelPlayback();
    if (catalog.selected != null) {
      catalog.back();
      remote.restore(returnTile);
      return;
    }
    if (screen != 'catalog') {
      final from = screen;
      setState(() => screen = 'catalog');
      remote.restore(from);
      return;
    }
    if (catalog.localCollectionOnly ||
        catalog.search.isNotEmpty ||
        catalog.kind != CatalogKind.movies) {
      home();
      return;
    }
    backBusy = true;
    final exit = await dialog<bool>(
      Builder(
        builder: (context) => AlertDialog(
          title: Text(tr('Закрыть FreeScene?', 'Close FreeScene?')),
          actions: [
            TextButton(
              autofocus: widget.runtime.tv,
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Остаться', 'Stay')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Закрыть', 'Close')),
            ),
          ],
        ),
      ),
    );
    backBusy = false;
    if (mounted && exit == true) {
      if (widget.exit != null) {
        widget.exit!();
      } else {
        await SystemNavigator.pop();
      }
    }
  }

  Future<void> search({bool voice = false}) async {
    if (modal) return;
    cancelPlayback();
    if (voice) {
      final result = await dialog<String>(
        AndroidVoiceDialog(english: preferences.english, listen: widget.voice),
        restore: 'voice',
      );
      if (!mounted) return;
      if (result != null && result.trim().isNotEmpty) {
        final request = browse(search: result.trim());
        remote.restore('search');
        await request;
      }
      return;
    }
    final query = await dialog<String>(
      AndroidSearchDialog(
        initial: catalog.search,
        english: preferences.english,
        voice: widget.voice,
        allowVoice: !widget.runtime.tv,
      ),
      restore: 'search',
    );
    if (mounted && query != null) {
      final request = browse(search: query);
      remote.restore('search');
      await request;
    }
  }

  Future<void> save(Preferences value) async {
    setState(() => preferences = value);
    catalog.setEnglish(value.english);
    try {
      await widget.savePreferences(value);
      await AndroidRuntime.channel.invokeMethod<void>(
        'configurePlaybackLanguage',
        {'english': value.english},
      );
    } catch (_) {
      if (mounted) {
        await message(
          tr('Не удалось сохранить настройки.', 'Could not save preferences.'),
        );
      }
    }
  }

  Future<void> message(String text) => dialog<void>(
    Builder(
      builder: (context) => AlertDialog(
        scrollable: true,
        content: Text(text),
        actions: [
          FilledButton(
            autofocus: widget.runtime.tv,
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Закрыть', 'Close')),
          ),
        ],
      ),
    ),
  );
  Future<void> toggle(
    FavoritesController collection,
    CatalogTitle title,
    String id,
  ) async {
    try {
      await collection.toggle(title);
    } catch (_) {
      if (mounted) {
        await message(
          tr('Не удалось сохранить список.', 'Could not save the list.'),
        );
      }
    }
    if (mounted) remote.restore(id, fallback: 'detail-back');
  }

  Widget _sourceCard(CatalogTitle title, CatalogSource source) {
    final english = preferences.english;
    final updates = widget.updates;
    final events = updates?.pendingEvents(title, source) ?? const <String>{};
    return AndroidSourceCard(
      source: source,
      title: title,
      posterCache: widget.posterCache,
      previewDecodeWidth: budget.posterWidth,
      focus: remote,
      english: english,
      series: title.kind == CatalogKind.series,
      onDownload: !widget.runtime.tv && source.row.isTorrent
          ? () => unawaited(downloadSource(source))
          : null,
      onPlay: source.canWatch ? () => unawaited(play(source)) : null,
      updateLabel: events.isEmpty
          ? null
          : updates?.compactLabel(events, english),
      updateTooltip: events.isEmpty
          ? null
          : updates?.actionTooltip(events, english),
      onUpdate: source.canWatch ? () => unawaited(play(source)) : null,
    );
  }

  Future<void> downloadSource(CatalogSource source) async {
    if (playing) return;
    final epoch = ++playbackEpoch;
    setState(() => playing = true);
    try {
      final resolved = await widget.repository.resolve(source);
      if (!mounted || epoch != playbackEpoch) return;
      await const AndroidTorrents().add(resolved);
      if (mounted) {
        ScaffoldMessenger.of(navigator.currentContext!).showSnackBar(
          SnackBar(
            content: Text(tr('Добавлено в загрузки', 'Added to downloads')),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        await message(
          tr('Не удалось добавить загрузку', 'Could not add download'),
        );
      }
    } finally {
      if (mounted && epoch == playbackEpoch) setState(() => playing = false);
    }
  }

  Future<void> playHistory(WatchEntry entry) async {
    if (entry.data['sourceType'] == 'torrent') {
      await AndroidRuntime.channel.invokeMethod('torrentHistoryPlay', {
        ...entry.watchedIdentity,
        'owner': entry.id,
        'series':
            entry.data['catalogKind'] == 'series' || entry.episode != null,
        'playerDark': preferences.appearance == AppAppearance.dark,
      });
    } else {
      final match = await resolveHistorySource(entry, widget.repository);
      if (!mounted || screen != 'history') return;
      await play(match.source, historyTitle: match.title, replay: entry);
    }
  }

  Future<void> play(
    CatalogSource source, {
    CatalogTitle? historyTitle,
    WatchEntry? replay,
  }) async {
    if (playing) return;
    final epoch = ++playbackEpoch;
    final target = remote.last;
    final restoreTarget = target != null && target.startsWith('update-')
        ? 'source-${target.substring('update-'.length)}'
        : target;
    final selectedTitle = historyTitle ?? catalog.selected;
    final identity = watchedIdentity(selectedTitle, source);
    final isSeries = selectedTitle?.kind == CatalogKind.series;
    setState(() => playing = true);
    try {
      if (widget.play != null) {
        await widget.play!(source);
      } else {
        final resolved = await widget.repository.resolve(source);
        if (!mounted || epoch != playbackEpoch) return;
        final historyMetadata = sourceWatchHistory(
          selectedTitle,
          resolved,
          preferences.english,
        );
        final title =
            selectedTitle?.title(preferences.english) ?? source.row.title;
        if (resolved.row.isTorrent) {
          final playback = {
            ...identity,
            'releaseSession': ?releasePlayback.begin(selectedTitle, source),
            'history': historyMetadata,
            'series': isSeries,
            'playerDark': preferences.appearance == AppAppearance.dark,
          };
          if (widget.runtime.tv) {
            await const AndroidTorrents().open(
              resolved,
              title: title,
              playback: playback,
            );
          } else {
            final id = await const AndroidTorrents().add(resolved);
            if (!mounted || epoch != playbackEpoch) return;
            await const AndroidTorrents().play(
              id,
              title: title,
              playback: playback,
            );
          }
          return;
        }
        final playback = await widget.repository.playback(
          resolved,
          lowRam: widget.runtime.lowRam,
        );
        if (!mounted || epoch != playbackEpoch) return;
        if (playback.kind == SourceKind.embed) {
          await AndroidRuntime.channel.invokeMethod<void>('playWeb', {
            'playerDark': preferences.appearance == AppAppearance.dark,
            ...identity,
            'history': historyMetadata,
            'series': isSeries,
            'provider': playback.provider,
            'providerName': providerDisplayLabel(source.row.provider),
            'title': title,
            'url': historyPlaybackUrl(
              replay,
              playback.url,
              playback.episodes,
            ).toString(),
            'webPlayer':
                replay?.data['webPlayer'] as int? ?? playback.webPlayer ?? 0,
            'episodes': playback.episodes.map((e) => e.toJson()).toList(),
          });
          return;
        }
        final url = playback.url;
        if (!mounted || epoch != playbackEpoch) return;
        if (url.scheme != 'https' || url.userInfo.isNotEmpty) {
          throw const FormatException('Invalid media URL');
        }
        await AndroidRuntime.channel.invokeMethod<void>('play', {
          'playerDark': preferences.appearance == AppAppearance.dark,
          'url': url.toString(),
          'title': title,
          ...identity,
          'history': historyMetadata,
          'series': isSeries,
          'playbackId':
              'source:${resolved.row.provider.name}:${resolved.row.id}',
          'mimeType': playback.mimeType,
          'referrer': playback.referrer?.toString(),
        });
      }
    } catch (_) {
      if (epoch == playbackEpoch) releasePlayback.cancel();
      if (replay != null) rethrow;
      if (mounted && epoch == playbackEpoch) {
        setState(() {
          playing = false;
          if (alternativeSourcesKey(source) case final group?) {
            expandedSources.add(group);
          }
        });
        await message(
          tr(
            'Источник недоступен в Android-плеере. Выберите другой источник.',
            'Source unavailable in the Android player. Choose another source.',
          ),
        );
      }
    } finally {
      if (mounted && epoch == playbackEpoch) {
        setState(() => playing = false);
        remote.restore(restoreTarget, fallback: 'detail-back');
      }
    }
  }

  Future<void> watchTrailer(CatalogTitle title) async {
    final trailer = title.trailer;
    if (playing || trailer == null) return;
    final epoch = ++playbackEpoch;
    final client =
        widget.trailerFactory?.call() ??
        ProviderSetup.current.createTrailerResolver(
          'FreeScene/${widget.runtime.version} Android',
        );
    trailerClient = client;
    setState(() => playing = true);
    try {
      final media = await client.resolve(trailer);
      if (!mounted || epoch != playbackEpoch) return;
      if (media.webProvider != null) {
        await AndroidRuntime.channel.invokeMethod<void>('playWeb', {
          'playerDark': preferences.appearance == AppAppearance.dark,
          'provider': media.webProvider,
          'title':
              '${tr('Трейлер', 'Trailer')} · ${title.title(preferences.english)}',
          'url': media.url.toString(),
        });
        return;
      }
      await AndroidRuntime.channel.invokeMethod<void>('play', {
        'playerDark': preferences.appearance == AppAppearance.dark,
        'url': media.url.toString(),
        'referrer': media.referrer?.toString(),
        'title':
            '${tr('Трейлер', 'Trailer')} · ${title.title(preferences.english)}',
      });
    } catch (_) {
      if (mounted && epoch == playbackEpoch) {
        await message(
          tr(
            'Не удалось открыть трейлер. Повторите попытку.',
            'Could not open the trailer. Retry.',
          ),
        );
      }
    } finally {
      client.close();
      if (identical(trailerClient, client)) trailerClient = null;
      if (mounted && epoch == playbackEpoch) {
        setState(() => playing = false);
        remote.restore('trailer', fallback: 'detail-back');
      }
    }
  }

  void cancelPlayback() {
    ++playbackEpoch;
    releasePlayback.cancel();
    widget.repository.cancelPlayback();
    trailerClient?.close();
    trailerClient = null;
    if (playing && mounted) setState(() => playing = false);
  }

  @override
  Widget build(BuildContext context) => WatchedScope(
    controller: watched,
    child: MaterialApp(
      navigatorKey: navigator,
      debugShowCheckedModeBanner: false,
      title: 'FreeScene',
      themeAnimationDuration: !preferences.tvAnimations
          ? Duration.zero
          : const Duration(milliseconds: 200),
      theme: preferences.appearance == AppAppearance.dark
          ? darkTheme
          : lightTheme,
      locale: Locale(preferences.language.name),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Single-line dialog inputs must let the remote leave vertically. Keep
      // left/right available for moving the caret and adjusting sliders.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations:
              !preferences.tvAnimations ||
              MediaQuery.disableAnimationsOf(context),
        ),
        child: !widget.runtime.tv
            ? child!
            : Shortcuts(
                shortcuts: const {
                  SingleActivator(
                    LogicalKeyboardKey.arrowUp,
                  ): DirectionalFocusIntent(
                    TraversalDirection.up,
                    ignoreTextFields: false,
                  ),
                  SingleActivator(
                    LogicalKeyboardKey.arrowDown,
                  ): DirectionalFocusIntent(
                    TraversalDirection.down,
                    ignoreTextFields: false,
                  ),
                  SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
                  SingleActivator(LogicalKeyboardKey.gameButtonA):
                      ActivateIntent(),
                },
                child: FocusTraversalGroup(
                  policy: RemoteDialogTraversalPolicy(),
                  child: child!,
                ),
              ),
      ),
      home: Builder(
        builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(back());
          },
          child: Shortcuts(
            shortcuts: {
              if (widget.runtime.tv) ...{
                const SingleActivator(LogicalKeyboardKey.select):
                    const ActivateIntent(),
                const SingleActivator(LogicalKeyboardKey.gameButtonA):
                    const ActivateIntent(),
              },
              const SingleActivator(LogicalKeyboardKey.escape):
                  const _BackIntent(),
              const SingleActivator(LogicalKeyboardKey.goBack):
                  const _BackIntent(),
            },
            child: Actions(
              actions: {
                _BackIntent: CallbackAction<_BackIntent>(
                  onInvoke: (_) {
                    unawaited(back());
                    return null;
                  },
                ),
              },
              child: Scaffold(
                resizeToAvoidBottomInset: widget.runtime.tv,
                bottomNavigationBar: widget.runtime.tv
                    ? null
                    : _mobileNavigation(),
                body: SafeArea(
                  top: !widget.runtime.tv,
                  bottom: !widget.runtime.tv,
                  left: !widget.runtime.tv,
                  right: !widget.runtime.tv,
                  child: FocusTraversalGroup(
                    policy: widget.runtime.tv
                        ? traversal
                        : ReadingOrderTraversalPolicy(),
                    child: Row(
                      children: [
                        if (widget.runtime.tv) ...[
                          _rail(),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Column(
                            children: [
                              if (screen == 'catalog')
                                RepaintBoundary(child: _toolbar()),
                              Expanded(
                                child: screen == 'settings'
                                    ? _settings()
                                    : screen == 'history'
                                    ? WatchHistoryPage(
                                        key: historyPage,
                                        mobile: !widget.runtime.tv,
                                        controller: watchHistory,
                                        english: preferences.english,
                                        remote: remote,
                                        onBack: () => unawaited(back()),
                                        onPlay: playHistory,
                                        onOpenTitle: (entry) async {
                                          final title = entry.catalogTitle;
                                          if (title == null) return;
                                          setState(() => screen = 'catalog');
                                          open(title);
                                        },
                                      )
                                    : screen == 'downloads'
                                    ? AndroidDownloads(
                                        focus: remote,
                                        back: () => unawaited(back()),
                                        english: preferences.english,
                                      )
                                    : catalog.selected == null
                                    ? CatalogSectionSwipe(
                                        key: const ValueKey(
                                          'catalog-section-swipe',
                                        ),
                                        value: catalog.kind,
                                        kinds: const [
                                          CatalogKind.movies,
                                          CatalogKind.series,
                                        ],
                                        onChanged:
                                            widget.runtime.tv ||
                                                catalog.search.isNotEmpty
                                            ? null
                                            : (kind) =>
                                                  unawaited(browse(kind: kind)),
                                        child: _catalog(),
                                      )
                                    : _details(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  void history() {
    cancelPlayback();
    catalog.back();
    setState(() => screen = 'history');
    unawaited(watchHistory.refresh());
    remote.restore('history-back');
  }

  Future<void> lists() async {
    modal = true;
    final current = screen == 'history'
        ? 'history'
        : screen == 'catalog'
        ? (catalog.favoritesOnly
              ? 'favorites'
              : catalog.queueOnly
              ? 'queue'
              : '')
        : '';
    try {
      final choice = await showModalBottomSheet<String>(
        context: navigator.currentContext!,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              for (final item in [
                (
                  'favorites',
                  Icons.favorite_border,
                  tr('Избранное', 'Favorites'),
                ),
                ('queue', Icons.playlist_play, tr('Очередь', 'Queue')),
                ('history', Icons.history, tr('История', 'History')),
              ])
                ListTile(
                  key: ValueKey('lists-${item.$1}'),
                  leading: Icon(item.$2),
                  title: Text(item.$3),
                  trailing: current == item.$1 ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(context, item.$1),
                ),
            ],
          ),
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == 'history') {
        history();
      } else {
        await browse(
          saved: choice == 'favorites',
          queued: choice == 'queue',
          search: '',
        );
      }
    } finally {
      modal = false;
    }
  }

  void downloads() {
    cancelPlayback();
    catalog.back();
    setState(() => screen = 'downloads');
    remote.restore('downloads-back');
  }

  void settings() {
    cancelPlayback();
    catalog.back();
    setState(() => screen = 'settings');
    remote.restore('settings-back');
  }

  Widget _rail() => Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      final compact = preferences.sidebarCollapsed;
      Widget item(
        String id,
        IconData icon,
        String label,
        VoidCallback action, {
        bool selected = false,
      }) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: RemoteButton(
          id: id,
          focus: remote,
          onPressed: action,
          flat: true,
          selected: selected,
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: label,
            child: compact
                ? Center(child: Icon(icon, size: 21))
                : Row(
                    children: [
                      Icon(icon, size: 21),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      );
      return Container(
        key: const ValueKey('android-tv-sidebar'),
        width: compact ? 74 : 144,
        margin: const EdgeInsets.fromLTRB(12, 16, 0, 16),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: .35),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            item(
              'home',
              AppIcons.home,
              tr('Каталог', 'Catalogue'),
              home,
              selected: screen == 'catalog',
            ),
            item(
              'history',
              Icons.history_rounded,
              tr('История', 'History'),
              history,
              selected: screen == 'history',
            ),
            const Spacer(),
            item(
              'settings',
              AppIcons.settings,
              tr('Настройки', 'Settings'),
              settings,
              selected: screen == 'settings',
            ),
            RemoteButton(
              id: 'about-brand',
              focus: remote,
              flat: true,
              radius: 22,
              padding: const EdgeInsets.all(4),
              onPressed: () => unawaited(about()),
              child: Tooltip(
                message: tr('О приложении', 'About'),
                child: const BrandIcon(size: 38),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _mobileNavigation() => Builder(
    builder: (context) => Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Container(
          key: const ValueKey('android-mobile-navigation'),
          margin: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              for (final item in [
                ('home', AppIcons.home, tr('Домой', 'Home'), home),
                (
                  'downloads',
                  AppIcons.download,
                  tr('Загрузки', 'Downloads'),
                  downloads,
                ),
                (
                  'settings',
                  AppIcons.settings,
                  tr('Настройки', 'Settings'),
                  settings,
                ),
                (
                  'lists',
                  Icons.list_alt,
                  tr('Списки', 'Lists'),
                  () => unawaited(lists()),
                ),
              ])
                Expanded(
                  child: RemoteButton(
                    id: item.$1,
                    focus: remote,
                    flat: true,
                    radius: 22,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 8,
                    ),
                    selected:
                        item.$1 ==
                        (screen == 'history' ||
                                (screen == 'catalog' &&
                                    catalog.localCollectionOnly)
                            ? 'lists'
                            : screen == 'catalog'
                            ? 'home'
                            : screen),
                    onPressed: item.$4,
                    child: Tooltip(
                      message: item.$3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (item.$1 == 'home')
                            const BrandIcon(size: 24)
                          else
                            Icon(item.$2),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              item.$3,
                              maxLines: 1,
                              softWrap: false,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _mobileIcon(
    String id,
    IconData icon,
    String label,
    VoidCallback run, {
    bool selected = false,
    bool flat = false,
  }) => SizedBox.square(
    dimension: 48,
    child: RemoteButton(
      id: id,
      focus: remote,
      radius: 24,
      padding: EdgeInsets.zero,
      selected: selected,
      flat: flat,
      onPressed: run,
      child: Tooltip(message: label, child: Icon(icon)),
    ),
  );

  Widget _mobileToolbar() => Builder(
    builder: (context) {
      final title = catalog.selected;
      final detail = title != null;
      final query = detail ? sourceQuery : catalog.search;
      if (!detail) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: MobileCatalogSearch(
            kindSwitch: _androidKindSwitch(context),
            query: catalog.search,
            english: preferences.english,
            filterActive: catalog.filter.active,
            onSearch: (value) => unawaited(browse(search: value)),
            onVoice: () => unawaited(search(voice: true)),
            onFilter: () => unawaited(filters()),
            onRefresh: () => unawaited(browse()),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(
          children: [
            Row(
              children: [
                _mobileIcon(
                  detail ? 'detail-back' : 'filter',
                  detail ? Icons.arrow_back : Icons.filter_alt_outlined,
                  detail ? tr('Назад', 'Back') : tr('Фильтры', 'Filters'),
                  () => unawaited(detail ? back() : filters()),
                  flat: true,
                  selected: !detail && catalog.filter.active,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: RemoteButton(
                    id: detail ? 'source-search' : 'search',
                    focus: remote,
                    radius: 28,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    onPressed: () =>
                        unawaited(detail ? searchSources() : search()),
                    child: Row(
                      children: [
                        const Icon(Icons.search),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            query.isEmpty
                                ? (detail
                                      ? tr(
                                          'Поиск по найденному',
                                          'Search results',
                                        )
                                      : tr('Поиск', 'Search'))
                                : query,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (query.isNotEmpty)
                  _mobileIcon(
                    detail ? 'source-clear' : 'clear-search',
                    Icons.close,
                    tr('Очистить поиск', 'Clear search'),
                    () {
                      if (detail) {
                        setState(() {
                          sourceQuery = '';
                        });
                        resetSourceScroll();
                      } else {
                        unawaited(browse(search: ''));
                      }
                    },
                    flat: true,
                  ),
                if (!detail) ...[
                  _mobileIcon(
                    'voice',
                    Icons.mic,
                    tr('Голосовой поиск', 'Voice search'),
                    () => unawaited(search(voice: true)),
                    flat: true,
                  ),
                  _mobileIcon(
                    'refresh',
                    Icons.refresh,
                    tr('Обновить', 'Refresh'),
                    () => unawaited(browse()),
                    flat: true,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            if (detail && FavoritesController.eligible(title))
              Row(
                children: [
                  if (title.kind == CatalogKind.series)
                    Expanded(child: _sourceToolbar(showSearch: false))
                  else
                    const Spacer(),
                  const SizedBox(width: 8),
                  _mobileIcon(
                    'favorite-title',
                    Icons.favorite_border,
                    tr('В избранное', 'Save'),
                    () => unawaited(toggle(favorites, title, 'favorite-title')),
                    selected: favorites.contains(title),
                  ),
                  const SizedBox(width: 6),
                  _mobileIcon(
                    'queue-title',
                    Icons.playlist_play,
                    tr('В очередь', 'Queue'),
                    () => unawaited(toggle(queue, title, 'queue-title')),
                    selected: queue.contains(title),
                  ),
                ],
              )
            else if (!detail)
              _androidKindSwitch(context),
          ],
        ),
      );
    },
  );

  Widget _androidKindSwitch(BuildContext context) {
    if (catalog.search.isNotEmpty) {
      return SizedBox(
        width: widget.runtime.tv ? 180 : double.infinity,
        height: 58,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            tr('Результаты поиска', 'Search results'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
        ),
      );
    }
    final colors = Theme.of(context).colorScheme;
    return PillSurface(
      key: const ValueKey('android-kind-switch'),
      child: SizedBox(
        width: widget.runtime.tv ? 170 : double.infinity,
        height: 48,
        child: Stack(
          children: [
            CatalogSelectionThumb(
              index: catalog.kind == CatalogKind.series ? 1 : 0,
              count: 2,
              animate: !widget.runtime.tv,
            ),
            Row(
              children: [
                for (final kind in [CatalogKind.movies, CatalogKind.series])
                  Expanded(
                    child: RemoteButton(
                      id: 'kind-${kind.name}',
                      focus: remote,
                      flat: true,
                      radius: 24,
                      padding: EdgeInsets.zero,
                      selected: catalog.kind == kind,
                      selectedBackground: Colors.transparent,
                      selectedForeground: colors.surface,
                      onPressed: () => unawaited(browse(kind: kind)),
                      child: Text(
                        kind == CatalogKind.movies
                            ? tr('Фильмы', 'Films')
                            : tr('Сериалы', 'Series'),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar() => widget.runtime.tv ? _tvToolbar() : _mobileToolbar();

  Widget _tvToolbar() => Builder(
    builder: (context) {
      final title = catalog.selected;
      Widget action(
        String id,
        IconData icon,
        String label,
        VoidCallback run, {
        bool selected = false,
        bool iconOnly = false,
      }) => RemoteButton(
        id: id,
        focus: remote,
        onPressed: run,
        selected: selected,
        flat: true,
        radius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Tooltip(
          message: label,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21),
              if (!iconOnly) ...[const SizedBox(width: 8), Text(label)],
            ],
          ),
        ),
      );
      if (title != null) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: PillSurface(
            child: Row(
              key: const ValueKey('android-catalog-toolbar'),
              children: [
                TvBackButton(
                  id: 'detail-back',
                  focus: remote,
                  label: tr('Назад', 'Back'),
                  onPressed: back,
                ),
                const SizedBox(width: 8),
                Expanded(child: _sourceToolbar()),
                const SizedBox(width: 8),
                if (FavoritesController.eligible(title)) ...[
                  action(
                    'favorite-title',
                    AppIcons.heartPlus,
                    tr('В избранное', 'Save'),
                    () => unawaited(toggle(favorites, title, 'favorite-title')),
                    selected: favorites.contains(title),
                    iconOnly: true,
                  ),
                  action(
                    'queue-title',
                    Icons.playlist_add_rounded,
                    tr('В очередь', 'Queue'),
                    () => unawaited(toggle(queue, title, 'queue-title')),
                    selected: queue.contains(title),
                    iconOnly: true,
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: LayoutBuilder(
          builder: (context, bounds) {
            return Row(
              key: const ValueKey('android-catalog-toolbar'),
              children: [
                _androidKindSwitch(context),
                const SizedBox(width: 8),
                TvCollectionButton(
                  id: 'favorites',
                  icon: Icons.favorite_border_rounded,
                  label: tr('Избранное', 'Favorites'),
                  focus: remote,
                  selected: catalog.favoritesOnly,
                  onPressed: () => unawaited(
                    browse(saved: !catalog.favoritesOnly, queued: false),
                  ),
                ),
                const SizedBox(width: 8),
                TvCollectionButton(
                  id: 'queue',
                  icon: Icons.playlist_play_rounded,
                  label: tr('Очередь', 'Queue'),
                  focus: remote,
                  selected: catalog.queueOnly,
                  onPressed: () => unawaited(
                    browse(queued: !catalog.queueOnly, saved: false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TvSearchPill(
                    keepOpen: () => modal,
                    content: (expanded, width) => Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              width: expanded ? double.infinity : 48,
                              child: RemoteButton(
                                id: 'search',
                                focus: remote,
                                flat: true,
                                radius: 24,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                onPressed: () => unawaited(search()),
                                child: Tooltip(
                                  message: tr('Поиск', 'Search'),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.search_rounded,
                                        size: 22,
                                      ),
                                      if (expanded && width > 285) ...[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            catalog.search.isEmpty
                                                ? tr('Поиск', 'Search')
                                                : catalog.search,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (expanded) ...[
                          action(
                            'voice',
                            Icons.mic_none_rounded,
                            tr('Голосовой поиск', 'Voice search'),
                            () => unawaited(search(voice: true)),
                            iconOnly: true,
                          ),
                          action(
                            'filter',
                            Icons.tune_rounded,
                            tr('Фильтры', 'Filters'),
                            () => unawaited(filters()),
                            selected: catalog.filter.active,
                            iconOnly: true,
                          ),
                          action(
                            'refresh',
                            Icons.refresh_rounded,
                            tr('Обновить', 'Refresh'),
                            () => unawaited(catalog.browse()),
                            iconOnly: true,
                          ),
                          if (catalog.search.isNotEmpty)
                            action(
                              'clear-search',
                              Icons.close_rounded,
                              tr('Очистить', 'Clear'),
                              () => unawaited(browse(search: '')),
                              iconOnly: true,
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    },
  );

  void loadNearEnd() {
    if (!mounted ||
        screen != 'catalog' ||
        catalog.selected != null ||
        !gridScroll.hasClients ||
        !gridScroll.position.hasContentDimensions ||
        catalog.loading ||
        catalog.loadingMore ||
        !catalog.hasMore) {
      return;
    }
    if (gridScroll.position.extentAfter < 300) unawaited(catalog.loadMore());
  }

  Widget _catalog() {
    final collection = catalog.queueOnly ? queue : favorites;
    final listError = catalog.localCollectionOnly && collection.error != null;
    final failed = catalog.error != null || listError;
    return Column(
      children: [
        if (catalog.loading || catalog.loadingMore)
          LinearProgressIndicator(value: budget.lite ? 0.5 : null),
        if (failed)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    listError
                        ? tr(
                            'Не удалось прочитать список.',
                            'Could not read the list.',
                          )
                        : catalog.listingError(preferences.english),
                  ),
                ),
                const SizedBox(width: 8),
                button(
                  'catalog-retry',
                  tr('Повторить', 'Retry'),
                  catalog.loadingMore || catalog.loading
                      ? null
                      : () async {
                          if (listError) {
                            await collection.restore();
                          } else {
                            await catalog.retryFailed();
                          }
                          if (mounted &&
                              remote.last == 'catalog-retry' &&
                              catalog.error == null &&
                              screen == 'catalog' &&
                              catalog.selected == null) {
                            final first = catalog.items.firstOrNull;
                            remote.restore(
                              first == null
                                  ? 'search'
                                  : 'title-${first.kind.name}-${first.id}',
                            );
                          }
                        },
                ),
              ],
            ),
          ),
        Expanded(
          child: failed && catalog.items.isEmpty
              ? const SizedBox.shrink()
              : catalog.items.isEmpty
              ? Center(
                  child: Text(
                    catalog.loading
                        ? tr('Загрузка…', 'Loading…')
                        : catalog.localCollectionOnly
                        ? tr('Список пуст', 'Your list is empty')
                        : tr('Ничего не найдено', 'Nothing found'),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, bounds) {
                    final columns = widget.runtime.tv
                        ? (bounds.maxWidth / 160).floor().clamp(3, 6)
                        : math.max(2, (bounds.maxWidth / 180).floor());
                    final gap = widget.runtime.tv ? 16.0 : 10.0;
                    final inset = widget.runtime.tv ? 20.0 : 12.0;
                    final width =
                        (bounds.maxWidth - inset * 2 - (columns - 1) * gap) /
                        columns;
                    final height = widget.runtime.tv
                        ? (width * 1.5 + posterCaptionHeight(context)) * .8
                        : width * 1.85;
                    return GridView.builder(
                      key: PageStorageKey('android-grid-${catalog.kind.name}'),
                      controller: gridScroll,
                      padding: EdgeInsets.all(inset),
                      scrollCacheExtent: ScrollCacheExtent.pixels(
                        height * (budget.lite ? .5 : 2),
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: gap,
                        crossAxisSpacing: gap,
                        mainAxisExtent: height,
                      ),
                      findChildIndexCallback: catalog.globalSearch
                          ? searchTileIndex(catalog.items)
                          : null,
                      itemCount: catalog.items.length,
                      itemBuilder: (context, i) => _poster(catalog.items[i]),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _poster(CatalogTitle title) => RemoteButton(
    key: searchTileKey(title),
    id: 'title-${title.kind.name}-${title.id}',
    focus: remote,
    onPressed: () => open(title),
    onLongPress: () => unawaited(titleMenu(title)),
    tile: true,
    radius: 18,
    padding: EdgeInsets.zero,
    child: PosterCardContent(
      title: title,
      english: preferences.english,
      favorite: favorites.contains(title),
      queued: queue.contains(title),
      cache: widget.posterCache,
      updateLabel: catalog.localCollectionOnly
          ? widget.updates?.label(title, preferences.english)
          : null,
    ),
  );

  Future<void> searchSources() async {
    final selected = catalog.selected;
    final query = await dialog<String>(
      AndroidSearchDialog(
        initial: sourceQuery,
        english: preferences.english,
        allowVoice: false,
        label: tr('Поиск по найденному', 'Search results'),
      ),
      restore: 'source-search',
    );
    if (!mounted ||
        query == null ||
        catalog.selected?.id != selected?.id ||
        catalog.selected?.kind != selected?.kind) {
      return;
    }
    setState(() {
      sourceQuery = query.trim();
    });
    resetSourceScroll();
  }

  Future<void> chooseSourceNumber({required bool season}) async {
    final title = catalog.selected;
    final values = season
        ? availableSourceSeasons(catalog.sources)
        : availableSourceEpisodes(catalog.sources, season: sourceSeason);
    final selected = season ? sourceSeason : sourceEpisode;
    final label = season ? tr('Сезон', 'Season') : tr('Серия', 'Episode');
    final choice = await dialog<int>(
      Builder(
        builder: (context) => AlertDialog(
          title: Text(label),
          content: SizedBox(
            width: 360,
            height: math.min(320, MediaQuery.sizeOf(context).height * .5),
            child: ListView.builder(
              itemCount: values.length + 1,
              itemBuilder: (context, index) {
                final value = index == 0 ? null : values[index - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: FilledButton(
                    key: ValueKey('source-number-${value ?? 'all'}'),
                    autofocus: widget.runtime.tv && index == 0,
                    style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => Navigator.pop(context, value ?? -1),
                    child: SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              value == null
                                  ? (season
                                        ? tr('Все сезоны', 'All seasons')
                                        : tr('Все серии', 'All episodes'))
                                  : '$label $value',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: Center(
                              child: value == selected
                                  ? const Icon(Icons.check, size: 16)
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Закрыть', 'Close')),
            ),
          ],
        ),
      ),
      restore: season ? 'source-season' : 'source-episode',
    );
    if (!mounted ||
        choice == null ||
        catalog.selected?.id != title?.id ||
        catalog.selected?.kind != title?.kind) {
      return;
    }
    setState(() {
      if (season) {
        sourceSeason = choice < 0 ? null : choice;
        sourceEpisode = null;
      } else {
        sourceEpisode = choice < 0 ? null : choice;
      }
    });
    resetSourceScroll();
  }

  Widget _sourceToolbar({bool showSearch = true}) => LayoutBuilder(
    builder: (context, bounds) {
      final series = catalog.selected?.kind == CatalogKind.series;
      Widget number(bool season) {
        final value = season ? sourceSeason : sourceEpisode;
        final name = season ? tr('Сезон', 'Season') : tr('Серия', 'Episode');
        return SizedBox(
          width: widget.runtime.tv ? 132 : (bounds.maxWidth < 480 ? 92 : 112),
          child: RemoteButton(
            id: season ? 'source-season' : 'source-episode',
            focus: remote,
            radius: 28,
            selected: value != null,
            padding: EdgeInsets.symmetric(
              horizontal: widget.runtime.tv ? 14 : 8,
              vertical: 10,
            ),
            onPressed: () => unawaited(chooseSourceNumber(season: season)),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$name${value == null ? '' : ' $value'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.arrow_drop_down, size: 20),
              ],
            ),
          ),
        );
      }

      return Row(
        children: [
          if (showSearch)
            Expanded(
              child: RemoteButton(
                id: 'source-search',
                focus: remote,
                radius: 28,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onPressed: () => unawaited(searchSources()),
                child: Row(
                  children: [
                    const Icon(Icons.search),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sourceQuery.isEmpty
                            ? tr('Поиск по найденному', 'Search results')
                            : sourceQuery,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (showSearch && sourceQuery.isNotEmpty) ...[
            const SizedBox(width: 6),
            RemoteButton(
              id: 'source-clear',
              focus: remote,
              radius: 28,
              padding: const EdgeInsets.all(10),
              onPressed: () {
                setState(() {
                  sourceQuery = '';
                });
                resetSourceScroll();
                remote.restore('source-search');
              },
              child: const Icon(Icons.close),
            ),
          ],
          if (series) ...[
            if (showSearch) const SizedBox(width: 6),
            if (showSearch) number(true) else Expanded(child: number(true)),
            const SizedBox(width: 6),
            if (showSearch) number(false) else Expanded(child: number(false)),
          ],
        ],
      );
    },
  );

  List<SourceResultRow> get sourceRows => sourceResults(
    catalog.sources,
    title: catalog.selected,
    query: sourceQuery,
    hiddenProviders: hiddenSourceProviders,
    season: sourceSeason,
    episode: sourceEpisode,
    updates: widget.updates,
    expanded: expandedSources,
  ).rows;

  String _sourceControl(SourceResultRow row) {
    final source = row.source;
    return source == null
        ? 'source-expand-${row.key}'
        : 'source-${source.row.provider.name}-${source.row.id}';
  }

  Widget _sourceRow(CatalogTitle title, SourceResultRow row) {
    final source = row.source;
    return Padding(
      key: ValueKey(row.key),
      padding: const EdgeInsets.only(bottom: 8),
      child: source != null
          ? _sourceCard(title, source)
          : button(_sourceControl(row), row.label(preferences.english), () {
              setState(() {
                if (!expandedSources.add(row.key)) {
                  expandedSources.remove(row.key);
                }
              });
              scheduleSourceLoad();
              remote.restore(_sourceControl(row));
            }, icon: row.expanded ? Icons.expand_less : Icons.expand_more),
    );
  }

  void resetSourceScroll() {
    if (sourcesScroll.hasClients) sourcesScroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !sourcesScroll.hasClients) return;
      // On a landscape phone the synopsis can fill the viewport. Keep the
      // results in view after submitting a search or choosing an episode.
      if (!widget.runtime.tv &&
          (sourceQuery.isNotEmpty ||
              sourceSeason != null ||
              sourceEpisode != null)) {
        final filters = _sourceFilters.currentContext;
        if (filters != null) Scrollable.ensureVisible(filters);
      }
      loadSourcesNearEnd();
    });
  }

  void scheduleSourceLoad() {
    if (sourceLoadScheduled || !mounted) return;
    sourceLoadScheduled = true;
    // Scroll correction can fire during layout, before newly added rows have
    // updated the extent. Read the final extent to avoid fetching too early.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      sourceLoadScheduled = false;
      _loadSourcesNearEnd();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void loadSourcesNearEnd() => scheduleSourceLoad();

  void _loadSourcesNearEnd() {
    if (!mounted ||
        screen != 'catalog' ||
        catalog.selected == null ||
        modal ||
        playing ||
        !sourcesScroll.hasClients ||
        !sourcesScroll.position.hasContentDimensions ||
        sourcesScroll.position.extentAfter > 450) {
      return;
    }
    for (final entry in catalog.providerStates.entries.toList()) {
      if (!providerIsHidden(entry.key) &&
          !hiddenSourceProviders.contains(entry.key) &&
          entry.value.hasMore &&
          !entry.value.loading &&
          entry.value.error == null) {
        unawaited(catalog.loadMoreSources(entry.key));
      }
    }
  }

  Widget _details() {
    final title = catalog.selected!;
    final rows = sourceRows;
    // Keep focused controls attached to their source when another provider
    // returns or a group of alternatives is expanded.
    final indices = {
      for (var i = 0; i < rows.length; i++) ValueKey(rows[i].key): i,
    };
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.runtime.tv)
          TvEntrance(
            key: ValueKey('hero-${title.kind.name}-${title.id}'),
            child: TvDetailHero(
              title: title,
              english: preferences.english,
              cache: widget.posterCache,
              focus: remote,
              trailer: title.trailer == null
                  ? null
                  : button(
                      'trailer',
                      tr('Трейлер', 'Trailer'),
                      () => unawaited(watchTrailer(title)),
                      icon: Icons.play_circle_outline_rounded,
                    ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, bounds) {
              final description = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.title(preferences.english),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [
                      if (title.year != null) '${title.year}',
                      if (title.rating != null)
                        '★ ${title.rating!.toStringAsFixed(1)}',
                      ?title.genreLabel(preferences.english),
                    ].join(' · '),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title.synopsis(preferences.english).isEmpty &&
                            preferences.english
                        ? 'No English description available'
                        : title.synopsis(preferences.english),
                  ),
                  if (title.trailer != null) ...[
                    const SizedBox(height: 12),
                    button(
                      'trailer',
                      tr('Трейлер', 'Trailer'),
                      () => unawaited(watchTrailer(title)),
                      icon: Icons.movie_outlined,
                    ),
                  ],
                ],
              );
              if (title.poster == null || bounds.maxWidth < 480) {
                return description;
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 150,
                    height: 225,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: CachedPoster(
                        uri: title.poster!,
                        fallback: title.posterFallback,
                        cache: widget.posterCache,
                        decodeWidth: budget.posterWidth,
                        placeholder: const Icon(Icons.movie_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(child: description),
                ],
              );
            },
          ),
        const SizedBox(height: 20),
        if (widget.runtime.tv) ...[
          Text(
            tr('Варианты просмотра', 'Ways to watch'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
        ],
        Wrap(
          key: _sourceFilters,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final provider in catalog.providerStates.keys)
              if (!providerIsHidden(provider))
                button(
                  'source-provider-${provider.name}',
                  providerDisplayLabel(provider),
                  () {
                    setState(() {
                      if (!hiddenSourceProviders.add(provider)) {
                        hiddenSourceProviders.remove(provider);
                      }
                    });
                    scheduleSourceLoad();
                  },
                  selected: !hiddenSourceProviders.contains(provider),
                ),
          ],
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty && !catalog.sourcesLoading)
          Text(
            tr(
              sourceQuery.isEmpty
                  ? 'Доступных источников пока нет. Можно повторить поиск или вернуться.'
                  : 'По запросу ничего не найдено.',
              sourceQuery.isEmpty
                  ? 'No sources yet. Retry or go back.'
                  : 'No matching results.',
            ),
          ),
      ],
    );
    final retries = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in catalog.providerStates.entries)
          if (!providerIsHidden(entry.key) &&
              !hiddenSourceProviders.contains(entry.key) &&
              entry.value.error != null)
            button(
              'more-${entry.key.name}',
              '${tr('Повторить', 'Retry')} · ${providerDisplayLabel(entry.key)}',
              () async {
                await catalog.loadMoreSources(entry.key);
                if (mounted &&
                    catalog.selected?.id == title.id &&
                    remote.last == 'more-${entry.key.name}') {
                  final row = rows.lastOrNull;
                  remote.restore(
                    row == null
                        ? 'source-provider-${entry.key.name}'
                        : _sourceControl(row),
                    fallback: 'detail-back',
                  );
                }
              },
            ),
      ],
    );
    return Column(
      children: [
        if (catalog.sourcesLoading || catalog.detailsLoading || playing)
          LinearProgressIndicator(value: budget.lite ? 0.5 : null),
        Expanded(
          child: CustomScrollView(
            key: ValueKey('sources-${title.kind.name}-${title.id}'),
            controller: sourcesScroll,
            // Mount neighbours ahead of D-pad focus changes on TV.
            scrollCacheExtent: ScrollCacheExtent.pixels(
              widget.runtime.tv ? 520 : 300,
            ),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(child: header),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  findChildIndexCallback: (key) => indices[key],
                  itemBuilder: (_, i) => _sourceRow(title, rows[i]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverToBoxAdapter(child: retries),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settings() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            if (widget.runtime.tv)
              TvBackButton(
                id: 'settings-back',
                focus: remote,
                label: tr('Назад', 'Back'),
                onPressed: back,
              )
            else
              button(
                'settings-back',
                tr('Назад', 'Back'),
                () => unawaited(back()),
                icon: Icons.arrow_back,
              ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                tr('Настройки', 'Settings'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (widget.runtime.tv) ...[
              const SizedBox(width: 16),
              RemoteButton(
                key: const ValueKey('settings-about'),
                id: 'settings-about',
                focus: remote,
                onPressed: () => unawaited(about()),
                radius: 24,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr('О приложении...', 'About...')),
                    const SizedBox(width: 8),
                    const Icon(Icons.info_outline, size: 20),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Интерфейс', 'Interface'),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          button(
                            'language',
                            preferences.english ? 'Русский' : 'English',
                            () => unawaited(
                              save(
                                preferences.copyWith(
                                  language: preferences.english
                                      ? AppLanguage.ru
                                      : AppLanguage.en,
                                ),
                              ),
                            ),
                          ),
                          button(
                            'animations',
                            preferences.tvAnimations
                                ? tr('Анимации: вкл.', 'Animations: on')
                                : tr('Анимации: выкл.', 'Animations: off'),
                            () => unawaited(
                              save(
                                preferences.copyWith(
                                  tvAnimations: !preferences.tvAnimations,
                                ),
                              ),
                            ),
                            icon: preferences.tvAnimations
                                ? Icons.motion_photos_on_rounded
                                : Icons.motion_photos_off_rounded,
                            selected: preferences.tvAnimations,
                          ),
                          if (widget.runtime.tv)
                            button(
                              'sidebar-collapse',
                              tr(
                                'Свернуть левую панель',
                                'Collapse left sidebar',
                              ),
                              () => unawaited(
                                save(
                                  preferences.copyWith(
                                    sidebarCollapsed:
                                        !preferences.sidebarCollapsed,
                                  ),
                                ),
                              ),
                              icon: preferences.sidebarCollapsed
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              selected: preferences.sidebarCollapsed,
                            ),
                          button(
                            'appearance',
                            tr('Сменить тему', 'Change theme'),
                            () => unawaited(
                              save(
                                preferences.copyWith(
                                  appearance:
                                      preferences.appearance ==
                                          AppAppearance.dark
                                      ? AppAppearance.light
                                      : AppAppearance.dark,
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
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Провайдеры', 'Providers'),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final provider in visibleProviders(
                            SourceProvider.values,
                          ))
                            button(
                              'provider-${provider.name}',
                              providerDisplayLabel(provider),
                              () async {
                                final enabled = preferences.providers
                                    .intersection(
                                      SourceProvider.values.toSet(),
                                    );
                                if (!enabled.remove(provider)) {
                                  enabled.add(provider);
                                }
                                await save(
                                  preferences.copyWith(providers: enabled),
                                );
                                await catalog.configureProviders(enabled);
                              },
                              selected: preferences.providers.contains(
                                provider,
                              ),
                              icon: preferences.providers.contains(provider)
                                  ? Icons.check_box
                                  : Icons.check_box_outline_blank,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (!widget.runtime.tv) ...[
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: button(
                    'about',
                    tr('О приложении', 'About'),
                    () => unawaited(about()),
                    icon: Icons.info_outline,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}
