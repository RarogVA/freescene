import 'widgets/app_icons.dart';
import 'history/watch_history.dart';
import 'history/watch_history_page.dart';
import 'history/history_playback.dart';
import 'catalog/watched.dart';
import 'catalog/tracker_updates.dart';
import 'catalog/release_playback.dart';

import 'package:freescene_provider_api/freescene_provider_api.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'navigation/back_swipe_guard.dart';
import 'navigation/catalog_section_swipe.dart';
import 'domain/notifications.dart';
import 'settings/preferences.dart';
import 'torrent/native_torrent.dart';
import 'torrent/downloads_page.dart';
import 'settings/settings_store.dart';
import 'settings/license_document.dart';
import 'theme/freescene_theme.dart';
import 'widgets/catalog_style.dart';
import 'widgets/desktop_controls.dart';
import 'widgets/desktop_segmented_control.dart';
import 'widgets/voice_search_dialog.dart';
import 'widgets/release_changelog.dart';
import 'catalog/catalog_models.dart';
import 'catalog/catalog_controller.dart';
import 'catalog/catalog_page.dart';
import 'catalog/favorites.dart';
import 'domain/provider_display.dart';
import 'catalog/watch_queue.dart';
import 'catalog/catalog_filter_dialog.dart';
import 'catalog/source_import.dart';
import 'downloads/video_quality_dialog.dart';
import 'android/android_app.dart';

void runFreeScene({required ProviderSetup providers}) {
  ProviderSetup.install(providers);
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'FreeScene',
    ], await rootBundle.loadString('assets/branding/LICENSE.txt'));
    for (final entry in {
      ...{
        'libtorrent': 'libtorrent-LICENSE.txt',
        'try_signal': 'try_signal-LICENSE.txt',
        'Boost': 'Boost-LICENSE.txt',
        'OpenSSL': 'OpenSSL-LICENSE.txt',
        'nlohmann/json': 'nlohmann-json-LICENSE.txt',
      },
      if (!Platform.isAndroid) ...{
        'libVLC': 'libVLC-LGPL-2.1.txt',
        'VLC / FFmpeg / contrib': 'VLC-THIRD-PARTY-NOTICES.txt',
      },
      'Google Material Symbols and Icons': 'Material-Icons-LICENSE.txt',
      'Play': 'Play-OFL.txt',
      if (Platform.isAndroid) 'AndroidX Media3': 'AndroidX-Media3-LICENSE.txt',
      if (Platform.isAndroid) ...{
        'FFmpeg audio': 'ANDROID-AUDIO-NOTICES.txt',
        'FFmpeg LGPL 2.1': 'libVLC-LGPL-2.1.txt',
      },
    }.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString('licenses/${entry.value}'));
    }
  });
  runApp(
    Platform.isAndroid
        ? const AndroidBootstrap()
        : FreeSceneBootstrap(store: SettingsStore.application()),
  );
}

class FreeSceneBootstrap extends StatefulWidget {
  const FreeSceneBootstrap({required this.store, super.key});
  final SettingsStore store;
  @override
  State<FreeSceneBootstrap> createState() => _FreeSceneBootstrapState();
}

class _FreeSceneBootstrapState extends State<FreeSceneBootstrap> {
  late Future<Preferences> _loading = widget.store.load();
  late final _favorites = FavoritesController(
    store: FavoritesStore(widget.store.directory),
  )..restore();
  late final _queue = QueueController(store: QueueStore(widget.store.directory))
    ..restore();
  late final _updates = TrackerUpdates(
    ProviderSetup.current.createCatalog(android: false),
    _favorites,
    _queue,
    file: File('${widget.store.directory.path}/tracker-updates.json'),
  );
  late final _catalogRepository = ProviderSetup.current.createCatalog(
    android: false,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Preferences>(
    future: _loading,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return FreeSceneApp(
          initialPreferences: snapshot.requireData,
          showChangelogOnStartup: true,
          savePreferences: widget.store.save,
          nativeService: const NativeTorrentService(),
          catalogRepository: _catalogRepository,
          createSearchRepository: () =>
              ProviderSetup.current.createCatalog(android: false),
          updates: _updates,
          favorites: _favorites,
          queue: _queue,
        );
      }
      return MaterialApp(
        title: 'FreeScene',
        home: Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Не удалось прочитать настройки FreeScene'),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () =>
                            setState(() => _loading = widget.store.load()),
                        child: const Text('Повторить'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    },
  );
}

enum _Page { movies, series, games, downloads, history, settings }

class FreeSceneApp extends StatefulWidget {
  const FreeSceneApp({
    required this.initialPreferences,
    required this.savePreferences,
    this.nativeService,
    this.showChangelogOnStartup = false,
    this.catalogRepository,
    this.createSearchRepository,
    this.updates,
    this.favorites,
    this.queue,
    super.key,
  });
  final Preferences initialPreferences;
  final Future<void> Function(Preferences) savePreferences;
  final NativeTorrentService? nativeService;
  final bool showChangelogOnStartup;
  final CatalogRepository? catalogRepository;
  final CatalogRepository Function()? createSearchRepository;
  final TrackerUpdates? updates;
  final FavoritesController? favorites;
  final QueueController? queue;

