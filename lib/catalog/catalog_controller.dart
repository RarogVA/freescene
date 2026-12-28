import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'catalog_models.dart';
import 'favorites.dart';
import 'quality_check.dart';
import 'source_policy.dart';
import 'tracker_updates.dart';
import 'watch_queue.dart';

class ProviderSources {
  final _seen = <String>{};
  int _excluded = 0;
  List<CatalogSource> items = [];
  int total = 0, next = 0;
  bool loading = false, hasMore = false;
  Object? error;
}

class CatalogController extends ChangeNotifier {
  CatalogController(
    this.repository, {
    this.createSearchRepository,
    this._searchGames = true,
    Set<SourceProvider>? enabledProviders,
    this.favorites,
    this.queue,
    this.updates,
    this._english = false,
  }) : _enabledProviders = enabledProviders {
    if (enabledProviders != null) {
      repository.configureProviders(enabledProviders);
    }
    favorites?.addListener(_favoritesChanged);
    queue?.addListener(_queueChanged);
    updates?.addListener(_changed);
    updates?.sync();
  }
  final CatalogRepository repository;
  // Some providers keep the active query and pagination cursor on the repository.
  // Give each concurrent search its own listing session in the installed app.
  final CatalogRepository Function()? createSearchRepository;
  final _searchRepositories = <CatalogKind, CatalogRepository>{};
  Set<SourceProvider>? _enabledProviders;
  bool _searchGames;
  bool get searchIncludesGames =>
      _searchGames &&
      (_enabledProviders?.any((p) => p.descriptor?.gameCatalog == true) ??
          true);

  CatalogRepository _listingRepository(CatalogKind section) {
    final create = createSearchRepository;
    if ((_section != null && !globalSearch) || create == null) {
      return repository;
    }
    return _searchRepositories.putIfAbsent(section, () {
      final result = create();
      if (_enabledProviders case final enabled?) {
        result.configureProviders(enabled);
      }
      return result;
    });
  }

  bool _english;
  Future<CatalogDictionaries>? _dictionaries;

  void setEnglish(bool value) {
    if (_english == value) return;
    _english = value;
    if (value && !detailsLoading && selected != null) {
      unawaited(_localizeDetails(selected!, _detailsGeneration));
    }
  }

  Future<void> _localizeDetails(CatalogTitle detail, int generation) async {
    bool current() =>
        !_disposed && _english && generation == _detailsGeneration;
    if (!current()) return;
    try {
      final dictionaries = await (_dictionaries ??= CatalogDictionaries.load());
      if (!current()) return;
      detail = detail.copyWith(
        englishGenres: dictionaries.translateLabels(
          detail.genres,
          detail.kind == CatalogKind.games
              ? dictionaries.gameGenres
              : dictionaries.genres,
        ),
        englishCountry: dictionaries.translateLabels(
          detail.country,
          dictionaries.countries,
        ),
      );
      selected = detail;
      _changed();
    } catch (_) {
      _dictionaries = null;
    }
    if (!current() || detail.synopsis(true).isNotEmpty) return;
    try {
      final synopsis = await repository.englishSynopsis(detail);
      if (current() && synopsis != null) {
        selected = detail.copyWith(englishDescription: synopsis);
        _changed();
      }
    } catch (_) {
      // A missing translation must not turn the existing card into an error.
    }
  }

  final FavoritesController? favorites;
  final QueueController? queue;
  final TrackerUpdates? updates;
  bool favoritesOnly = false, queueOnly = false;
  bool get localCollectionOnly => favoritesOnly || queueOnly;
  FavoritesController? get _collection => queueOnly ? queue : favorites;
  CatalogKind? _section;
  CatalogKind get kind => _section ?? CatalogKind.movies;
  CatalogKind? get typeFilter =>
      _section == CatalogKind.games ? null : _section;

  Future<void> toggleType(CatalogKind type, {String? search}) => browse(
    kind: type,
    allTypes: type == _section,
    search: kind == CatalogKind.games || type == CatalogKind.games
        ? ''
        : search,
  );

  // A full inspection supersedes the initial catalogue hint, even when it
  // finds a good copy. Do not retain source rows, URLs or incomplete warnings.
  final _warnings = <(CatalogKind, String), WarningKind?>{};
  WarningKind? warningFor(CatalogTitle title) {
    if (title.kind == CatalogKind.games) return null;
    final id = (title.kind, title.id);
    if (_warnings.containsKey(id)) return _warnings[id];
    return title.hasOnlyCamReleases ? WarningKind.camera : null;
  }

