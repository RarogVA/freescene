import '../widgets/app_icons.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../history/watch_history.dart';
import '../widgets/resume_panel.dart';
import 'provider_filter.dart';
import 'transfer_summary.dart';
import 'catalog_controller.dart';
import 'catalog_models.dart';
import 'catalog_tile.dart';
import 'title_context_menu.dart';
import 'favorite_button.dart';
import 'queue_button.dart';
import 'favorites.dart';
import 'source_seasons.dart' as seasons;
import 'cached_poster.dart';
import '../widgets/catalog_style.dart';
import '../navigation/catalog_section_swipe.dart';
import '../widgets/desktop_controls.dart';
import '../domain/provider_display.dart';
import 'source_metadata.dart';
import 'source_quality_control.dart';
import 'source_results.dart';
import 'watched.dart';
import 'tracker_updates.dart';
import 'truncated_text.dart';
export 'source_format.dart' show catalogBytes, sourceEpisodeDisplay;
import '../widgets/source_action_overlay.dart';

String catalogError(Object error, bool english) => error is ProviderError
    ? error.label(english)
    : english
    ? 'Could not complete the request. Retry.'
    : 'Не удалось выполнить запрос. Повторите попытку.';

// Dispose the stored scroll position on a new search, refresh, or Home.
// The bucket survives opening and closing a title within the same listing.
class _ListingSession extends StatefulWidget {
  const _ListingSession({required this.generation, required this.child});
  final int generation;
  final Widget child;

  @override
  State<_ListingSession> createState() => _ListingSessionState();
}

class _ListingSessionState extends State<_ListingSession> {
  var bucket = PageStorageBucket();

  @override
  void didUpdateWidget(_ListingSession oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.generation != oldWidget.generation) bucket = PageStorageBucket();
  }

  @override
  Widget build(BuildContext context) =>
      PageStorage(bucket: bucket, child: widget.child);
}

