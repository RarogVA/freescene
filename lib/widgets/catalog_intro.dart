part of 'resume_panel.dart';

/// The film or series summary above the sources. The provider chooser stays
/// with these actions, independently of whether a history entry is available.
class CatalogIntro extends StatefulWidget {
  const CatalogIntro({
    required this.title,
    required this.english,
    this.entry,
    this.onResume,
    this.onTrailer,
    this.onProviders,
    this.filtered = false,
    this.qualityBadge,
    this.cache,
    this.remote,
    this.tv = false,
    super.key,
  });

  final CatalogTitle title;
  final bool english, filtered, tv;
  final WatchEntry? entry;
  final VoidCallback? onResume, onTrailer, onProviders;
  final Widget? qualityBadge;
  final PosterDiskCache? cache;
  final RemoteFocus? remote;

  @override
  State<CatalogIntro> createState() => _CatalogIntroState();
}

class _CatalogIntroState extends State<CatalogIntro> {
  bool expanded = false;

  @override
  void didUpdateWidget(CatalogIntro oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title.id != widget.title.id ||
        oldWidget.title.kind != widget.title.kind) {
      expanded = false;
    }
  }

  String tr(String ru, String en) => widget.english ? en : ru;

  void toggleDescription() {
    setState(() => expanded = !expanded);
    widget.remote?.restore('detail-description');
  }

  Widget _resume(WatchEntry entry, bool desktop) {
    final label = tr('Продолжить', 'Continue');
    final button = _Action(
      key: const ValueKey('detail-resume'),
      id: 'detail-resume',
      remote: widget.remote,
      primary: true,
      icon: Icons.play_arrow_rounded,
      label: desktop && entry.positionLabel.isNotEmpty
          ? '$label · ${entry.positionLabel}'
          : label,
      onPressed: widget.onResume,
    );
    if (!desktop || entry.progress == null) return button;
    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: Stack(
        children: [
          button,
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: LinearProgressIndicator(
                key: const ValueKey('resume-card-progress'),
                value: entry.progress,
                minHeight: 4,
                color: const Color(0xff7453ef),
                backgroundColor: Colors.black12,
                semanticsLabel: tr('Прогресс просмотра', 'Playback progress'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(double width, bool description, bool phone) {
    final remote = widget.remote;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final compact = phone || width < 480;
    final trailer = widget.onTrailer == null
        ? null
        : _Action(
            key: const ValueKey('catalog-trailer'),
            id: 'trailer',
            remote: remote,
            compact: compact,
            icon: Icons.movie_outlined,
            label: tr('Трейлер', 'Trailer'),
            onPressed: widget.onTrailer,
          );
    final synopsis = !description
        ? null
        : _Action(
            key: const ValueKey('catalog-description'),
            id: 'detail-description',
            remote: remote,
            compact: compact,
            icon: expanded ? Icons.expand_less_rounded : Icons.subject_rounded,
            label: expanded
                ? tr('Свернуть', 'Show less')
                : tr('Полное описание', 'Full description'),
            onPressed: toggleDescription,
          );
    final filter = widget.onProviders == null
        ? null
        : _Action(
            key: const ValueKey('catalog-provider-filter'),
            id: 'provider-filter',
            remote: remote,
            primary: widget.filtered,
            square: true,
            icon: Icons.tune_rounded,
            label: tr('Фильтр провайдеров', 'Provider filter'),
            onPressed: widget.onProviders,
          );
    final secondary = compact && width >= 260 * scale
        ? Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (trailer != null) Expanded(flex: 2, child: trailer),
              if (synopsis != null) ...[
                if (trailer != null) const SizedBox(width: 6),
                Expanded(flex: 3, child: synopsis),
              ],
              if (filter != null) ...[const SizedBox(width: 6), filter],
            ],
          )
        : Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [?trailer, ?synopsis, ?filter],
          );
    final entry = widget.entry;
    if (entry == null) return secondary;
    final resume = _resume(entry, remote == null && !widget.tv);
    if (!phone && width >= 725 * scale.clamp(1, 2.5)) {
      return Row(
        children: [
          resume,
          const SizedBox(width: 12),
          Expanded(child: secondary),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [resume, const SizedBox(height: 8), secondary],
    );
  }

  Widget _story(String synopsis, bool phone, bool compact) {
    final title = widget.title;
    final entry = widget.entry;
    final genres = title.genreLabel(widget.english)?.trim();
    final series = title.kind == CatalogKind.series;
    final kind = series ? tr('Сериал', 'Series') : tr('Фильм', 'Film');
    final heading = [
      kind,
      if (genres != null && genres.isNotEmpty) genres.split(',').first.trim(),
    ].join('   /   ').toUpperCase();
    final episode = _episode(entry, widget.english);
    final minutes = series && (entry?.durationMs ?? 0) > 0
        ? (entry!.durationMs / 60000).round()
        : title.runtimeMinutes;
    final detailText = [
      if (title.year != null) '${title.year}',
      if (episode.isNotEmpty) episode,
      if (minutes != null && minutes > 0) '$minutes ${tr('мин', 'min')}',
    ].join('   ·   ');
    final additional = [
      if (genres != null && genres.contains(',')) genres,
      ?title.countryLabel(widget.english),
    ].join(' · ');
    const gold = Color(0xffffd383);
    const subtle = Color(0xffe3e5ee);
    final bodyStyle = TextStyle(
      fontFamily: 'Play',
      fontSize: phone ? 14 : 15.5,
      color: subtle,
      height: 1.42,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(width: 19, height: 2, color: _lavender),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                heading,
                style: TextStyle(
                  fontFamily: 'Play',
                  color: const Color(0xffd5cdff),
                  fontSize: phone
                      ? 10.5
                      : widget.tv
                      ? 13
                      : 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.6,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: phone ? 8 : 12),
        Semantics(
          header: true,
          child: Text(
            title.title(widget.english),
            style: TextStyle(
              fontFamily: 'Play',
              color: _lightText,
              fontSize: phone
                  ? 29
                  : compact
                  ? 36
                  : 46,
              fontWeight: FontWeight.bold,
              height: 1.08,
              letterSpacing: phone ? -.4 : -1.15,
            ),
          ),
        ),
        SizedBox(height: phone ? 9 : 12),
        Wrap(
          spacing: 11,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (title.rating case final rating?)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.star_rounded,
                    size: phone ? 17 : 20,
                    color: gold,
                    semanticLabel: tr('Рейтинг', 'Rating'),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    rating.toStringAsFixed(1),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: phone ? 14 : 16,
                      color: gold,
                    ),
                  ),
                ],
              ),
            if (detailText.isNotEmpty)
              Text(
                detailText,
                style: TextStyle(
                  fontSize: phone ? 13 : 15.5,
                  color: subtle,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ?widget.qualityBadge,
          ],
        ),
        if (synopsis.isNotEmpty || widget.english) ...[
          SizedBox(height: phone ? 8 : 14),
          if (expanded && additional.isNotEmpty) ...[
            Text(additional, style: bodyStyle),
            const SizedBox(height: 8),
          ],
          if (expanded && !widget.tv)
            SelectableText(synopsis, style: bodyStyle)
          else
            Text(
              synopsis.isNotEmpty
                  ? synopsis
                  : 'No English description available',
              style: bodyStyle,
              maxLines: expanded ? null : 2,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
        ],
        if (entry != null && (widget.remote != null || widget.tv)) ...[
          const SizedBox(height: 10),
          _Progress(entry, widget.english, tv: widget.tv, detail: true),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final synopsis = title
        .synopsis(widget.english)
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    const shadow = Color(0xff0b1321);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: Colors.white,
          onPrimary: _ink,
          onSurface: _lightText,
          onSurfaceVariant: const Color(0xffe3e5ee),
          outlineVariant: Colors.white30,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final phone = box.maxWidth < 580;
          final compact = box.maxWidth < 930;
          final pad = phone
              ? 16.0
              : compact
              ? 26.0
              : 38.0;
          final artHeight = phone
              ? (box.maxWidth * .72).clamp(185.0, 265.0)
              : null;
          final hasImage = title.poster != null;
          final contentWidth = box.maxWidth - pad * 2;
          final storyWidth = phone || !hasImage
              ? contentWidth
              : (box.maxWidth * .54).clamp(340.0, 590.0);
          return ClipRRect(
            borderRadius: BorderRadius.circular(phone ? 17 : 23),
            child: ColoredBox(
              color: shadow,
              child: Stack(
                children: [
                  if (hasImage)
                    Positioned(
                      top: 0,
                      right: 0,
                      left: box.maxWidth * (phone ? .15 : .40),
                      height: artHeight,
                      bottom: phone ? null : 0,
                      child: _Backdrop(title, widget.cache),
                    ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: phone
                              ? const [
                                  shadow,
                                  Color(0x750b1321),
                                  Colors.transparent,
                                ]
                              : const [
                                  shadow,
                                  Color(0xfc0f1926),
                                  Color(0xbe101927),
                                  Color(0x12060a11),
                                ],
                          stops: phone
                              ? const [.15, .37, .87]
                              : const [0, .40, .56, .91],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: artHeight,
                    bottom: phone ? null : 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: phone
                              ? const [
                                  Colors.transparent,
                                  Color(0xc80b1321),
                                  shadow,
                                ]
                              : const [
                                  Color(0x09070b14),
                                  Color(0x13070b14),
                                  Color(0x98070e19),
                                ],
                          stops: phone ? const [0, .52, 1] : const [0, .48, 1],
                        ),
                      ),
                    ),
                  ),
                  Container(
                    constraints: BoxConstraints(
                      minHeight: phone || !hasImage
                          ? 0
                          : compact
                          ? 300
                          : 340,
                    ),
                    alignment: Alignment.bottomLeft,
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      phone && hasImage ? artHeight! * .43 : pad,
                      pad,
                      pad,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(
                            width: storyWidth,
                            child: _story(synopsis, phone, compact),
                          ),
                        ),
                        if (widget.entry != null ||
                            widget.onTrailer != null ||
                            widget.onProviders != null ||
                            synopsis.isNotEmpty) ...[
                          SizedBox(
                            height: phone
                                ? 14
                                : widget.tv
                                ? 18
                                : 23,
                          ),
                          _actions(contentWidth, synopsis.isNotEmpty, phone),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