  void _updateWarning() {
    final title = selected;
    if (title == null ||
        title.kind == CatalogKind.games ||
        detailsLoading ||
        sourcesLoading) {
      return;
    }
    final id = (title.kind, title.id);
    _warnings.remove(id);
    _warnings[id] = lowLabel(
      sources,
      title,
      complete: !moreSources && sourcesError == null && detailsError == null,
    );
    if (_warnings.length > 500) _warnings.remove(_warnings.keys.first);
  }

  CatalogFilter _sectionFilter = const CatalogFilter(),
      _searchFilter = const CatalogFilter();
  bool get globalSearch => search.isNotEmpty && !localCollectionOnly;
  CatalogFilter get filter => globalSearch ? _searchFilter : _sectionFilter;
  String search = '';
  List<CatalogTitle> items = [];
  int total = 0;
  final _nextByKind = <CatalogKind, int>{},
      _totalsByKind = <CatalogKind, int>{};
  final _failures = <CatalogKind, Object>{};
  int get listingGeneration => _generation;
  String listingError(bool english) {
    if (_section != null || _failures.isEmpty) {
      return english
          ? 'Could not load catalogue.'
          : 'Не удалось загрузить каталог.';
    }
    final sections = _failures.keys
        .map(
          (section) => switch (section) {
            CatalogKind.movies => english ? 'Movies' : 'Фильмы',
            CatalogKind.series => english ? 'Series' : 'Сериалы',
            CatalogKind.games => english ? 'Games' : 'Игры',
          },
        )
        .join(', ');
    return english
        ? 'Could not load $sections.'
        : 'Не удалось загрузить «$sections».';
  }