class CatalogPageView extends StatelessWidget {
  const CatalogPageView({
    required this.controller,
    required this.english,
    this.history,
    this.onResume,
    this.kinds = CatalogKind.values,
    this.onKindChanged,
    this.searchControls,
    this.onUseSource,
    this.onToggleFavorites,
    this.onToggleQueue,
    this.onTrailer,
    super.key,
  });
  final CatalogController controller;
  final bool english;
  final WatchHistoryController? history;
  final Future<void> Function(WatchEntry)? onResume;
  final List<CatalogKind> kinds;
  final ValueChanged<CatalogKind>? onKindChanged;
  final Widget Function(Widget refresh)? searchControls;
  final Future<void> Function(CatalogSource, bool watch)? onUseSource;
  final VoidCallback? onToggleFavorites;
  final VoidCallback? onToggleQueue;
  final Future<void> Function(CatalogTitle)? onTrailer;
  String tr(String ru, String en) => english ? en : ru;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([controller, history]),
    builder: (context, _) => _ListingSession(
      generation: controller.listingGeneration,
      child: controller.selected == null
          ? _listing(context)
          : _details(context, controller.selected!),
    ),
  );
  Widget _error(Object error, VoidCallback retry) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        Expanded(child: Text(catalogError(error, english))),
        TextButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: Text(tr('Повторить', 'Retry')),
        ),
      ],
    ),
  );
  String _emptyListingMessage() {
    if (!controller.localCollectionOnly) {
      return tr('Ничего не найдено', 'No results');
    }
    if (controller.search.isEmpty && controller.kind == CatalogKind.games) {
      return controller.queueOnly
          ? tr(
              'В очередь можно добавлять только фильмы и сериалы',
              'Games cannot be added to the queue',
            )
          : tr(
              'В избранное можно добавлять только фильмы и сериалы',
              'Games cannot be added to favorites',
            );
    }
    if (controller.search.isNotEmpty) {
      return controller.queueOnly
          ? tr(
              'В очереди ничего не найдено',
              'No queued titles match your search',
            )
          : tr(
              'В избранном ничего не найдено',
              'No favorites match your search',
            );
    }
    return controller.queueOnly
        ? tr(
            'Здесь появятся фильмы и сериалы, добавленные в очередь',
            'Films and series you add to the queue will appear here',
          )
        : tr(
            'Здесь появятся отмеченные сердечком фильмы и сериалы',
            'Films and series you mark with a heart will appear here',
          );
  }

  Widget _detailsToolbar(Widget search) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
    child: Row(
      key: const ValueKey('catalog-details-toolbar'),
      children: [
        SizedBox(
          width: 132,
          child: Align(
            alignment: Alignment.centerLeft,
            child: DesktopActionButton(
              key: const ValueKey('catalog-back'),
              icon: Icons.arrow_back_rounded,
              label: tr('Назад', 'Back'),
              onPressed: controller.back,
            ),
          ),
        ),
        if (controller.selected case final title?
            when FavoritesController.eligible(title))
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _titleActions(title),
            ),
          ),
        if (controller.selected?.kind == CatalogKind.games)
          Expanded(flex: 4, child: search),
      ],
    ),
  );

  Widget _titleActions(CatalogTitle title) => Padding(
    padding: EdgeInsets.zero,
    child: Wrap(
      key: const ValueKey('catalog-title-actions'),
      spacing: 16,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (controller.favorites case final favorites?
            when FavoritesController.eligible(title))
          FavoriteButton(
            key: ValueKey('favorite-detail-${title.kind.name}-${title.id}'),
            title: title,
            favorites: favorites,
            english: english,
          ),
        if (controller.queue case final queue?
            when FavoritesController.eligible(title))
          QueueButton(
            key: ValueKey('queue-detail-${title.kind.name}-${title.id}'),
            title: title,
            queue: queue,
            english: english,
          ),
      ],
    ),
  );

  void _toggleFavorites() {
    if (onToggleFavorites case final callback?) {
      callback();
    } else {
      unawaited(
        controller.browse(
          favoritesOnly: !controller.favoritesOnly,
          queueOnly: false,
        ),
      );
    }
  }

  void _toggleQueue() {
    if (onToggleQueue case final callback?) {
      callback();
    } else {
      unawaited(
        controller.browse(
          favoritesOnly: false,
          queueOnly: !controller.queueOnly,
        ),
      );
    }
  }

  Widget _collectionButton({required bool queue}) {
    final selected = queue ? controller.queueOnly : controller.favoritesOnly;
    return DesktopActionButton(
      key: ValueKey(queue ? 'catalog-queue' : 'catalog-favorites'),
      icon: queue ? Icons.playlist_play_rounded : Icons.favorite_border_rounded,
      label: queue ? tr('Очередь', 'Queue') : tr('Избранное', 'Favorites'),
      selected: selected,
      onPressed: queue ? _toggleQueue : _toggleFavorites,
    );
  }

  Widget _listingToolbar(BuildContext context) {
    final collection = controller.queueOnly
        ? controller.queue
        : controller.favorites;
    final refresh = DesktopSearchAction(
      key: const ValueKey('catalog-refresh'),
      icon: Icons.refresh_rounded,
      label: tr('Обновить', 'Refresh'),
      onPressed: () => controller.localCollectionOnly
          ? collection?.restore()
          : controller.browse(),
    );
    final games = controller.kind == CatalogKind.games;
    final colors = Theme.of(context).colorScheme;
    final label = games
        ? tr('Игры', 'Games')
        : controller.favoritesOnly
        ? tr('Избранное', 'Favorites')
        : controller.queueOnly
        ? tr('Очередь', 'Queue')
        : controller.search.isNotEmpty
        ? tr('Результаты', 'Results')
        : controller.typeFilter == CatalogKind.movies
        ? tr('Фильмы', 'Films')
        : controller.typeFilter == CatalogKind.series
        ? tr('Сериалы', 'Series')
        : tr('Каталог', 'Catalogue');
    final search = searchControls?.call(refresh) ?? refresh;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final narrow =
              bounds.maxWidth < 990 ||
              MediaQuery.textScalerOf(context).scale(14) > 18;
          final heading = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Play',
                    fontWeight: FontWeight.w700,
                    fontSize: 26,
                  ),
                ),
                const SizedBox(width: 11),
                Text(
                  '${controller.total}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
          final stacked = bounds.maxWidth < 440;
          final maxActionWidth = stacked
              ? (bounds.maxWidth - 8) / 2
              : ((bounds.maxWidth - (bounds.maxWidth > 585 ? 425 : 265)) / 2)
                    .clamp(44.0, 170.0);
          final collections = [
            for (final queue in [false, true]) ...[
              if (queue) const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxActionWidth),
                child: _collectionButton(queue: queue),
              ),
            ],
          ];
          if (stacked && !games) {
            return Column(
              key: const ValueKey('catalog-listing-toolbar'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: collections),
                const SizedBox(height: 8),
                search,
              ],
            );
          }
          return SizedBox(
            key: const ValueKey('catalog-listing-toolbar'),
            height: 48,
            child: Row(
              children: [
                if (bounds.maxWidth > 585) ...[
                  SizedBox(width: narrow ? 116 : 163, child: heading),
                  const SizedBox(width: 12),
                ],
                if (!games) ...collections,
                const SizedBox(width: 16),
                Expanded(child: search),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _titleMenu(BuildContext context, CatalogTitle title) async {
    final favorites = controller.favorites, queue = controller.queue;
    final watched = WatchedScope.of(context);
    final eligible = FavoritesController.eligible(title);
    final result = await showDialog<String>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => TitleContextMenu(
        title: title,
        english: english,
        favorite: eligible ? favorites?.contains(title) : null,
        queued: eligible ? queue?.contains(title) : null,
        manuallyWatched: watched?.manuallyWatched(title) ?? false,
        watched: eligible ? watched?.titleWatched(title) : null,
        favoriteEnabled:
            favorites != null &&
            favorites.ready &&
            !favorites.loading &&
            !favorites.saving,
        queueEnabled:
            queue != null && queue.ready && !queue.loading && !queue.saving,
      ),
    );
    if (!context.mounted) return;
    try {
      switch (result) {
        case 'watch':
          await controller.open(title);
        case 'favorite':
          await favorites!.toggle(title);
        case 'queue':
          await queue!.toggle(title);
        case 'unwatch':
          await watched!.removeTitleMark(title);
        case 'watched':
          await watched!.markTitle(title);
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(catalogError(error, english))));
      }
    }
  }

  Widget _resumePanel(BuildContext context, WatchEntry entry) {
    final title = entry.resolveTitle(
      controller.items
          .followedBy(controller.favorites?.titles ?? const [])
          .followedBy(controller.queue?.titles ?? const []),
      repository: controller.repository,
    );
    return ResumePanel(
      entry: entry,
      title: title,
      english: english,
      onOpen: title == null ? null : () => controller.open(title),
      onResume: onResume == null ? null : () => onResume!(entry),
      onDismiss: () {
        history!.dismissResume();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              persist: false,
              content: Text(
                tr('Блок «Продолжить» скрыт', 'Continue watching hidden'),
              ),
              action: SnackBarAction(
                label: tr('Вернуть', 'Undo'),
                onPressed: history!.restoreResume,
              ),
            ),
          );
      },
    );
  }

  Widget _listing(BuildContext context) {
    final entry =
        controller.localCollectionOnly ||
            controller.search.isNotEmpty ||
            controller.kind == CatalogKind.games ||
            (controller.typeFilter != null &&
                history?.resumeEntry?.data['catalogKind'] !=
                    controller.typeFilter?.name) ||
            controller.filter.active
        ? null
        : history?.resumeEntry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _listingToolbar(context),
        if (entry == null && controller.loading && controller.items.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: CatalogSectionSwipe(
              key: const ValueKey('catalog-section-swipe'),
              value: controller.kind == CatalogKind.games
                  ? CatalogKind.games
                  : controller.typeFilter,
              kinds: kinds,
              onChanged: controller.search.isEmpty ? onKindChanged : null,
              child: _AutoPagedCatalogue(
                controller: controller,
                key: PageStorageKey(controller.listingGeneration),
                slivers: [
                  if (entry != null)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 10),
                      sliver: SliverToBoxAdapter(
                        child: _resumePanel(context, entry),
                      ),
                    ),
                  if (controller.localCollectionOnly &&
                      (controller.queueOnly
                                  ? controller.queue
                                  : controller.favorites)
                              ?.error !=
                          null)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr(
                                  controller.queueOnly
                                      ? 'Не удалось прочитать очередь. Повторите попытку.'
                                      : 'Не удалось прочитать избранное. Повторите попытку.',
                                  controller.queueOnly
                                      ? 'Could not read the queue. Try again.'
                                      : 'Could not read favorites. Try again.',
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed:
                                  (controller.queueOnly
                                          ? controller.queue
                                          : controller.favorites)
                                      ?.restore,
                              child: Text(tr('Повторить', 'Retry')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (controller.error != null)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      sliver: SliverToBoxAdapter(
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(controller.listingError(english)),
                            ),
                            TextButton.icon(
                              onPressed: controller.loadingMore
                                  ? null
                                  : controller.retryFailed,
                              icon: const Icon(Icons.refresh),
                              label: Text(tr('Повторить', 'Retry')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (!controller.loading &&
                      controller.items.isEmpty &&
                      controller.error == null &&
                      (!controller.localCollectionOnly ||
                          (controller.queueOnly
                                      ? controller.queue
                                      : controller.favorites)
                                  ?.error ==
                              null))
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: Text(_emptyListingMessage())),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 220,
                            mainAxisExtent: 298,
                            crossAxisSpacing: 20,
                            mainAxisSpacing: 20,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (_, index) {
                          final item = controller.items[index];
                          return CatalogTile(
                            key: searchTileKey(item),
                            onTap: () => controller.open(item),
                            onContextMenu: () => _titleMenu(context, item),
                            child: PosterCardContent(
                              title: item,
                              warning: controller.warningFor(item),
                              updateLabel: controller.localCollectionOnly
                                  ? controller.updates?.label(item, english)
                                  : null,
                              english: english,
                              favorite:
                                  controller.favorites?.contains(item) ?? false,
                              queued: controller.queue?.contains(item) ?? false,
                            ),
                          );
                        },
                        childCount: controller.items.length,
                        findChildIndexCallback: searchTileIndex(
                          controller.items,
                        ),
                      ),
                    ),
                  ),
                  if (controller.loading || controller.loadingMore)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _details(BuildContext context, CatalogTitle title) {
    final visibleProviderStates = [
      for (final entry in controller.providerStates.entries)
        if (!providerIsHidden(entry.key)) entry,
    ];
    final entry = history?.resumeFor(title);
    return SourceTable(
      resume: entry,
      toolbarBuilder: _detailsToolbar,
      updates: controller.updates,
      title: title,
      key: ValueKey('${title.kind}-${title.id}'),
      sources: controller.sources,
      providers: controller.providerStates.keys.toList(),
      english: english,
      game: title.kind == CatalogKind.games,
      series: title.kind == CatalogKind.series,
      onUseSource: onUseSource,
      introductionBuilder: (filter, filtered) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 10),
        child: title.kind == CatalogKind.games
            ? _titleDescription(context, title)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CatalogIntro(
                    key: const ValueKey('desktop-detail-card'),
                    title: title,
                    english: english,
                    entry: entry,
                    onResume: entry == null || onResume == null
                        ? null
                        : () => onResume!(entry),
                    onTrailer: title.trailer == null || onTrailer == null
                        ? null
                        : () => onTrailer!(title),
                    onProviders: visibleProviderStates.isEmpty ? null : filter,
                    filtered: filtered,
                    qualityBadge: qualityBadge(
                      controller.warningFor(title),
                      english,
                    ),
                  ),
                  if (controller.detailsLoading)
                    const LinearProgressIndicator(),
                  if (controller.detailsError != null)
                    _error(
                      controller.detailsError!,
                      () => controller.open(title),
                    ),
                ],
              ),
      ),
      footerBuilder: (hidden) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visibleProviderStates.isEmpty)
            Text(
              tr(
                'Включите провайдеров в настройках, чтобы искать источники.',
                'Enable providers in Settings to search for sources.',
              ),
            ),
          for (final entry in visibleProviderStates)
            if (!hidden.contains(entry.key))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${providerDisplayLabel(entry.key)} · ${tr('Показано', 'Loaded')}: ${entry.value.items.length} / ${entry.value.total}',
                    ),
                    if (entry.value.loading) const LinearProgressIndicator(),
                    if (entry.value.error != null)
                      _error(
                        entry.value.error!,
                        () => controller.loadMoreSources(entry.key),
                      ),
                    if (!entry.value.loading &&
                        entry.value.error == null &&
                        entry.value.items.isEmpty)
                      Text(tr('Ничего не найдено', 'No sources found')),
                    if (entry.value.hasMore &&
                        !entry.value.loading &&
                        entry.value.error == null)
                      DesktopActionButton(
                        icon: Icons.expand_more_rounded,
                        label:
                            '${tr('Ещё', 'More')} ${providerDisplayLabel(entry.key)}',
                        onPressed: () => controller.loadMoreSources(entry.key),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _titleDescription(
    BuildContext context,
    CatalogTitle title,
  ) => Container(
    key: const ValueKey('desktop-detail-card'),
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Theme.of(context).colorScheme.surfaceContainerHigh,
          Theme.of(context).colorScheme.surfaceContainerLow,
        ],
      ),
      border: Border.all(
        color: Theme.of(context).colorScheme.outlineVariant
            .withValues(alpha: .5),
      ),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final description = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.kind == CatalogKind.series
                  ? tr('СЕРИАЛ', 'SERIES')
                  : title.kind == CatalogKind.games
                  ? tr('ИГРА', 'GAME')
                  : tr('ФИЛЬМ', 'FILM'),
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 2,
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title.title(english),
              style: const TextStyle(
                fontSize: 30,
                height: 1.15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              [
                if (title.year != null) '${title.year}',
                if (title.rating != null)
                  '★ ${title.rating!.toStringAsFixed(1)}',
                ?title.genreLabel(english),
              ].join('   ·   '),
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
            if (title.countryLabel(english) case final country?) Text(country),
            const SizedBox(height: 16),
            if (controller.detailsLoading) const LinearProgressIndicator(),
            if (controller.detailsError != null)
              _error(controller.detailsError!, () => controller.open(title)),
            if (title.synopsis(english).isNotEmpty)
              SelectableText(_plainText(title.synopsis(english)))
            else if (!controller.detailsLoading &&
                controller.detailsError == null)
              Text(
                tr('Описание отсутствует', 'No English description available'),
              ),

            if (title.kind == CatalogKind.games)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  tr(
                    'В каталоге показаны игры с раздачами для macOS. Совместимость с Apple Silicon проверяйте в описании раздачи.',
                    'These games have macOS sources. Check the release notes for Apple Silicon compatibility.',
                  ),
                ),
              ),
          ],
        );
        final poster = SizedBox(
          width: 136,
          height: 204,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: CatalogPoster(title: title),
          ),
        );
        return constraints.maxWidth < 600
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [poster, const SizedBox(height: 20), description],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  poster,
                  const SizedBox(width: 24),
                  Expanded(child: description),
                ],
              );
      },
    ),
  );
}