  @override
  State<FreeSceneApp> createState() => _FreeSceneAppState();
}

class _FreeSceneAppState extends State<FreeSceneApp>
    with WidgetsBindingObserver {
  late final watchHistory = WatchHistoryController(
    NativeTorrentService.channel,
  );
  final historyPage = GlobalKey<WatchHistoryPageState>();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(watched.refresh());
      unawaited(widget.updates?.refresh(force: false));
      unawaited(watchHistory.refresh());
    }
  }

  late final watched = WatchedController(NativeTorrentService.channel)
    ..refresh();

  late Preferences _preferences = widget.initialPreferences;
  _Page _page = _Page.movies;
  _Page _lastCatalogPage = _Page.movies;
  bool _showFavorites = false, _showQueue = false;
  late final _favorites = widget.favorites ?? FavoritesController();
  late final _queue = widget.queue ?? QueueController();
  bool get _sidebarCollapsed => _preferences.sidebarCollapsed;
  int _catalogViewGeneration = 0;
  TorrentController? _torrents;
  late final _releasePlayback = ReleasePlayback(widget.updates);
  CatalogController? _catalog;
  final _search = TextEditingController();
  String _catalogSearch = '', _favoriteSearch = '', _queueSearch = '';
  final _navigator = GlobalKey<NavigatorState>();
  Timer? _searchDebounce;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.nativeService != null) {
      NativeTorrentService.channel.setMethodCallHandler((call) async {
        if (call.method == 'canOfferStartupUpdate') {
          return mounted && !(_navigator.currentState?.canPop() ?? true);
        } else if (call.method == 'releasePlaybackStarted') {
          _releasePlayback.started(call.arguments);
        } else if (call.method == 'watchHistoryChanged') {
          await watchHistory.refresh();
        } else if (call.method == 'watchedChanged') {
          await watched.refresh();
        } else if (call.method == 'navigateBack') {
          return _navigateBack(call.arguments);
        } else if (call.method == 'applicationWillTerminate') {
          _torrents?.stopForShutdown();
          _searchDebounce?.cancel();
        } else if (call.method == 'openLicenses') {
          final notices = await collectLicenseNotices();
          if (mounted) {
            await widget.nativeService!.call('showLicenses', {'text': notices});
          }
        }
      });
      unawaited(
        widget.nativeService!
            .call('configureUI', {
              'english': _preferences.english,
              'dark': _preferences.appearance == AppAppearance.dark,
            })
            .catchError((_) => null),
      );
      unawaited(watchHistory.refresh());
      _torrents = TorrentController(
        widget.nativeService!,
        () => _preferences.notifications,
        english: () => _preferences.english,
        chooseVideo: _chooseVideo,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.showChangelogOnStartup &&
          ReleaseChangelog.shouldShow(_preferences.lastSeenChangelog)) {
        final acknowledged = await showDialog<bool>(
          context: _navigator.currentContext!,
          animationStyle: _preferences.tvAnimations
              ? null
              : AnimationStyle.noAnimation,
          builder: (_) => ReleaseChangelog(
            english: _preferences.english,
            lastSeen: _preferences.lastSeenChangelog,
          ),
        );
        if (!mounted) return;
        if (acknowledged == true) {
          await _update(
            _preferences.copyWith(lastSeenChangelog: ReleaseChangelog.version),
          );
        }
      }
      if (!mounted || widget.nativeService == null) return;
      try {
        await widget.nativeService!.call('requestAppPermissionsIfNeeded');
      } catch (_) {
        /* Native status will report unavailable access. */
      }
      if (mounted) _torrents?.start();
    });
    if (widget.catalogRepository != null) {
      widget.updates?.configure(_preferences.providers);
      _catalog = CatalogController(
        widget.catalogRepository!,
        createSearchRepository: widget.createSearchRepository,
        enabledProviders: _preferences.providers,
        searchGames: !_preferences.hideGamesButton,
        english: _preferences.english,
        updates: widget.updates,
        favorites: _favorites,
        queue: _queue,
      )..browse();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    watchHistory.dispose();
    watched.dispose();
    if (widget.nativeService != null) {
      NativeTorrentService.channel.setMethodCallHandler(null);
    }
    _torrents?.dispose();
    _catalog?.dispose();
    _favorites.dispose();
    _queue.dispose();
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  final _messenger = GlobalKey<ScaffoldMessengerState>();

  String text(String ru, String en) => _preferences.english ? en : ru;

  static const _voiceChannel = MethodChannel('freescene/desktop_voice');
  static final _voiceEvents = const EventChannel(
    'freescene/desktop_voice/events',
  ).receiveBroadcastStream();
  Future<void> _voiceSearch() async {
    final query = await showDialog<String>(
      context: _navigator.currentContext!,
      animationStyle: _preferences.tvAnimations
          ? null
          : AnimationStyle.noAnimation,
      builder: (_) => VoiceSearchDialog(
        english: _preferences.english,
        desktop: true,
        listen: () => _voiceChannel.invokeMethod<String>('voiceListen', {
          'language': _preferences.english ? 'en-US' : 'ru-RU',
        }),
        cancel: () => _voiceChannel.invokeMethod<void>('voiceCancel'),
        openSettings: () => _voiceChannel.invokeMethod<void>('voiceSettings'),
        events: _voiceEvents,
      ),
    );
    if (!mounted || query == null || query.isEmpty) return;
    _search.text = query;
    _searchChanged(query, immediate: true);
  }

  List<CatalogKind> get _catalogKinds => [
    CatalogKind.movies,
    CatalogKind.series,
    if (_preferences.showGames) CatalogKind.games,
  ];

  CatalogKind? _activeType;
  void _selectKind(CatalogKind kind) {
    _searchDebounce?.cancel();
    final clear = _catalogKind != null && kind == _activeType;
    if (kind == CatalogKind.games || _activeType == CatalogKind.games) {
      _search.clear();
      _catalogSearch = '';
      _showFavorites = _showQueue = false;
    }
    setState(() {
      _activeType = clear ? null : kind;
      _page = _lastCatalogPage = switch (_activeType) {
        CatalogKind.games => _Page.games,
        CatalogKind.series => _Page.series,
        _ => _Page.movies,
      };
    });
    unawaited(
      _catalog?.browse(
        kind: kind,
        allTypes: clear,
        search: _search.text,
        favoritesOnly: _showFavorites,
        queueOnly: _showQueue,
      ),
    );
  }

  CatalogKind? get _catalogKind => switch (_page) {
    _Page.movies => CatalogKind.movies,
    _Page.series => CatalogKind.series,
    _Page.games => CatalogKind.games,
    _ => null,
  };
  void _selectPage(_Page value, {bool? favoritesOnly, bool? queueOnly}) {
    if (value == _Page.history) unawaited(watchHistory.refresh());
    _searchDebounce?.cancel();
    var nextFavorites = favoritesOnly ?? _showFavorites;
    var nextQueue = queueOnly ?? _showQueue;
    if (favoritesOnly == true) nextQueue = false;
    if (queueOnly == true) nextFavorites = false;
    final changedMode =
        nextFavorites != _showFavorites || nextQueue != _showQueue;
    final changedSection = value != _page || changedMode;
    if (changedSection) _catalog?.resetFilters();
    if (changedMode) {
      if (_showQueue) {
        _queueSearch = _search.text;
      } else if (_showFavorites) {
        _favoriteSearch = _search.text;
      } else {
        _catalogSearch = _search.text;
      }
      _search.text = nextQueue
          ? _queueSearch
          : nextFavorites
          ? _favoriteSearch
          : _catalogSearch;
    }
    setState(() {
      _page = value;
      _showFavorites = nextFavorites;
      _showQueue = nextQueue;
      if (_catalogKind != null) _lastCatalogPage = value;
    });
    if (_catalogKind != null && _catalog != null) {
      if (!changedSection &&
          _catalog!.kind == _catalogKind &&
          _catalog!.search == _search.text.trim() &&
          _catalog!.favoritesOnly == _showFavorites &&
          _catalog!.queueOnly == _showQueue) {
        _catalog!.back();
      } else {
        unawaited(
          _catalog!.browse(
            search: _search.text.trim(),
            favoritesOnly: _showFavorites,
            queueOnly: _showQueue,
          ),
        );
      }
    }
  }

  void _toggleFavoritesView() {
    _selectPage(
      _lastCatalogPage,
      favoritesOnly: !(_catalogKind != null && _showFavorites),
      queueOnly: false,
    );
  }

  void _toggleQueueView() {
    _selectPage(
      _lastCatalogPage,
      favoritesOnly: false,
      queueOnly: !(_catalogKind != null && _showQueue),
    );
  }

  bool _navigateBack(dynamic arguments) {
    if (!mounted || _navigator.currentState?.canPop() == true) return false;
    var editing =
        FocusManager.instance.primaryFocus?.context?.widget is EditableText;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
      element,
    ) {
      if (element.widget is EditableText) {
        editing = true;
        return false;
      }
      return true;
    });
    if (editing) return false;
    if (arguments is! Map || arguments['x'] is! num || arguments['y'] is! num) {
      return false;
    }
    final point = Offset(
      (arguments['x'] as num).toDouble(),
      (arguments['y'] as num).toDouble(),
    );
    if (!point.dx.isFinite ||
        !point.dy.isFinite ||
        BackSwipeGuard.blocks(point)) {
      return false;
    }
    final direction = arguments['direction'];
    if (direction == -1 || direction == 1) {
      if (_catalogKind != null &&
          _catalog?.selected == null &&
          CatalogSectionSwipe.handleNative(point, direction as int)) {
        return true;
      }
      if (direction == 1) return false;
    }
    if (_catalogKind != null && _catalog?.selected != null) {
      _catalog!.back();
      return true;
    }
    if (_page == _Page.history &&
        historyPage.currentState?.exitSelection() == true) {
      return true;
    }
    if (_page == _Page.settings ||
        _page == _Page.downloads ||
        _page == _Page.history) {
      _selectPage(_lastCatalogPage);
      return true;
    }
    if (_catalogKind != null && (_showFavorites || _showQueue)) {
      _selectPage(_lastCatalogPage, favoritesOnly: false, queueOnly: false);
      return true;
    }
    return false;
  }

  void _goHome() {
    _searchDebounce?.cancel();
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _search.clear();
    _catalogSearch = '';
    _favoriteSearch = '';
    _queueSearch = '';
    setState(() {
      _activeType = null;
      _page = _Page.movies;
      _lastCatalogPage = _Page.movies;
      _showFavorites = false;
      _showQueue = false;
      ++_catalogViewGeneration;
    });
    unawaited(_catalog?.resetToHome());
  }

  void _searchChanged(String value, {bool immediate = false}) {
    _searchDebounce?.cancel();
    final query = value.trim(), catalog = _catalog;
    if (catalog == null || _catalogKind == null) return;
    if (query == catalog.search && catalog.error == null) return;
    if (immediate) {
      unawaited(catalog.browse(search: query));
    } else {
      _searchDebounce = Timer(
        const Duration(milliseconds: 250),
        () => catalog.browse(search: query),
      );
    }
  }

  Widget _catalogFilterButton() {
    Widget button(BuildContext context) {
      final enabled =
          _catalog != null &&
          _catalogKind != null &&
          !_showFavorites &&
          !_showQueue;
      final active = enabled && _catalog!.filter.active;
      return DesktopSearchAction(
        key: const ValueKey('catalog-filter'),
        label: text('Фильтр', 'Filter'),
        selected: active,
        onPressed: enabled ? _filterCatalog : null,
        icon: Icons.filter_alt_outlined,
      );
    }

    return _catalog == null
        ? Builder(builder: button)
        : ListenableBuilder(
            listenable: _catalog!,
            builder: (context, _) => button(context),
          );
  }

  Future<void> _filterCatalog() async {
    final filter = await showDialog<CatalogFilter>(
      context: _navigator.currentContext!,
      builder: (context) => CatalogFilterDialog(
        initial: _catalog!.filter,
        english: _preferences.english,
        kind: _catalog!.globalSearch ? null : _catalog!.kind,
      ),
    );
    if (mounted && filter != null) await _catalog!.browse(filter: filter);
  }

  Future<TorrentFile?> _chooseVideo(TorrentTask task) async {
    final index = await widget.nativeService!.call('choosePlayerVideo', {
      'id': task.id,
    });
    if (!mounted || index is! int) return null;
    return task.videos.where((file) => file.index == index).firstOrNull;
  }

  bool _resuming = false;
  Future<void> _resume(WatchEntry entry) async {
    if (_resuming) return;
    _resuming = true;
    try {
      await _playHistory(entry);
    } catch (e) {
      _messenger.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            text(
              'Не удалось продолжить просмотр. Выберите другой источник.',
              'Could not resume playback. Try another source.',
            ),
          ),
        ),
      );
    } finally {
      _resuming = false;
      if (mounted) unawaited(watchHistory.refresh());
    }
  }

  Future<void> _playHistory(WatchEntry entry) async {
    final page = _page, selection = _catalog?.selected;
    final generation = _catalog?.listingGeneration;
    if (entry.data['sourceType'] == 'torrent') {
      await _torrents!.replayHistory(
        entry.id,
        entry.data,
        identity: entry.watchedIdentity,
      );
    } else if (entry.data['sourceType'] == 'download') {
      await widget.nativeService!.call('openDownloadedVideo', {
        'filename': entry.subtitle,
        'directory':
            entry.data['downloadDirectory'] ??
            ProviderSetup.current.downloadDirectory ??
            ProviderSetup.current.downloadProvider?.name,
        'title': entry.title,
        'history': entry.data,
      });
    } else {
      final match = await resolveHistorySource(entry, _catalog!.repository);
      if (!mounted ||
          _page != page ||
          generation != _catalog?.listingGeneration ||
          _catalog?.selected?.kind != selection?.kind ||
          _catalog?.selected?.id != selection?.id) {
        return;
      }
      await _useCatalogSource(
        match.source,
        true,
        historyTitle: match.title,
        replay: entry,
      );
    }
  }

  Future<void> _useCatalogSource(
    CatalogSource source,
    bool watch, {
    CatalogTitle? historyTitle,
    WatchEntry? replay,
  }) async {
    final title = historyTitle ?? _catalog!.selected;
    final identity = watchedIdentity(title, source);
    final resolved = await _catalog!.repository.resolve(source);
    if (!watch && resolved.row.download == DownloadKind.external) {
      if (resolved.uri == null) {
        throw const FormatException('Download source is unavailable');
      }
      await widget.nativeService!.call('openDownload', {
        'url': resolved.uri.toString(),
        'provider': resolved.row.provider.name,
      });
      return;
    }
    if (!watch &&
        resolved.row.provider == ProviderSetup.current.downloadProvider) {
      final qualities = await _torrents!.videoQualities(resolved.row.id);
      if (!mounted) return;
      final quality = await chooseStreamQuality(
        _navigator.currentContext!,
        qualities,
        _preferences.english,
      );
      if (!mounted || quality == null) return;
      await _torrents!.downloadVideo(
        resolved.row.id,
        resolved.row.title,
        quality,
      );
      if (mounted) _downloadAdded();
      return;
    }
    if (!resolved.row.isTorrent) {
      if (!watch || !resolved.canWatch || resolved.uri == null) {
        throw const FormatException('Playback source is unavailable');
      }
      await _torrents!.watchProvider(
        identity: identity,
        history: sourceWatchHistory(title, resolved, _preferences.english),
        url: resolved.row.watch == SourceKind.embed
            ? historyPlaybackUrl(
                replay,
                resolved.uri!,
                resolved.webEpisodes,
              ).toString()
            : resolved.uri.toString(),
        title: resolved.row.title,
        provider: resolved.row.provider.name,
        providerName: providerDisplayLabel(resolved.row.provider),
        kind: resolved.row.watch.name,
        webPlayer: replay?.data['webPlayer'] as int? ?? resolved.webPlayer,
        webEpisodes: resolved.webEpisodes.map((e) => e.toJson()).toList(),
      );
      return;
    }
    final id = await importCatalogSource(_torrents!, resolved);
    if (!mounted) return;
    if (watch) {
      await _torrents!.watch(
        id,
        releaseSession: _releasePlayback.begin(title, source),
        identity: identity,
        history: sourceWatchHistory(title, resolved, _preferences.english),
      );
    } else {
      _downloadAdded();
    }
  }

  void _downloadAdded() {
    _messenger.currentState?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        persist: false,
        content: Text(text('Добавлено в загрузки', 'Added to downloads')),
        action: SnackBarAction(
          label: text('Загрузки', 'Downloads'),
          onPressed: () => _selectPage(_Page.downloads),
        ),
      ),
    );
  }

  Future<void> _showTrailer(CatalogTitle title) async {
    final trailer = title.trailer;
    if (trailer == null || title.kind == CatalogKind.games) return;
    try {
      await widget.nativeService!.call('showTrailer', {
        ...trailer.toJson(),
        'title': title.title(_preferences.english),
      });
    } catch (error) {
      if (!mounted ||
          (error is PlatformException && error.code == 'cancelled')) {
        return;
      }
      _messenger.currentState?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(
            text(
              'Не удалось открыть трейлер. Повторите попытку.',
              'Could not open the trailer. Try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _update(Preferences value) async {
    final changedProviders = !setEquals(
      _preferences.providers,
      value.providers,
    );
    final changedUI =
        _preferences.language != value.language ||
        _preferences.appearance != value.appearance;
    final changedGameVisibility = _preferences.showGames != value.showGames;
    final leaveGames = _lastCatalogPage == _Page.games && !value.showGames;
    setState(() {
      _preferences = value;
      if (leaveGames) {
        _activeType = null;
        _search.clear();
        _lastCatalogPage = _Page.movies;
        if (_page == _Page.games) _page = _Page.movies;
      }
    });
    _catalog?.setEnglish(value.english);
    if (_catalog case final catalog?) {
      if (changedProviders || changedGameVisibility) {
        unawaited(
          catalog.configureProviders(
            value.providers,
            searchGames: !value.hideGamesButton,
          ),
        );
      }
    }
    if (changedUI && widget.nativeService != null) {
      unawaited(
        widget.nativeService!
            .call('configureUI', {
              'english': value.english,
              'dark': value.appearance == AppAppearance.dark,
            })
            .catchError((_) => null),
      );
    }
    try {
      await widget.savePreferences(value);
    } catch (_) {
      if (!mounted) return;
      _messenger.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            text('Не удалось сохранить настройки', 'Could not save settings'),
          ),
        ),
      );
    }
  }

  late final darkTheme = FreeSceneTheme.create(true);
  late final lightTheme = FreeSceneTheme.create(false);

  @override
  Widget build(BuildContext context) {
    final dark = _preferences.appearance == AppAppearance.dark;
    return WatchedScope(
      controller: watched,
      child: MaterialApp(
        title: 'FreeScene',
        navigatorKey: _navigator,
        scaffoldMessengerKey: _messenger,
        debugShowCheckedModeBanner: false,
        locale: Locale(_preferences.language.name),
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: dark ? darkTheme : lightTheme,
        themeAnimationDuration: _preferences.tvAnimations
            ? kThemeAnimationDuration
            : Duration.zero,
        builder: (context, child) => LayoutBuilder(
          builder: (context, constraints) {
            final factor = _preferences.scale / 100;
            final size = Size(
              constraints.maxWidth / factor,
              constraints.maxHeight / factor,
            );
            return FittedBox(
              fit: BoxFit.fill,
              child: SizedBox.fromSize(
                size: size,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    size: size,
                    disableAnimations:
                        !_preferences.tvAnimations ||
                        MediaQuery.disableAnimationsOf(context),
                  ),
                  child: child!,
                ),
              ),
            );
          },
        ),
        home: Scaffold(
          body: Row(
            children: [
              AnimatedContainer(
                key: const ValueKey('sidebar'),
                duration: _preferences.tvAnimations
                    ? const Duration(milliseconds: 240)
                    : Duration.zero,
                curve: Curves.easeInOutCubic,
                width: _sidebarCollapsed ? 76 : 200,
                padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                child: Material(
                  color: dark
                      ? const Color(0xff232325)
                      : const Color(0xffededf0),
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 180;
                      final dense = constraints.maxHeight < 600;
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: IntrinsicHeight(
                            child: Column(
                              children: [
                                const SizedBox(height: 24),
                                _sidebarButton(
                                  context,
                                  key: const ValueKey('sidebar-home'),
                                  compact: compact,
                                  dense: dense,
                                  label: text('Домой', 'Home'),
                                  leading: const Icon(AppIcons.home),
                                  onTap: _goHome,
                                ),
                                for (final kind in _catalogKinds)
                                  _sidebarButton(
                                    context,
                                    key: ValueKey('catalog-kind-${kind.name}'),
                                    compact: compact,
                                    dense: dense,
                                    label: switch (kind) {
                                      CatalogKind.movies => text(
                                        'Фильмы',
                                        'Films',
                                      ),
                                      CatalogKind.series => text(
                                        'Сериалы',
                                        'Series',
                                      ),
                                      CatalogKind.games => text(
                                        'Игры',
                                        'Games',
                                      ),
                                    },
                                    leading: Icon(switch (kind) {
                                      CatalogKind.movies =>
                                        Icons.movie_outlined,
                                      CatalogKind.series =>
                                        Icons.video_library_outlined,
                                      CatalogKind.games =>
                                        Icons.sports_esports_outlined,
                                    }),
                                    selected:
                                        _catalogKind != null &&
                                        _activeType == kind,
                                    onTap: () => _selectKind(kind),
                                  ),
                                const Spacer(),
                                for (final entry in [
                                  (
                                    _Page.downloads,
                                    AppIcons.download,
                                    text('Загрузки', 'Downloads'),
                                  ),
                                  (
                                    _Page.history,
                                    AppIcons.history,
                                    text('История', 'History'),
                                  ),
                                  (
                                    _Page.settings,
                                    AppIcons.settings,
                                    text('Настройки', 'Settings'),
                                  ),
                                ])
                                  _sidebarButton(
                                    context,
                                    key: ValueKey('sidebar-${entry.$1.name}'),
                                    compact: compact,
                                    dense: dense,
                                    label: entry.$3,
                                    leading: Icon(entry.$2),
                                    selected: _page == entry.$1,
                                    onTap: () => _selectPage(entry.$1),
                                  ),
                                _sidebarButton(
                                  context,
                                  key: const ValueKey('sidebar-toggle'),
                                  compact: compact,
                                  dense: dense,
                                  label: _sidebarCollapsed
                                      ? text('Развернуть', 'Expand')
                                      : text('Свернуть', 'Collapse'),
                                  leading: Icon(
                                    _sidebarCollapsed
                                        ? AppIcons.expand
                                        : AppIcons.collapse,
                                  ),
                                  onTap: () => _update(
                                    _preferences.copyWith(
                                      sidebarCollapsed: !_sidebarCollapsed,
                                    ),
                                  ),
                                ),
                                _sidebarButton(
                                  context,
                                  key: const ValueKey('about-branding'),
                                  compact: compact,
                                  dense: dense,
                                  label: 'FreeScene',
                                  onTap: _showAbout,
                                  leading: const BrandIcon(size: 30),
                                ),
                                const SizedBox(height: 12),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: _page == _Page.settings
                          ? _settings()
                          : _page == _Page.history
                          ? WatchHistoryPage(
                              key: historyPage,
                              controller: watchHistory,
                              english: _preferences.english,
                              onBack: () => _selectPage(_lastCatalogPage),
                              onPlay: _playHistory,
                            )
                          : _page == _Page.downloads && _torrents != null
                          ? DownloadsPage(
                              controller: _torrents!,
                              english: _preferences.english,
                              onBack: () => _selectPage(_lastCatalogPage),
                            )
                          : _catalog != null && _catalogKind != null
                          ? CatalogPageView(
                              key: ValueKey(
                                'catalog-view-$_catalogViewGeneration',
                              ),
                              onToggleFavorites: _toggleFavoritesView,
                              onToggleQueue: _toggleQueueView,
                              onTrailer: widget.nativeService == null
                                  ? null
                                  : _showTrailer,
                              controller: _catalog!,
                              english: _preferences.english,
                              history: watchHistory,
                              onResume: _torrents == null ? null : _resume,
                              onKindChanged: _selectKind,
                              kinds: _catalogKinds,
                              searchControls: (refresh) => DesktopSearchField(
                                key: const ValueKey('catalog-search-pill'),
                                fieldKey: const ValueKey('catalog-search'),
                                clearKey: const ValueKey(
                                  'catalog-search-clear',
                                ),
                                controller: _search,
                                label: text('Поиск', 'Search'),
                                clearLabel: text(
                                  'Очистить поиск',
                                  'Clear search',
                                ),
                                expandedWidth: 600,
                                alwaysExpanded: true,
                                trailing: [
                                  DesktopSearchAction(
                                    key: const ValueKey('catalog-voice'),
                                    icon: Icons.mic_none_rounded,
                                    label: text(
                                      'Голосовой поиск',
                                      'Voice search',
                                    ),
                                    onPressed: _voiceSearch,
                                  ),
                                  _catalogFilterButton(),
                                  refresh,
                                ],
                                onChanged: _searchChanged,
                                onCleared: () =>
                                    _searchChanged('', immediate: true),
                                onSubmitted: (value) =>
                                    _searchChanged(value, immediate: true),
                              ),
                              onUseSource: _torrents == null
                                  ? null
                                  : _useCatalogSource,
                            )
                          : _emptyPage(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyPage() {
    final (title, subtitle, icon) = switch (_page) {
      _Page.movies => (
        text('Фильмы', 'Films'),
        text('Пока нет фильмов', 'No films yet'),
        Icons.local_movies_outlined,
      ),
      _Page.series => (
        text('Сериалы', 'Series'),
        text('Пока нет сериалов', 'No series yet'),
        Icons.tv_outlined,
      ),
      _Page.games => (
        text('Игры', 'Games'),
        text('Пока нет игр', 'No games yet'),
        Icons.sports_esports_outlined,
      ),
      _ => (
        text('Загрузки', 'Downloads'),
        text('Загрузок пока нет', 'No downloads yet'),
        AppIcons.download,
      ),
    };
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_catalogKind == null)
            Text(
              title,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
            ),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 52),
                  const SizedBox(height: 20),
                  Text(subtitle),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebarButton(
    BuildContext context, {
    Key? key,
    required bool compact,
    required String label,
    required Widget leading,
    required VoidCallback? onTap,
    bool dense = false,
    bool selected = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final icon = IconTheme.merge(
      data: IconThemeData(
        size: 24,
        weight: 400,
        fill: 0,
        color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
      ),
      child: leading,
    );
    return Tooltip(
      message: label,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 2 : 4),
        child: compact
            ? IconButton.filledTonal(
                key: key,
                isSelected: selected,
                onPressed: onTap,
                icon: icon,
                style: IconButton.styleFrom(
                  backgroundColor: selected
                      ? Theme.of(context).colorScheme.primaryContainer
                      : Colors.transparent,
                  minimumSize: Size(52, dense ? 40 : 48),
                ),
              )
            : ListTile(
                key: key,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                selected: selected,
                enabled: onTap != null,
                minTileHeight: dense ? 40 : null,
                selectedTileColor: Theme.of(context)
                    .colorScheme
                    .primaryContainer,
                leading: icon,
                title: Text(label, maxLines: 1, overflow: TextOverflow.clip),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                minLeadingWidth: 24,
                onTap: onTap,
              ),
      ),
    );
  }

  Future<void> _showAbout() async {
    if (widget.nativeService != null) {
      await widget.nativeService!.call('showAbout');
    }
  }

  Widget _settings() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: DesktopPageHeader(
          key: const ValueKey('settings-header'),
          leading: DesktopActionButton(
            key: const ValueKey('settings-back'),
            label: text('Назад', 'Back'),
            onPressed: () => _selectPage(_lastCatalogPage),
            icon: Icons.arrow_back_rounded,
          ),
          trailing: DesktopActionButton(
            key: const ValueKey('settings-about'),
            label: text('О приложении...', 'About...'),
            icon: AppIcons.info,
            iconAlignment: IconAlignment.end,
            onPressed: _showAbout,
          ),
          title: Text(
            text('Настройки', 'Settings'),
            key: const ValueKey('settings-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      Expanded(child: _settingsContent()),
    ],
  );

  Widget _settingsContent() => ListView(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth >= 896
              ? (constraints.maxWidth - 16) / 2
              : constraints.maxWidth;
          final cards = <Widget>[
            Card(
              key: const ValueKey('settings-interface'),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text('Интерфейс', 'Appearance'),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _settingControl(
                      text('Язык', 'Language'),
                      DesktopSegmentedControl<AppLanguage>(
                        segments: const [
                          DesktopSegment(AppLanguage.ru, 'Русский'),
                          DesktopSegment(AppLanguage.en, 'English'),
                        ],
                        value: _preferences.language,
                        onChanged: (value) =>
                            _update(_preferences.copyWith(language: value)),
                      ),
                    ),
                    _settingControl(
                      text('Тема', 'Theme'),
                      DesktopSegmentedControl<AppAppearance>(
                        segments: [
                          DesktopSegment(
                            AppAppearance.light,
                            text('Светлая', 'Light'),
                          ),
                          DesktopSegment(
                            AppAppearance.dark,
                            text('Тёмная', 'Dark'),
                          ),
                        ],
                        value: _preferences.appearance,
                        onChanged: (value) =>
                            _update(_preferences.copyWith(appearance: value)),
                      ),
                    ),
                    _toggleSetting(
                      label: text('Анимации', 'Animations'),
                      id: 'settings-animations',
                      value: _preferences.tvAnimations,
                      onTooltip: text('Включить анимации', 'Enable animations'),
                      offTooltip: text(
                        'Отключить анимации',
                        'Disable animations',
                      ),
                      onChanged: (enabled) =>
                          _update(_preferences.copyWith(tvAnimations: enabled)),
                    ),
                    _toggleSetting(
                      label: text('Скрывать кнопку игр', 'Hide Games button'),
                      id: 'settings-hide-games',
                      value: _preferences.hideGamesButton,
                      onTooltip: text(
                        'Скрывать кнопку игр',
                        'Hide Games button',
                      ),
                      offTooltip: text(
                        'Показывать кнопку игр',
                        'Show Games button',
                      ),
                      onChanged: (enabled) => _update(
                        _preferences.copyWith(hideGamesButton: enabled),
                      ),
                    ),
                    _settingControl(
                      text('Масштаб', 'Scale'),
                      DesktopSegmentedControl<int>(
                        segments: [
                          for (final value in [100, 125, 150])
                            DesktopSegment(value, '$value %'),
                        ],
                        value: _preferences.scale,
                        onChanged: (value) =>
                            _update(_preferences.copyWith(scale: value)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              key: const ValueKey('settings-notifications'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              text('Уведомления', 'Notifications'),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final event in NotificationEvent.values)
                      SwitchListTile(
                        key: ValueKey(event),
                        title: Text(event.label(_preferences.english)),
                        value: _preferences.notifications.contains(event),
                        onChanged: (enabled) {
                          final changed = {..._preferences.notifications};
                          enabled ? changed.add(event) : changed.remove(event);
                          _update(
                            _preferences.copyWith(notifications: changed),
                          );
                        },
                      ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: DesktopActionButton(
                        key: const ValueKey('settings-request-permissions'),
                        alwaysExpanded: true,
                        icon: Icons.admin_panel_settings_outlined,
                        label: text(
                          'Перезапросить разрешения',
                          'Request permissions again',
                        ),
                        onPressed: widget.nativeService == null
                            ? null
                            : () => widget.nativeService!.call(
                                'requestAppPermissions',
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_torrents != null) ...[
              DownloadLimitsCard(
                key: const ValueKey('settings-download-limits'),
                controller: _torrents!,
                english: _preferences.english,
              ),
            ],
            Card(
              key: const ValueKey('settings-providers'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        text('Провайдеры', 'Providers'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        text(
                          'Источники для поиска и отображения в карточках. ',
                          'Sources to search and display in title details. ',
                        ),
                      ),
                    ),
                    for (final provider in Preferences.availableProviders)
                      CheckboxListTile(
                        key: ValueKey('provider-${provider.name}'),
                        title: Text(providerDisplayLabel(provider)),
                        subtitle: provider.descriptor?.descriptionRu != null
                            ? Text(
                                text(
                                  provider.descriptor!.descriptionRu!,
                                  provider.descriptor!.descriptionEn ??
                                      provider.descriptor!.descriptionRu!,
                                ),
                              )
                            : null,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _preferences.providers.contains(provider),
                        onChanged: (enabled) {
                          final changed = {..._preferences.providers};
                          enabled == true
                              ? changed.add(provider)
                              : changed.remove(provider);
                          _update(_preferences.copyWith(providers: changed));
                        },
                      ),
                  ],
                ),
              ),
            ),
          ];
          return Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final card in cards) SizedBox(width: width, child: card),
            ],
          );
        },
      ),
    ],
  );

  Widget _toggleSetting({
    required String label,
    required String id,
    required bool value,
    required String onTooltip,
    required String offTooltip,
    required ValueChanged<bool> onChanged,
  }) => _settingControl(
    label,
    DesktopSegmentedControl<bool>(
      key: ValueKey(id),
      segments: [
        for (final enabled in [true, false])
          DesktopSegment(
            enabled,
            enabled ? text('Вкл.', 'On') : text('Выкл.', 'Off'),
            tooltip: enabled ? onTooltip : offTooltip,
            key: ValueKey('$id-$enabled'),
          ),
      ],
      value: value,
      onChanged: onChanged,
    ),
  );

  Widget _settingControl(String label, Widget control) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 20,
      runSpacing: 8,
      children: [
        SizedBox(width: 100, child: Text(label)),
        SizedBox(width: 224, child: control),
      ],
    ),
  );
}