  bool loading = true, loadingMore = false, hasMore = false;
  Object? error;
  CatalogTitle? selected;
  List<CatalogSource> sources = [];
  final providerStates = <SourceProvider, ProviderSources>{};
  // Providers and title details run concurrently. Until the latter arrive,
  // keep raw rows in arrival order so an alias or runtime can restore a match.
  final _earlyPages = <(ProviderSources, List<CatalogSource>, int)>[];
  final _sourceIds = <(SourceProvider, String)>{};
  int get sourceTotal =>
      providerStates.values.fold(0, (sum, p) => sum + p.total);
  bool get sourcesLoading => providerStates.values.any((p) => p.loading);
  Object? get sourcesError =>
      providerStates.values.map((s) => s.error).whereType<Object>().firstOrNull;
  bool get moreSources => providerStates.values.any((p) => p.hasMore);
  bool detailsLoading = false;
  Object? detailsError;
  int _generation = 0, _detailsGeneration = 0;
  bool _disposed = false, _refreshListingOnBack = false;
  Future<void> configureProviders(
    Set<SourceProvider> enabled, {
    bool? searchGames,
  }) async {
    _searchGames = searchGames ?? _searchGames;
    _warnings.clear();
    _enabledProviders = enabled;
    for (final session in [repository, ..._searchRepositories.values]) {
      session.configureProviders(enabled);
    }
    updates?.configure(enabled);
    if (!searchIncludesGames &&
        (kind == CatalogKind.games || selected?.kind == CatalogKind.games)) {
      await browse(allTypes: kind == CatalogKind.games);
    } else if (selected case final title?) {
      _refreshListingOnBack = globalSearch;
      await open(title);
    } else if (globalSearch) {
      await browse();
    } else {
      ++_detailsGeneration;
      repository.cancelSources();
      sources = [];
      providerStates.clear();
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _collectionListing() {
    String normalized(String value) => value.toLowerCase().replaceAll('ё', 'е');
    final query = normalized(search);
    items = (_collection?.titles ?? <CatalogTitle>[])
        .where(
          (title) =>
              (_section == null || title.kind == _section) &&
              (title.kind != CatalogKind.games || searchIncludesGames) &&
              filter.includesCountry(title.country) &&
              normalized(
                '${title.name} ${title.englishName ?? ''} ${title.year ?? ''}',
              ).contains(query),
        )
        .toList();
    total = items.length;
    hasMore = false;
    loading = _collection?.loading ?? false;
    loadingMore = false;
    error = null;
  }

  void _favoritesChanged() {
    if (_disposed) return;
    updates?.sync();
    if (favoritesOnly) _collectionListing();
    _changed();
  }

  void _queueChanged() {
    if (_disposed) return;
    updates?.sync();
    if (queueOnly) _collectionListing();
    _changed();
  }

  Future<CatalogPage<CatalogTitle>> _list(
    CatalogKind section,
    int start,
    int generation,
    void Function(List<CatalogTitle>) onPartial,
  ) async {
    final selection = filter, query = search;
    final session = _listingRepository(section);
    while (true) {
      final page = globalSearch
          ? await session.searchPage(
              section,
              search: query,
              filter: selection.providerFilter,
              start: start,
              onPartial: selection.country == CatalogFilter.outsideFourCountries
                  ? (titles) => onPartial(
                      titles
                          .where((t) => selection.includesCountry(t.country))
                          .toList(),
                    )
                  : onPartial,
            )
          : await session.list(
              section,
              search: query,
              filter: selection.providerFilter,
              start: start,
            );
      if (_disposed ||
          generation != _generation ||
          selection.country != CatalogFilter.outsideFourCountries) {
        return page;
      }
      final items = page.items
          .where((t) => selection.includesCountry(t.country))
          .toList();
      final more = page.hasMore && page.next > start;
      if (items.isNotEmpty || !more) {
        return CatalogPage(
          items: items,
          start: start,
          total: more ? page.total : start + items.length,
          nextStart: more ? page.next : null,
        );
      }
      start = page.next;
    }
  }

  Future<void> _loadListing(int generation, {bool retry = false}) async {
    // Keep failed offsets for explicit retry, without blocking healthy sections.
    final sections = _nextByKind.keys
        .where((section) => _failures.containsKey(section) == retry)
        .toList();
    final previous = items;
    final batches = <CatalogKind, List<CatalogTitle>>{};
    final failures = <CatalogKind, Object>{};
    void mergeBatch(CatalogKind section, List<CatalogTitle> titles) {
      batches[section] = titles;
      items = _mergeTitles(previous, [
        for (final section in sections) ?batches[section],
      ]);
    }

    var remaining = sections.length;
    await Future.wait(
      sections.map((section) async {
        final start = _nextByKind[section]!;
        final CatalogPage<CatalogTitle> page;
        try {
          page = await _list(section, start, generation, (titles) {
            if (_disposed || generation != _generation || titles.isEmpty) {
              return;
            }
            mergeBatch(section, titles);
            _changed();
          });
        } catch (e) {
          failures[section] = e;
          if (!_disposed &&
              generation == _generation &&
              batches.containsKey(section)) {
            mergeBatch(section, []);
            _changed();
          }
          return;
        } finally {
          remaining--;
        }
        if (_disposed || generation != _generation) return;
        _totalsByKind[section] = page.total;
        if (page.hasMore && page.next > start) {
          _nextByKind[section] = page.next;
        } else {
          _nextByKind.remove(section);
        }
        total = _totalsByKind.values.fold(0, (sum, n) => sum + n);
        if (page.items.isEmpty && !batches.containsKey(section)) return;
        mergeBatch(section, page.items);
        if (remaining > 0) _changed();
      }),
    );
    if (_disposed || generation != _generation) return;
    for (final section in sections) {
      _failures.remove(section);
    }
    _failures.addAll(failures);
    error = _failures.values.firstOrNull;
    hasMore = _nextByKind.keys.any((kind) => !_failures.containsKey(kind));
  }

  List<CatalogTitle> _mergeTitles(
    List<CatalogTitle> previous,
    List<List<CatalogTitle>> batches,
  ) {
    final seen = previous.map((title) => (title.kind, title.id)).toSet();
    final merged = [...previous];
    // Preserve each provider's ranking and show a mix from the first row.
    for (var i = 0; batches.any((batch) => i < batch.length); i++) {
      for (final batch in batches) {
        if (i < batch.length && seen.add((batch[i].kind, batch[i].id))) {
          merged.add(batch[i]);
        }
      }
    }
    if (_section == null && filter.sort != CatalogSort.popularity) {
      merged.sort((a, b) {
        final order = switch (filter.sort) {
          CatalogSort.rating => (b.rating ?? -1).compareTo(a.rating ?? -1),
          CatalogSort.newest => (b.year ?? 0).compareTo(a.year ?? 0),
          _ =>
            a
                .title(_english)
                .toLowerCase()
                .compareTo(b.title(_english).toLowerCase()),
        };
        if (order != 0) return order;
        final kindOrder = a.kind.index.compareTo(b.kind.index);
        return kindOrder == 0 ? a.id.compareTo(b.id) : kindOrder;
      });
    }
    return merged;
  }

  Future<void> browse({
    CatalogKind? kind,
    bool allTypes = false,
    String? search,
    CatalogFilter? filter,
    bool? favoritesOnly,
    bool? queueOnly,
  }) async {
    _refreshListingOnBack = false;
    final nextKind = allTypes ? null : kind ?? _section;
    final wasGlobal = globalSearch;
    if (nextKind != _section) {
      final current = _sectionFilter;
      if (_section == CatalogKind.games || nextKind == CatalogKind.games) {
        _sectionFilter = const CatalogFilter();
      } else if (current.ended != null) {
        _sectionFilter = CatalogFilter(
          year: current.year,
          yearTo: current.yearTo,
          minRating: current.minRating,
          maxRating: current.maxRating,
          sort: current.sort,
          genre: current.genre,
          country: current.country,
          countryIds: current.countryIds,
          highQualityOnly: current.highQualityOnly,
        );
      }
    }
    _section = nextKind;
    this.search = search?.trim() ?? this.search;
    if (queueOnly == true) {
      this.queueOnly = true;
      this.favoritesOnly = false;
    } else if (favoritesOnly == true) {
      this.favoritesOnly = true;
      this.queueOnly = false;
    } else {
      this.favoritesOnly = favoritesOnly ?? this.favoritesOnly;
      this.queueOnly = queueOnly ?? this.queueOnly;
    }
    if (globalSearch) {
      if (!wasGlobal || filter != null) {
        // Year, rating and sort have the same meaning for films, series and games.
        final common = filter ?? _sectionFilter;
        _searchFilter = CatalogFilter(
          year: common.year,
          yearTo: common.yearTo,
          minRating: common.minRating,
          maxRating: common.maxRating,
          sort: common.sort,
        );
      }
    } else if (filter != null) {
      _sectionFilter = filter;
    }
    selected = null;
    _earlyPages.clear();
    ++_detailsGeneration;
    repository.cancelSources();
    final generation = ++_generation;
    loading = true;
    loadingMore = false;
    error = null;
    items = [];
    total = 0;
    _nextByKind.clear();
    _totalsByKind.clear();
    _failures.clear();
    if (!localCollectionOnly) {
      if (_section case final section?) {
        _nextByKind[section] = 0;
      } else {
        _nextByKind[globalSearch ? CatalogKind.series : CatalogKind.movies] = 0;
        _nextByKind[globalSearch ? CatalogKind.movies : CatalogKind.series] = 0;
        if (globalSearch && searchIncludesGames) {
          _nextByKind[CatalogKind.games] = 0;
        }
      }
    }
    hasMore = false;
    _changed();
    try {
      if (localCollectionOnly) {
        _collectionListing();
        return;
      }
      do {
        await _loadListing(generation);
      } while (!_disposed &&
          generation == _generation &&
          globalSearch &&
          items.isEmpty &&
          hasMore);
    } catch (e) {
      if (!_disposed && generation == _generation) error = e;
    } finally {
      if (!_disposed && generation == _generation) {
        loading = localCollectionOnly ? _collection?.loading ?? false : false;
        _changed();
      }
    }
  }

  void resetFilters() {
    _sectionFilter = _searchFilter = const CatalogFilter();
    _changed();
  }

  Future<void> resetToHome() {
    sources = [];
    providerStates.clear();
    detailsLoading = false;
    detailsError = null;
    return browse(
      allTypes: true,
      search: '',
      filter: const CatalogFilter(),
      favoritesOnly: false,
      queueOnly: false,
    );
  }

  Future<void> retryFailed() =>
      _failures.isEmpty ? browse() : _page(retry: true);

  Future<void> loadMore() => _page(retry: !hasMore && _failures.isNotEmpty);

  Future<void> _page({required bool retry}) async {
    if (_disposed ||
        localCollectionOnly ||
        loading ||
        loadingMore ||
        !(retry ? _failures.isNotEmpty : hasMore)) {
      return;
    }
    final generation = _generation;
    loadingMore = true;
    _changed();
    try {
      await _loadListing(generation, retry: retry);
    } catch (e) {
      if (!_disposed && generation == _generation) error = e;
    } finally {
      if (!_disposed && generation == _generation) {
        loadingMore = false;
        _changed();
      }
    }
  }

  Future<void> open(CatalogTitle title) async {
    final generation = ++_detailsGeneration;
    repository.cancelSources();
    selected = title;
    _earlyPages.clear();
    _sourceIds.clear();
    sources = [];
    providerStates.clear();
    detailsLoading = true;
    detailsError = null;
    for (final provider in repository.providers(title)) {
      providerStates[provider] = ProviderSources()..loading = true;
    }
    _changed();
    await Future.wait([
      (() async {
        try {
          final loaded = await repository.details(title);
          final detail = loaded.copyWith(
            year: loaded.year ?? title.year,
            premiere: loaded.premiere ?? title.premiere,
            runtimeMinutes: loaded.runtimeMinutes ?? title.runtimeMinutes,
            englishName: loaded.englishName ?? title.englishName,
            originalName: loaded.originalName ?? title.originalName,
          );
          if (!_disposed && generation == _detailsGeneration) {
            selected = detail;
            if (_earlyPages.isNotEmpty &&
                (detail.premiere != title.premiere ||
                    detail.year != title.year ||
                    detail.runtimeMinutes != title.runtimeMinutes ||
                    detail.name != title.name ||
                    detail.englishName != title.englishName ||
                    detail.originalName != title.originalName)) {
              sources = [];
              _sourceIds.clear();
              for (final state in providerStates.values) {
                state.items.clear();
                state._excluded = 0;
              }
              for (final (state, fresh, total) in _earlyPages) {
                _addSourcePage(state, fresh, total, detail);
              }
            }
          }
        } catch (e) {
          if (!_disposed && generation == _detailsGeneration) detailsError = e;
        } finally {
          if (!_disposed && generation == _detailsGeneration) {
            _earlyPages.clear();
            detailsLoading = false;
            _updateWarning();
            _changed();
            if (_english && selected != null) {
              unawaited(_localizeDetails(selected!, generation));
            }
          }
        }
      })(),
      for (final provider in providerStates.keys.toList())
        _loadSources(title, provider, generation, 0),
    ]);
  }

  int _addSourcePage(
    ProviderSources state,
    List<CatalogSource> fresh,
    int total,
    CatalogTitle title,
  ) {
    final added = <CatalogSource>[];
    for (final source in fresh) {
      if (!includeCatalogSource(title.kind, source, title: title)) {
        state._excluded++;
      } else if (_sourceIds.add((source.row.provider, source.row.id))) {
        added.add(source);
      }
    }
    state.items.addAll(added);
    if (added.isNotEmpty) sources = [...sources, ...added];
    state.total = math.max(state.items.length, total - state._excluded);
    return added.length;
  }

  Future<void> _loadSources(
    CatalogTitle title,
    SourceProvider provider,
    int generation,
    int start,
  ) async {
    final state = providerStates[provider]!;
    try {
      // Fill past a few entirely excluded pages without holding this request
      // open through an arbitrarily large catalogue. Normal paging can continue.
      for (var scanned = 0; scanned < 3; scanned++) {
        final page = await repository.providerSources(
          title,
          provider,
          start: start,
        );
        if (_disposed || generation != _detailsGeneration) return;
        String key(CatalogSource s) => '${s.row.provider.name}/${s.row.id}';
        final fresh = page.items.where((s) => state._seen.add(key(s))).toList();
        if (detailsLoading) _earlyPages.add((state, fresh, page.total));
        final added = _addSourcePage(
          state,
          fresh,
          page.total,
          selected ?? title,
        );
        state.next = page.next;
        // Track raw IDs too: excluded rows must neither stop pagination nor
        // let a provider repeating the same page keep loading forever.
        state.hasMore =
            page.hasMore &&
            page.next > start &&
            (page.items.isEmpty || fresh.isNotEmpty);
        if (added > 0 || !state.hasMore) break;
        start = state.next;
      }
    } catch (e) {
      if (!_disposed && generation == _detailsGeneration) state.error = e;
    } finally {
      if (!_disposed && generation == _detailsGeneration) {
        state.loading = false;
        _updateWarning();
        _changed();
      }
    }
  }

  Future<void> loadMoreSources([SourceProvider? provider]) async {
    provider ??= providerStates.keys.firstOrNull;
    final state = providerStates[provider];
    if (_disposed ||
        selected == null ||
        provider == null ||
        state == null ||
        state.loading ||
        (!state.hasMore && state.error == null)) {
      return;
    }
    state.loading = true;
    state.error = null;
    _changed();
    await _loadSources(selected!, provider, _detailsGeneration, state.next);
  }

  void back() {
    if (_refreshListingOnBack) {
      unawaited(browse());
      return;
    }
    selected = null;
    _earlyPages.clear();
    ++_detailsGeneration;
    repository.cancelSources();
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    ++_detailsGeneration;
    favorites?.removeListener(_favoritesChanged);
    queue?.removeListener(_queueChanged);
    updates?.removeListener(_changed);
    updates?.dispose();
    for (final session in _searchRepositories.values) {
      session.close();
    }
    repository.close();
    super.dispose();
  }
}