/// Checks remaining scroll extent after layout as well as user scrolls. This
/// also fills a large viewport and retries only after an explicit error retry.
class _AutoPagedCatalogue extends StatefulWidget {
  const _AutoPagedCatalogue({
    required this.controller,
    required this.slivers,
    super.key,
  });
  final CatalogController controller;
  final List<Widget> slivers;
  @override
  State<_AutoPagedCatalogue> createState() => _AutoPagedCatalogueState();
}

class _AutoPagedCatalogueState extends State<_AutoPagedCatalogue> {
  final scroll = ScrollController();
  bool scheduled = false;
  @override
  void initState() {
    super.initState();
    scroll.addListener(_check);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _check() {
    final c = widget.controller;
    if (mounted &&
        scroll.hasClients &&
        scroll.position.hasContentDimensions &&
        c.selected == null &&
        !c.loading &&
        !c.loadingMore &&
        c.hasMore &&
        scroll.position.extentAfter < 600) {
      unawaited(c.loadMore());
    }
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _schedule();
          return false;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            _schedule();
            return CustomScrollView(
              controller: scroll,
              slivers: widget.slivers,
            );
          },
        ),
      );
  void _schedule() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (mounted) _check();
    });
  }
}

String _plainText(String value) => value
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .trim();

class CatalogPoster extends StatelessWidget {
  const CatalogPoster({required this.title, super.key});
  final CatalogTitle title;
  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Center(
        child: Icon(
          title.kind == CatalogKind.games
              ? Icons.sports_esports_outlined
              : Icons.local_movies_outlined,
          size: 48,
        ),
      ),
    );
    return title.poster == null
        ? placeholder
        : CachedPoster(
            uri: title.poster!,
            fallback: title.posterFallback,
            placeholder: placeholder,
          );
  }
}

