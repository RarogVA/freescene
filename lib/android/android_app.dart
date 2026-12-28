import '../widgets/app_icons.dart';
import '../widgets/resume_panel.dart';
import '../widgets/catalog_style.dart';
import '../catalog/provider_filter.dart';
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
import 'mobile_search_field.dart';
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
  final scaffold = GlobalKey<ScaffoldState>();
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
        'search',
        'clear-search',
        'voice',
        'filter',
        'refresh',
        'favorites',
        'queue',
      ],
      ['resume-title', 'resume', 'resume-dismiss'],
      ['detail-back', 'favorite-title', 'queue-title'],
      ['detail-resume', 'trailer', 'detail-description', 'provider-filter'],
      ['source-season', 'source-episode', 'source-search', 'source-clear'],
    ],
    verticalGroups: const [
      [
        'home',
        'kind-movies',
        'kind-series',
        'history',
        'settings',
        'about-brand',
      ],
    ],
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
  late final darkTheme = androidTheme(dark: true, tv: widget.runtime.tv);
  late final lightTheme = androidTheme(dark: false, tv: widget.runtime.tv);
  bool modal = false, playing = false, backBusy = false;
  int playbackEpoch = 0;
  TrailerResolver? trailerClient;
  var _gridStorage = PageStorageBucket();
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
    watchHistory.addListener(_historyChanged);
    unawaited(watchHistory.refresh());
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

  void _historyChanged() {
    if (mounted && screen == 'catalog') setState(() {});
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
      unawaited(watchHistory.refresh());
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
    watchHistory.removeListener(_historyChanged);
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

  Future<void> browse({bool? saved, bool? queued, String? search}) async {
    cancelPlayback();
    final target = remote.last;
    if (saved != null ||
        queued != null ||
        search != null ||
        screen != 'catalog') {
      setState(() {
        screen = 'catalog';
        _gridStorage = PageStorageBucket();
      });
    }
    final request = catalog.browse(
      favoritesOnly: saved,
      queueOnly: queued,
      search: search,
      filter: saved != null || queued != null ? const CatalogFilter() : null,
    );
    if (gridScroll.hasClients && gridScroll.offset != 0) gridScroll.jumpTo(0);
    if (target != null) remote.restore(target);
    await request;
  }

  void toggleType(CatalogKind kind) {
    cancelPlayback();
    setState(() {
      screen = 'catalog';
      _gridStorage = PageStorageBucket();
    });
    unawaited(catalog.toggleType(kind));
    remote.restore('kind-${kind.name}');
  }

  void home() {
    cancelPlayback();
    setState(() {
      screen = 'catalog';
      // Forget the previous grid even when details have detached it. Back
      // keeps the bucket and restores the selected tile's scroll position.
      _gridStorage = PageStorageBucket();
    });
    remote.restore('home');
    unawaited(catalog.resetToHome());
  }

  void open(CatalogTitle title, {String? returnTo}) {
    cancelPlayback();
    sourceBackTarget = null;
    returnTile = returnTo ?? 'title-${title.kind.name}-${title.id}';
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
    if (scaffold.currentState?.isDrawerOpen == true) {
      scaffold.currentState!.closeDrawer();
      return;
    }
    if (backBusy || modal || watchHistory.removing) return;
    if (screen == 'history' &&
        historyPage.currentState?.exitSelection() == true) {
      return;
    }
    if (widget.runtime.tv && screen == 'catalog' && catalog.selected != null) {
      final node = FocusManager.instance.primaryFocus;
      final id = node is RemoteFocusNode ? node.id : null;
      final rows = _sourceResults.rows;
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
    if (screen != 'catalog') {
      final from = screen;
      setState(() => screen = 'catalog');
      remote.restore(from);
      return;
    }
    if (catalog.selected != null) {
      catalog.back();
      remote.restore(returnTile);
      return;
    }
    if (catalog.localCollectionOnly ||
        catalog.search.isNotEmpty ||
        catalog.filter.active ||
        catalog.typeFilter != null) {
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

  Widget _sourceCard(
    CatalogTitle title,
    CatalogSource source,
    WatchEntry? entry,
  ) {
    final english = preferences.english;
    final updates = widget.updates;
    final events = updates?.pendingEvents(title, source) ?? const <String>{};
    return AndroidSourceCard(
      previouslyPlayed: entry?.matchesSource(source) ?? false,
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

  Future<void> resume(WatchEntry entry) async {
    final selected = catalog.selected;
    try {
      await playHistory(entry);
    } catch (_) {
      if (!mounted ||
          screen != 'catalog' ||
          catalog.selected?.id != selected?.id ||
          catalog.selected?.kind != selected?.kind) {
        return;
      }
      await message(
        tr(
          'Не удалось продолжить просмотр. Выберите другой источник.',
          'Could not resume playback. Choose a different source.',
        ),
      );
    }
  }

  Future<void> playHistory(WatchEntry entry) async {
    if (playing) return;
    final epoch = ++playbackEpoch;
    setState(() => playing = true);
    try {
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
        if (!mounted || epoch != playbackEpoch) return;
        // The regular player now owns cancellation and the busy state.
        playing = false;
        await play(match.source, historyTitle: match.title, replay: entry);
      }
    } finally {
      if (mounted && epoch == playbackEpoch) setState(() => playing = false);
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
                key: scaffold,
                drawer: widget.runtime.tv ? null : _mobileDrawer(),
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
                                        menuButton: widget.runtime.tv
                                            ? null
                                            : _menuButton(),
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
                                        menuButton: _menuButton(),
                                        focus: remote,
                                        back: () => unawaited(back()),
                                        english: preferences.english,
                                      )
                                    : catalog.selected == null
                                    ? PageStorage(
                                        key: ObjectKey(_gridStorage),
                                        bucket: _gridStorage,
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
    setState(() => screen = 'history');
    unawaited(watchHistory.refresh());
    remote.restore('history-back');
  }

  void downloads() {
    cancelPlayback();
    setState(() => screen = 'downloads');
    remote.restore('downloads-back');
  }

  void settings() {
    cancelPlayback();
    setState(() => screen = 'settings');
    remote.restore('settings-back');
  }

  Widget _rail() => Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      final compact = preferences.sidebarCollapsed;
      final short = MediaQuery.sizeOf(context).height < 620;
      final large = MediaQuery.textScalerOf(context).scale(14) > 17;
      Widget item(
        String id,
        IconData icon,
        String label,
        VoidCallback action, {
        bool selected = false,
      }) => RemoteButton(
        id: id,
        focus: remote,
        onPressed: action,
        flat: true,
        selected: selected,
        radius: 22,
        padding: EdgeInsets.symmetric(
          horizontal: 3,
          vertical: short || compact ? 6 : 12,
        ),
        child: Tooltip(
          message: label,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: short ? 22 : 25),
              if (!compact) ...[
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
      final inCatalog = screen == 'catalog';
      return Container(
        key: const ValueKey('android-tv-sidebar'),
        width: compact
            ? 74
            : large
            ? 144
            : 114,
        margin: const EdgeInsets.fromLTRB(12, 16, 0, 16),
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: .65),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      item(
                        'home',
                        AppIcons.home,
                        tr('Домой', 'Home'),
                        home,
                        selected: inCatalog && catalog.typeFilter == null,
                      ),
                      const SizedBox(height: 8),
                      item(
                        'kind-movies',
                        catalogKindIcon(CatalogKind.movies),
                        tr('Фильмы', 'Films'),
                        () => toggleType(CatalogKind.movies),
                        selected:
                            inCatalog &&
                            catalog.typeFilter == CatalogKind.movies,
                      ),
                      const SizedBox(height: 8),
                      item(
                        'kind-series',
                        catalogKindIcon(CatalogKind.series),
                        tr('Сериалы', 'Series'),
                        () => toggleType(CatalogKind.series),
                        selected:
                            inCatalog &&
                            catalog.typeFilter == CatalogKind.series,
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      item(
                        'history',
                        Icons.history_rounded,
                        tr('История', 'History'),
                        history,
                        selected: screen == 'history',
                      ),
                      const SizedBox(height: 8),
                      item(
                        'settings',
                        AppIcons.settings,
                        tr('Настройки', 'Settings'),
                        settings,
                        selected: screen == 'settings',
                      ),
                      const SizedBox(height: 8),
                      RemoteButton(
                        id: 'about-brand',
                        focus: remote,
                        flat: true,
                        radius: 22,
                        padding: const EdgeInsets.all(4),
                        onPressed: () => unawaited(about()),
                        child: Tooltip(
                          message: tr('О приложении', 'About'),
                          child: BrandIcon(size: short || compact ? 38 : 48),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _menuButton() => IconButton(
    key: const ValueKey('remote-menu'),
    tooltip: tr('Меню', 'Menu'),
    icon: const Icon(Icons.menu_rounded),
    onPressed: () {
      FocusManager.instance.primaryFocus?.unfocus();
      scaffold.currentState?.openDrawer();
    },
  );

  Widget _mobileDrawer() => Builder(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      final inCatalog = screen == 'catalog';
      Widget item(
        String id,
        IconData icon,
        String label,
        VoidCallback run, {
        bool active = false,
      }) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: ListTile(
          key: ValueKey('remote-$id'),
          selected: active,
          selectedTileColor: colors.primaryContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          title: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          leading: Icon(icon),
          trailing: active && id.startsWith('kind-')
              ? const Icon(Icons.check_rounded)
              : null,
          onTap: () {
            scaffold.currentState?.closeDrawer();
            run();
          },
        ),
      );
      return Drawer(
        key: const ValueKey('android-mobile-drawer'),
        width: math.min(324, MediaQuery.sizeOf(context).width * .88),
        backgroundColor: colors.surfaceContainerLow,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Row(
                children: [
                  const BrandIcon(size: 32),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'FreeScene',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Закрыть', 'Close'),
                    onPressed: () => scaffold.currentState?.closeDrawer(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              item(
                'home',
                AppIcons.home,
                tr('Домой', 'Home'),
                home,
                active:
                    inCatalog &&
                    catalog.typeFilter == null &&
                    !catalog.localCollectionOnly &&
                    catalog.search.isEmpty,
              ),
              item(
                'kind-movies',
                catalogKindIcon(CatalogKind.movies),
                tr('Фильмы', 'Films'),
                () => toggleType(CatalogKind.movies),
                active: inCatalog && catalog.typeFilter == CatalogKind.movies,
              ),
              item(
                'kind-series',
                catalogKindIcon(CatalogKind.series),
                tr('Сериалы', 'Series'),
                () => toggleType(CatalogKind.series),
                active: inCatalog && catalog.typeFilter == CatalogKind.series,
              ),
              const Divider(),
              item(
                'favorites',
                Icons.favorite_border_rounded,
                tr('Избранное', 'Favorites'),
                () => unawaited(
                  browse(
                    saved: !catalog.favoritesOnly,
                    queued: false,
                    search: '',
                  ),
                ),
                active: inCatalog && catalog.favoritesOnly,
              ),
              item(
                'queue',
                Icons.bookmark_outline_rounded,
                tr('Очередь', 'Queue'),
                () => unawaited(
                  browse(queued: !catalog.queueOnly, saved: false, search: ''),
                ),
                active: inCatalog && catalog.queueOnly,
              ),
              item(
                'downloads',
                AppIcons.download,
                tr('Загрузки', 'Downloads'),
                downloads,
                active: screen == 'downloads',
              ),
              item(
                'history',
                Icons.history_rounded,
                tr('История', 'History'),
                history,
                active: screen == 'history',
              ),
              const Divider(),
              item(
                'settings',
                AppIcons.settings,
                tr('Настройки', 'Settings'),
                settings,
                active: screen == 'settings',
              ),
              item(
                'about-brand',
                Icons.info_outline,
                tr('О приложении', 'About'),
                about,
              ),
            ],
          ),
        ),
      );
    },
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

  Widget _toolbar() {
    final tv = widget.runtime.tv;
    final title = catalog.selected;
    final inset = tv ? 20.0 : 10.0;
    Widget icon(
      String id,
      IconData glyph,
      String label,
      VoidCallback action, {
      bool selected = false,
    }) => _mobileIcon(id, glyph, label, action, selected: selected, flat: true);
    if (title != null) {
      final favorite = favorites.contains(title);
      final queued = queue.contains(title);
      return Padding(
        padding: EdgeInsets.fromLTRB(inset, tv ? 10 : 5, inset, tv ? 10 : 5),
        child: Row(
          key: const ValueKey('android-catalog-toolbar'),
          children: [
            if (!tv) _menuButton(),
            icon('detail-back', Icons.arrow_back, tr('Назад', 'Back'), back),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title.kind == CatalogKind.series
                      ? tr('Сериал', 'Series')
                      : tr('Фильм', 'Film'),
                  style: TextStyle(
                    fontSize: tv ? 18 : 15,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                ),
              ),
            ),
            if (!tv)
              icon(
                'source-search',
                Icons.search_rounded,
                tr('Поиск по найденному', 'Search results'),
                () => unawaited(searchSources()),
                selected: sourceQuery.isNotEmpty,
              ),
            if (FavoritesController.eligible(title)) ...[
              icon(
                'favorite-title',
                favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                favorite
                    ? tr('Убрать из избранного', 'Remove from favorites')
                    : tr('В избранное', 'Add to favorites'),
                () => unawaited(toggle(favorites, title, 'favorite-title')),
                selected: favorite,
              ),
              icon(
                'queue-title',
                queued
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_outline_rounded,
                queued
                    ? tr('Убрать из очереди', 'Remove from queue')
                    : tr('В очередь', 'Queue'),
                () => unawaited(toggle(queue, title, 'queue-title')),
                selected: queued,
              ),
            ],
          ],
        ),
      );
    }
    if (!tv) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: Row(
          children: [
            _menuButton(),
            Expanded(
              child: MobileSearchField(
                key: ValueKey(('mobile-search', _gridStorage)),
                query: catalog.search,
                english: preferences.english,
                onSearch: (q) => unawaited(browse(search: q)),
                onVoice: () => unawaited(search(voice: true)),
              ),
            ),
            IconButton(
              key: const ValueKey('mobile-search-filter'),
              tooltip: tr('Фильтры', 'Filters'),
              isSelected: catalog.filter.active,
              onPressed: filters,
              icon: const Icon(Icons.tune_rounded),
            ),
            IconButton(
              key: const ValueKey('mobile-search-refresh'),
              tooltip: tr('Обновить', 'Refresh'),
              onPressed: () => unawaited(browse()),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Row(
        key: const ValueKey('android-catalog-toolbar'),
        children: [
          Expanded(
            child: PillSurface(
              child: Row(
                children: [
                  Expanded(
                    child: RemoteButton(
                      id: 'search',
                      focus: remote,
                      flat: true,
                      radius: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onPressed: () => unawaited(search()),
                      child: Row(
                        children: [
                          const Icon(Icons.search_rounded, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              catalog.search.isEmpty
                                  ? tr(
                                      'Поиск фильмов и сериалов',
                                      'Search films and series',
                                    )
                                  : catalog.search,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (catalog.search.isNotEmpty)
                    icon(
                      'clear-search',
                      Icons.close_rounded,
                      tr('Очистить', 'Clear'),
                      () {
                        unawaited(browse(search: ''));
                        remote.restore('search');
                      },
                    ),
                  icon(
                    'voice',
                    Icons.mic_none_rounded,
                    tr('Голосовой поиск', 'Voice search'),
                    () => unawaited(search(voice: true)),
                  ),
                  icon(
                    'filter',
                    Icons.tune_rounded,
                    tr('Фильтры', 'Filters'),
                    filters,
                    selected: catalog.filter.active,
                  ),
                  icon(
                    'refresh',
                    Icons.refresh_rounded,
                    tr('Обновить', 'Refresh'),
                    () => unawaited(browse()),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          TvCollectionButton(
            id: 'favorites',
            icon: Icons.favorite_border_rounded,
            label: tr('Избранное', 'Favorites'),
            focus: remote,
            selected: catalog.favoritesOnly,
            onPressed: () =>
                unawaited(browse(saved: !catalog.favoritesOnly, queued: false)),
          ),
          const SizedBox(width: 8),
          TvCollectionButton(
            id: 'queue',
            icon: Icons.bookmark_outline_rounded,
            label: tr('Очередь', 'Queue'),
            focus: remote,
            selected: catalog.queueOnly,
            onPressed: () =>
                unawaited(browse(queued: !catalog.queueOnly, saved: false)),
          ),
        ],
      ),
    );
  }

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

  Widget? _resumePanel() {
    final entry = watchHistory.resumeEntry;
    if (entry == null ||
        catalog.search.isNotEmpty ||
        catalog.localCollectionOnly ||
        catalog.filter.active ||
        (catalog.typeFilter != null &&
            entry.data['catalogKind'] != catalog.typeFilter?.name)) {
      return null;
    }
    final title = entry.resolveTitle(
      catalog.items.followedBy(favorites.titles).followedBy(queue.titles),
      repository: catalog.repository,
    );
    return ResumePanel(
      entry: entry,
      title: title,
      cache: widget.posterCache,
      remote: remote,
      tv: widget.runtime.tv,
      english: preferences.english,
      onOpen: title == null
          ? null
          : () => open(title, returnTo: 'resume-title'),
      onResume: () => unawaited(resume(entry)),
      onDismiss: () {
        watchHistory.dismissResume();
        remote.restore('search');
      },
    );
  }

  Widget _catalog() {
    final collection = catalog.queueOnly ? queue : favorites;
    final listError = catalog.localCollectionOnly && collection.error != null;
    final failed = catalog.error != null || listError;
    final tv = widget.runtime.tv;
    final panel = _resumePanel();
    final heading = catalog.search.isNotEmpty
        ? tr('Результаты поиска', 'Search results')
        : catalog.favoritesOnly
        ? tr('Избранное', 'Favorites')
        : catalog.queueOnly
        ? tr('Очередь', 'Queue')
        : catalog.typeFilter == CatalogKind.movies
        ? tr('Фильмы', 'Films')
        : catalog.typeFilter == CatalogKind.series
        ? tr('Сериалы', 'Series')
        : tr('Каталог', 'Catalogue');
    return Column(
      children: [
        if (catalog.loading || catalog.loadingMore || playing)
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
          child: LayoutBuilder(
            builder: (context, bounds) {
              final large = MediaQuery.textScalerOf(context).scale(14) > 17;
              final gap = tv ? 16.0 : 10.0;
              final inset = tv ? 20.0 : 14.0;
              final columns = tv
                  ? ((bounds.maxWidth - inset * 2) / (large ? 212 : 155))
                        .floor()
                        .clamp(3, 6)
                  : math.max(2, (bounds.maxWidth / 180).floor());
              final width =
                  (bounds.maxWidth - inset * 2 - (columns - 1) * gap) / columns;
              final fullHeight = width * 1.45 + posterCaptionHeight(context);
              final height = tv ? fullHeight * .8 : fullHeight;
              return CustomScrollView(
                key: const PageStorageKey('android-grid'),
                controller: gridScroll,
                scrollCacheExtent: ScrollCacheExtent.pixels(
                  height * (budget.lite ? (tv ? 1 : .5) : 2),
                ),
                slivers: [
                  if (panel != null)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 14, inset, 4),
                      sliver: SliverToBoxAdapter(child: panel),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(inset, 14, inset, 14),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        heading,
                        style: TextStyle(
                          fontFamily: 'Play',
                          fontSize: tv ? 23 : 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (catalog.items.isEmpty && !failed)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          catalog.loading
                              ? tr('Загрузка…', 'Loading…')
                              : catalog.localCollectionOnly
                              ? tr('Список пуст', 'Your list is empty')
                              : tr('Ничего не найдено', 'Nothing found'),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 0, inset, 20),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: gap,
                          crossAxisSpacing: gap,
                          mainAxisExtent: height,
                        ),
                        findChildIndexCallback: searchTileIndex(catalog.items),
                        itemCount: catalog.items.length,
                        itemBuilder: (context, i) => _poster(catalog.items[i]),
                      ),
                    ),
                ],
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
      compactCaption: widget.runtime.tv,
      warning: catalog.warningFor(title),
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

  Future<void> filterProviders() async {
    if (modal) return;
    final providers = visibleProviders(catalog.providerStates.keys);
    if (providers.isEmpty) return;
    modal = true;
    try {
      final result = await chooseProviders(
        navigator.currentContext!,
        providers,
        hiddenSourceProviders,
        english: preferences.english,
      );
      if (!mounted || result == null) return;
      setState(() {
        hiddenSourceProviders
          ..clear()
          ..addAll(result);
      });
      resetSourceScroll();
    } finally {
      modal = false;
      if (mounted) {
        remote.restore('provider-filter', fallback: 'detail-back');
        scheduleSourceLoad();
      }
    }
  }

  void resetSourceFilters() {
    setState(() {
      sourceQuery = '';
      hiddenSourceProviders.clear();
      sourceSeason = sourceEpisode = null;
    });
    resetSourceScroll();
    remote.restore('source-search');
  }

  Widget _sourceToolbar(int count) => LayoutBuilder(
    builder: (context, bounds) {
      final tv = widget.runtime.tv;
      final series = catalog.selected?.kind == CatalogKind.series;
      final active =
          sourceQuery.isNotEmpty ||
          hiddenSourceProviders.isNotEmpty ||
          sourceSeason != null ||
          sourceEpisode != null;
      Widget number(bool season) {
        final value = season ? sourceSeason : sourceEpisode;
        final name = season ? tr('Сезон', 'Season') : tr('Серия', 'Episode');
        return RemoteButton(
          id: season ? 'source-season' : 'source-episode',
          focus: remote,
          radius: 24,
          selected: value != null,
          padding: EdgeInsets.symmetric(horizontal: tv ? 13 : 10, vertical: 8),
          onPressed: () => unawaited(chooseSourceNumber(season: season)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text('$name${value == null ? '' : ' $value'}')),
              const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
            ],
          ),
        );
      }

      final heading = Row(
        children: [
          Flexible(
            child: Text(
              tr('Варианты просмотра', 'Ways to watch'),
              style: TextStyle(
                fontFamily: 'Play',
                fontWeight: FontWeight.w700,
                fontSize: tv ? 21 : 18,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Text(
            '$count',
            style: TextStyle(
              fontSize: tv ? 20 : 17,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
      final buttons = <Widget>[
        if (series) ...[number(true), number(false)],
        if (tv && sourceQuery.isEmpty)
          _mobileIcon(
            'source-search',
            Icons.search_rounded,
            tr('Поиск по найденному', 'Search results'),
            searchSources,
          ),
        if (sourceQuery.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(215, bounds.maxWidth),
            ),
            child: RemoteButton(
              id: tv ? 'source-search' : 'source-query',
              focus: remote,
              selected: true,
              radius: 24,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              onPressed: searchSources,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.search_rounded, size: 20),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      sourceQuery,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (active)
          _mobileIcon(
            'source-clear',
            Icons.filter_alt_off_rounded,
            tr('Сбросить фильтры', 'Reset filters'),
            resetSourceFilters,
          ),
      ];
      final large = MediaQuery.textScalerOf(context).scale(14) > 17;
      if (tv && (!large || bounds.maxWidth >= 970)) {
        return Row(
          children: [
            Expanded(child: heading),
            for (final control in buttons) ...[
              const SizedBox(width: 8),
              control,
            ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          if (buttons.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: buttons),
          ],
        ],
      );
    },
  );

  SourceResults get _sourceResults => sourceResults(
    catalog.sources,
    title: catalog.selected,
    query: sourceQuery,
    hiddenProviders: hiddenSourceProviders,
    season: sourceSeason,
    episode: sourceEpisode,
    updates: widget.updates,
    expanded: expandedSources,
  );

  String _sourceControl(SourceResultRow row) {
    final source = row.source;
    return source == null
        ? 'source-expand-${row.key}'
        : 'source-${source.row.provider.name}-${source.row.id}';
  }

  Widget _sourceRow(
    CatalogTitle title,
    SourceResultRow row,
    WatchEntry? entry,
  ) {
    final source = row.source;
    return Padding(
      key: ValueKey(row.key),
      padding: const EdgeInsets.only(bottom: 8),
      child: source != null
          ? _sourceCard(title, source, entry)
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
    final result = _sourceResults;
    final rows = result.rows;
    final entry = watchHistory.resumeFor(title);
    // Keep focused controls attached to their source when another provider
    // returns or a group of alternatives is expanded.
    final indices = {
      for (var i = 0; i < rows.length; i++) ValueKey(rows[i].key): i,
    };
    final intro = CatalogIntro(
      key: ValueKey('hero-${title.kind.name}-${title.id}'),
      title: title,
      english: preferences.english,
      entry: entry,
      onResume: entry == null ? null : () => unawaited(resume(entry)),
      onTrailer: title.trailer == null
          ? null
          : () => unawaited(watchTrailer(title)),
      onProviders: catalog.providerStates.keys.any((p) => !providerIsHidden(p))
          ? filterProviders
          : null,
      filtered: hiddenSourceProviders.isNotEmpty,
      qualityBadge: qualityBadge(
        catalog.warningFor(title),
        preferences.english,
      ),
      cache: widget.posterCache,
      remote: remote,
      tv: widget.runtime.tv,
    );
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.runtime.tv) TvEntrance(child: intro) else intro,
        SizedBox(height: widget.runtime.tv ? 10 : 16),
        KeyedSubtree(
          key: _sourceFilters,
          child: _sourceToolbar(result.uniqueCount),
        ),
        const SizedBox(height: 10),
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
                    row == null ? 'provider-filter' : _sourceControl(row),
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
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(child: header),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  findChildIndexCallback: (key) => indices[key],
                  itemBuilder: (_, i) => _sourceRow(title, rows[i], entry),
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
            if (!widget.runtime.tv) _menuButton(),
            if (widget.runtime.tv)
              TvBackButton(
                id: 'settings-back',
                focus: remote,
                label: tr('Назад', 'Back'),
                onPressed: back,
              )
            else
              _mobileIcon(
                'settings-back',
                Icons.arrow_back,
                tr('Назад', 'Back'),
                back,
                flat: true,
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