class SourceTable extends StatefulWidget {
  const SourceTable({
    required this.sources,
    required this.english,
    required this.game,
    required this.series,
    this.providers,
    this.title,
    this.onUseSource,
    this.introductionBuilder,
    this.resume,
    this.updates,
    this.toolbarBuilder,
    this.footerBuilder,
    super.key,
  });
  final Widget Function(VoidCallback showProviders, bool filtered)?
  introductionBuilder;
  final Widget Function(Set<SourceProvider> hidden)? footerBuilder;
  final WatchEntry? resume;
  final TrackerUpdates? updates;
  final Widget Function(Widget search)? toolbarBuilder;
  final CatalogTitle? title;
  final List<CatalogSource> sources;
  final List<SourceProvider>? providers;
  final bool english, game, series;
  final Future<void> Function(CatalogSource, bool)? onUseSource;
  @override
  State<SourceTable> createState() => _SourceTableState();
}

class _SourceTableState extends State<SourceTable> {
  final sourceSearch = TextEditingController();
  final expanded = <String>{};
  int? season, episode;
  final hiddenProviders = <SourceProvider>{};
  Future<void> filterProviders() async {
    final result = await chooseProviders(
      context,
      providers,
      hiddenProviders,
      english: widget.english,
    );
    if (!mounted || result == null) return;
    setState(() {
      hiddenProviders
        ..clear()
        ..addAll(result.intersection(providers));
      if (hiddenProviders.length == providers.length) hiddenProviders.clear();
    });
  }

  Set<SourceProvider> get providers => visibleProviders(
    widget.providers ?? widget.sources.map((source) => source.row.provider),
  ).toSet();
  @override
  void didUpdateWidget(SourceTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.title?.id != oldWidget.title?.id ||
        widget.title?.kind != oldWidget.title?.kind) {
      expanded.clear();
    }
    hiddenProviders.retainAll(providers);
    if (hiddenProviders.length == providers.length) hiddenProviders.clear();
    if (season != null &&
        !seasons.availableSourceSeasons(widget.sources).contains(season)) {
      season = null;
      episode = null;
    }
    if (episode != null &&
        !seasons
            .availableSourceEpisodes(widget.sources, season: season)
            .contains(episode)) {
      episode = null;
    }
  }

  @override
  void dispose() {
    sourceSearch.dispose();
    super.dispose();
  }

  String? busy;
  bool? busyWatch;
  final failures = <String, String>{};
  String tr(String ru, String en) => widget.english ? en : ru;
  Future<void> _use(CatalogSource source, bool watch) async {
    if (busy != null || widget.onUseSource == null) return;
    final key = '${source.row.provider.name}/${source.row.id}';
    setState(() {
      busy = key;
      busyWatch = watch;
      failures.remove(key);
    });
    try {
      await widget.onUseSource!(source, watch);
    } catch (e) {
      if (mounted) {
        setState(() {
          failures[key] = catalogError(e, widget.english);
          if (alternativeSourcesKey(source) case final group?) {
            expanded.add(group);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(catalogError(e, widget.english))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = null;
          busyWatch = null;
        });
      }
    }
  }

  Widget _updateButton(CatalogSource source, String label, String tooltip) {
    final key = '${source.row.provider.name}/${source.row.id}';
    final loading = busy == key && busyWatch == true;
    final button = FilledButton(
      key: ValueKey('source-update-$key'),
      onPressed: busy == null ? () => _use(source, true) : null,
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xff703b1b),
        foregroundColor: const Color(0xffffc18a),
        disabledBackgroundColor: const Color(0x44703b1b),
        disabledForegroundColor: const Color(0x88ffc18a),
        minimumSize: const Size(0, 38),
        maximumSize: const Size(double.infinity, 38),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const StadiumBorder(),
        side: const BorderSide(color: Color(0x80ffc18a)),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
      ),
      child: loading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(AppIcons.trackerUpdate, size: 16),
                const SizedBox(width: 6),
                Text(label),
              ],
            ),
    );
    return Tooltip(message: tooltip, child: button);
  }

  Widget _gameActions(CatalogSource source) {
    final key = '${source.row.provider.name}/${source.row.id}';
    final enabled =
        busy == null &&
        source.row.canDownload &&
        (source.uri != null || source.topic != null) &&
        widget.onUseSource != null;
    return Align(
      alignment: Alignment.centerLeft,
      child: DesktopActionButton(
        key: ValueKey('source-download-$key'),
        label: tr('Скачать для macOS', 'Download for macOS'),
        size: 40,
        onPressed: enabled ? () => _use(source, false) : null,
        icon: AppIcons.download,
        glyph: busy == key
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sources = sourceResults(
      widget.sources,
      title: widget.title,
      updates: widget.updates,
      series: widget.series,
      season: widget.series ? season : null,
      episode: widget.series ? episode : null,
      hiddenProviders: hiddenProviders,
      query: sourceSearch.text,
      expanded: expanded,
    );
    final scroll = _buildSourceScroll(context, sources);
    if (widget.toolbarBuilder case final toolbar?) {
      return Column(
        children: [
          toolbar(_searchField()),
          Expanded(child: scroll),
        ],
      );
    }
    return scroll;
  }

  Widget _searchField({double width = 480, bool inline = false}) =>
      DesktopSearchField(
        key: const ValueKey('source-search-pill'),
        expandedWidth: width,
        alignment: inline
            ? AlignmentDirectional.centerStart
            : AlignmentDirectional.centerEnd,
        shrinkWrap: inline,
        fieldKey: const ValueKey('source-search'),
        clearKey: const ValueKey('source-search-clear'),
        controller: sourceSearch,
        label: tr('Поиск по найденному', 'Search these sources'),
        clearLabel: tr('Очистить поиск по источникам', 'Clear source search'),
        onChanged: (_) => setState(() {}),
      );

  Widget _buildSourceScroll(
    BuildContext context,
    SourceResults sources,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final inset = widget.introductionBuilder == null ? 0.0 : 24.0;
      final width = constraints.maxWidth - inset * 2;
      final filters = <({double? width, Widget child})>[
        if (widget.series)
          (
            width: 190,
            child: DesktopPicker(
              icon: Icons.video_library_outlined,
              child: DropdownButton<int>(
                key: const ValueKey('source-season'),
                value: season,
                isExpanded: true,
                hint: Text(
                  tr('Любой сезон', 'Any season'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(tr('Любой сезон', 'Any season')),
                  ),
                  for (final value in seasons.availableSourceSeasons(
                    widget.sources,
                  ))
                    DropdownMenuItem(
                      value: value,
                      child: Text(
                        value == 0
                            ? tr('Спецвыпуски', 'Specials')
                            : '${tr('Сезон', 'Season')} $value',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  season = value;
                  episode = null;
                }),
              ),
            ),
          ),
        if (widget.series)
          (
            width: 190,
            child: DesktopPicker(
              icon: Icons.playlist_play_rounded,
              child: DropdownButton<int>(
                key: const ValueKey('source-episode'),
                value: episode,
                isExpanded: true,
                hint: Text(tr('Любая серия', 'Any episode')),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(tr('Любая серия', 'Any episode')),
                  ),
                  for (final value in seasons.availableSourceEpisodes(
                    widget.sources,
                    season: season,
                  ))
                    DropdownMenuItem(
                      value: value,
                      child: Text(
                        '${tr('Серия', 'Episode')} $value',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => episode = value),
              ),
            ),
          ),
      ];
      final background = Theme.of(context).scaffoldBackgroundColor;
      final tableColor = Theme.of(context).colorScheme.surfaceContainer;
      final unique = sources.uniqueCount == sources.matchedCount
          ? ''
          : ' · ${tr('Уникальных', 'Unique')}: ${sources.uniqueCount}';
      final integrated = widget.introductionBuilder != null && !widget.game;
      final pickers = Wrap(
        key: const ValueKey('source-primary-filters'),
        spacing: 10,
        runSpacing: 8,
        children: [
          for (final filter in filters)
            SizedBox(
              width: filter.width?.clamp(0, ((width - 10) / 2).clamp(120, 176)),
              height: 44,
              child: filter.child,
            ),
        ],
      );
      final colors = Theme.of(context).colorScheme;
      final header = integrated
          ? ColoredBox(
              key: const ValueKey('source-filters'),
              color: background,
              child: Padding(
                padding: const EdgeInsets.only(top: 9, bottom: 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  tr('Варианты просмотра', 'Viewing options'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Play',
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Tooltip(
                                message:
                                    '${sources.matchedCount} / ${widget.sources.length}$unique',
                                child: Text(
                                  '${sources.matchedCount}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.series && width >= 980) pickers,
                        const SizedBox(width: 10),
                        _searchField(
                          width: (width * .34).clamp(125, 290),
                          inline: true,
                        ),
                      ],
                    ),
                    if (widget.series && width < 980) ...[
                      const SizedBox(height: 8),
                      pickers,
                    ],
                  ],
                ),
              ),
            )
          : ColoredBox(
              color: background,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    key: const ValueKey('source-filters'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.toolbarBuilder == null)
                        _searchField(width: width.clamp(44, 360), inline: true),
                      if (providers.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          key: const ValueKey('source-providers'),
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final provider in providers)
                              SizedBox(
                                height: 40,
                                child: FilterChip(
                                  showCheckmark: false,
                                  selectedColor: Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  labelStyle: TextStyle(
                                    color: !hiddenProviders.contains(provider)
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                  ),
                                  shape: const StadiumBorder(),
                                  key: ValueKey(
                                    'source-provider-${provider.name}',
                                  ),
                                  label: Text(providerDisplayLabel(provider)),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  labelPadding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  selected: !hiddenProviders.contains(provider),
                                  tooltip: hiddenProviders.contains(provider)
                                      ? '${tr('Показать', 'Show')} ${providerDisplayLabel(provider)}'
                                      : '${tr('Скрыть', 'Hide')} ${providerDisplayLabel(provider)}',
                                  onSelected: (selected) => setState(() {
                                    if (selected) {
                                      hiddenProviders.remove(provider);
                                    } else {
                                      hiddenProviders.add(provider);
                                    }
                                  }),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 24,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${tr('Найдено', 'Results')}: ${sources.matchedCount} / ${widget.sources.length}$unique',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (widget.series) pickers,
                  const SizedBox(height: 12),
                ],
              ),
            );
      Widget sourceRow(CatalogSource source) {
        final key = '${source.row.provider.name}/${source.row.id}';
        final watched = WatchedScope.of(context);
        final title = widget.title;
        final row = source.row;
        final active = widget.resume?.matchesSource(source) == true;
        final caption = widget.game
            ? row.title
            : sourceCaption(source, widget.english);
        final quality = sourceQuality(source);
        final usable =
            widget.onUseSource != null &&
            (source.uri != null || source.topic != null);
        final canPlay = usable && source.canWatch;
        final canDownload = usable && row.canDownload;
        final game = widget.game;
        final detailsLine = game
            ? ''
            : sourceDetails(
                source,
                title,
                widget.english,
                series: widget.series,
              );
        Widget details(bool revealed) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: caption == row.title ? '' : row.title,
              waitDuration: const Duration(milliseconds: 600),
              preferBelow: false,
              verticalOffset: 32,
              child: TruncatedText(
                caption,
                key: ValueKey('source-name-$key'),
                style: const TextStyle(
                  fontFamily: 'Play',
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (!widget.game) ...[
              const SizedBox(height: 5),
              Row(
                children: [
                  Flexible(
                    child: TruncatedText(
                      detailsLine,
                      style: TextStyle(
                        fontFamily: 'Play',
                        fontSize: 14,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (revealed && quality.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: width < 400 ? 55 : 90,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '  ·  $quality',
                          key: ValueKey('source-info-quality-$key'),
                          style: TextStyle(
                            fontFamily: 'Play',
                            fontSize: 14,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (active)
              Text(
                tr('Вы смотрели', 'Previously watched'),
                style: TextStyle(color: colors.primary, fontSize: 13),
              ),
            if (source.restriction != null || failures.containsKey(key))
              Text(
                source.restriction != null
                    ? ProviderFailure(
                        row.provider,
                        source.restriction!,
                      ).label(widget.english)
                    : failures[key]!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.error),
              ),
          ],
        );
        final updates = widget.updates;
        final updateTitle = widget.title;
        final pending = updateTitle == null || updates == null
            ? const <String>{}
            : updates.pendingEvents(updateTitle, source);
        final updateLabel = pending.isEmpty
            ? null
            : updates!.compactLabel(pending, widget.english);
        final updateTooltip = pending.isEmpty
            ? null
            : updates!.actionTooltip(pending, widget.english);
        final isNew = pending.isNotEmpty;
        final narrow = isNew ? width < 780 : row.isTorrent && width < 620;
        final transfer = FittedBox(
          fit: BoxFit.scaleDown,
          child: TransferSummary(row, english: widget.english),
        );
        final buttons = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (updateLabel != null &&
                source.canWatch &&
                widget.onUseSource != null &&
                (source.uri != null || source.topic != null)) ...[
              _updateButton(source, updateLabel, updateTooltip!),
              const SizedBox(width: 8),
            ],
            GestureDetector(
              // A disabled Watched button must not fall through to the row.
              excludeFromSemantics: true,
              onTap: title == null || watched == null ? () {} : null,
              child: DesktopActionButton(
                key: ValueKey('source-watched-$key'),
                size: 40,
                revealLabel: false,
                label: tr('Просмотрено', 'Watched'),
                selected:
                    title != null &&
                    watched?.sourceWatched(title, source) == true,
                icon: Icons.visibility_outlined,
                onPressed: title == null || watched == null
                    ? null
                    : () async {
                        try {
                          await watched.toggle(title, source);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr(
                                    'Не удалось сохранить отметку',
                                    'Could not save watched status',
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      },
              ),
            ),
          ],
        );
        Widget card(bool revealed) => Container(
          key: ValueKey('source-${row.provider.name}-${row.id}'),
          padding: EdgeInsets.symmetric(
            horizontal: width < 640 ? 12 : 18,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: isNew
                ? Color.alphaBlend(const Color(0x22703b1b), tableColor)
                : (active || revealed)
                ? Color.alphaBlend(
                    colors.primary.withValues(alpha: .07),
                    tableColor,
                  )
                : tableColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isNew
                  ? const Color(0x99ffc18a)
                  : (active || revealed)
                  ? colors.primary.withValues(alpha: .55)
                  : colors.outlineVariant.withValues(alpha: .6),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (!game) ...[
                    SourceQualityControl(
                      key: ValueKey('source-quality-$key'),
                      quality: quality,
                      english: widget.english,
                      revealed: revealed,
                      onPlay: canPlay ? () => _use(source, true) : null,
                      onDownload: canDownload
                          ? () => _use(source, false)
                          : null,
                      disabled: busy != null,
                      busyWatch: busy == key ? busyWatch : null,
                      playKey: ValueKey('source-watch-$key'),
                      downloadKey: ValueKey('source-download-$key'),
                    ),
                    SizedBox(width: width < 640 ? 10 : 16),
                  ],
                  Expanded(child: details(revealed)),
                  if (game) ...[
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: width * .45),
                      child: SourceMetadata(
                        source: source,
                        english: widget.english,
                        singleLine: true,
                        scrollable: false,
                      ),
                    ),
                  ] else if (!narrow) ...[
                    const SizedBox(width: 12),
                    if (row.isTorrent) ...[
                      SizedBox(
                        width: 205,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: transfer,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    buttons,
                  ],
                ],
              ),
              if (!game && narrow) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (row.isTorrent)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: transfer,
                        ),
                      )
                    else
                      const Spacer(),
                    if (isNew)
                      Flexible(
                        flex: 2,
                        child: FittedBox(fit: BoxFit.scaleDown, child: buttons),
                      )
                    else
                      buttons,
                  ],
                ),
              ],
            ],
          ),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: game
              ? SourceActionOverlay(
                  key: ValueKey('source-actions-$key'),
                  busy: busy == key,
                  actions: _gameActions(source),
                  child: card(false),
                )
              : _SourceInteraction(
                  key: ValueKey('source-actions-$key'),
                  enabled: canPlay || canDownload,
                  busy: busy == key,
                  onPlay: canPlay && busy == null
                      ? () => _use(source, true)
                      : null,
                  builder: card,
                ),
        );
      }

      return Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: CustomScrollView(
          key: const ValueKey('catalog-details-list'),
          shrinkWrap: !constraints.hasBoundedHeight,
          physics: constraints.hasBoundedHeight
              ? null
              : const NeverScrollableScrollPhysics(),
          slivers: [
            if (widget.introductionBuilder case final intro?)
              SliverToBoxAdapter(
                child: intro(filterProviders, hiddenProviders.isNotEmpty),
              ),
            if (widget.sources.isNotEmpty) ...[
              PinnedHeaderSliver(child: header),
              SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final row = sources.rows[index];
                  if (row.source case final source?) {
                    return KeyedSubtree(
                      key: ValueKey(row.key),
                      child: sourceRow(source),
                    );
                  }
                  return Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: ValueKey('source-toggle-${row.key}'),
                      onPressed: () => setState(() {
                        if (!expanded.remove(row.key)) expanded.add(row.key);
                      }),
                      icon: Icon(
                        row.expanded ? Icons.expand_less : Icons.expand_more,
                      ),
                      label: Text(row.label(widget.english)),
                    ),
                  );
                }, childCount: sources.rows.length),
              ),
            ],
            if (widget.footerBuilder case final footer?)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                  child: footer(hiddenProviders),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Keep hover changes local to one source. The nested buttons handle their
/// own taps and keyboard activation before the row's default action.
class _SourceInteraction extends StatefulWidget {
  const _SourceInteraction({
    required this.enabled,
    required this.busy,
    required this.onPlay,
    required this.builder,
    super.key,
  });
  final bool enabled, busy;
  final VoidCallback? onPlay;
  final Widget Function(bool revealed) builder;

  @override
  State<_SourceInteraction> createState() => _SourceInteractionState();
}

class _SourceInteractionState extends State<_SourceInteraction> {
  bool hovered = false, focused = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.onPlay == null
        ? MouseCursor.defer
        : SystemMouseCursors.click,
    onEnter: (_) => setState(() => hovered = true),
    onExit: (_) => setState(() => hovered = false),
    child: Focus(
      canRequestFocus: false,
      onFocusChange: (value) => setState(() => focused = value),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPlay,
        child: widget.builder(
          widget.enabled && (hovered || focused || widget.busy),
        ),
      ),
    ),
  );
}
