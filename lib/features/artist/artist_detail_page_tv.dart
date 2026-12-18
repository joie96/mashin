import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_theme.dart';
import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';
import '../shared/detail_page_lifecycle.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_tv.dart';
import '../shared/widgets/media_image.dart';
import '../shared/widgets/media_item_provider_icon.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/media_table_section_tv.dart';
import 'artist_detail_controller.dart';

class ArtistDetailPageTv extends StatefulWidget {
  const ArtistDetailPageTv({
    super.key,
    required this.artist,
    required this.coreBridge,
    required this.buildTile,
    this.userDataController,
  });

  final Artist artist;
  final MashinCoreBridgeApi coreBridge;
  final TvMediaTile Function(BuildContext, MediaItem) buildTile;
  final UserData? userDataController;

  @override
  State<ArtistDetailPageTv> createState() => _ArtistDetailPageTvState();
}

class _ArtistDetailPageTvState extends State<ArtistDetailPageTv>
    with DetailPageLifecycle<ArtistDetailPageTv> {
  static const double _coverSize = 200;
  late final ArtistDetailController _controller;
  late final Listenable _details;

  // The route owns the catalog requests and releases them when covered.
  @override
  void initState() {
    super.initState();
    _controller = ArtistDetailController(
      coreBridge: widget.coreBridge,
      itemId: widget.artist.itemId,
      providerInstanceIdOrDomain: widget.artist.provider,
      userDataController: widget.userDataController,
    );
    _details = Listenable.merge([
      _controller,
      _controller.metadataListenable,
      _controller.albumsListenable,
      _controller.similarArtistsListenable,
      _controller.topTracksListenable,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.loadArtist());
    });
  }

  @override
  void onDetailPageVisibilityChanged(bool isVisible) {
    unawaited(_controller.setPageVisible(isVisible));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Header and catalog sections follow the desktop page order.
  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: _details,
      builder: (context, _) {
        final artist = _controller.artist ?? widget.artist;
        final description =
            _controller.description ?? widget.artist.metadata?.description;
        List<TvMediaTile> tiles(Iterable<MediaItem> items) =>
            TvShelfTiles(items, (item) => widget.buildTile(context, item));
        return TvPage(
          title: artist.name,
          loadStatus: ListenableBuilder(
            listenable: _controller.readStatusListenable,
            builder: (context, child) => PageLoadStatus(
              isTv: true,
              hasBackdrop: true,
              isLoading: _controller.isPageLoading,
              hasLoadError: _controller.hasPageLoadError,
            ),
          ),
          pageHeader: _buildHeader(context, artist),
          sections: [
            for (final section in [
              if (description != null && description.trim().isNotEmpty)
                _buildDescription(description),
              _buildCatalogSection(
                title: 'Veröffentlichungen',
                isLoading: _controller.isLoadingAlbums,
                kind: CatalogQueryKind.artistAlbums,
                hasItems: _controller.albums.isNotEmpty,
                shelf: MediaRowSectionTv(
                  title: 'Veröffentlichungen',
                  items: tiles(_controller.albums),
                ),
              ),
              _buildCatalogSection(
                title: 'Ähnliche Interpreten',
                isLoading: _controller.isLoadingSimilarArtists,
                kind: CatalogQueryKind.similarArtists,
                hasItems: _controller.similarArtists.isNotEmpty,
                shelf: MediaRowSectionTv(
                  title: 'Ähnliche Interpreten',
                  items: tiles(_controller.similarArtists),
                  maxDetailLines: 0,
                ),
              ),
              _buildCatalogSection(
                title: 'Toplieder',
                isLoading: _controller.isLoadingTopTracks,
                kind: CatalogQueryKind.artistTopTracks,
                hasItems: _controller.topTracks.isNotEmpty,
                shelf: MediaTableSectionTv(
                  title: 'Toplieder',
                  items: _controller.topTracks,
                  buildTile: (track) => widget.buildTile(context, track),
                ),
              ),
            ])
              if (section is TvSliverSection)
                section
              else
                Padding(padding: const EdgeInsets.only(left: 16), child: section),
          ],
        );
      },
    ),
  );

  Widget _buildHeader(BuildContext context, Artist artist) {
    final colors = context.mashinColors;
    final source = artist.imageUriForSize(512);
    final hasPlayableTracks = _controller.topTracks.any(
      (track) => track.canPlay,
    );
    final coverFallback = ColoredBox(
      color: colors.bgTertiary,
      child: Icon(Icons.person_outline, size: 72, color: colors.textSecondary),
    );
    return ClipRect(
      child: Stack(
        children: [
          if (source != null)
            Positioned.fill(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: 18,
                      sigmaY: 18,
                      tileMode: TileMode.clamp,
                    ),
                    child: MediaImage(
                      source: source,
                      fit: BoxFit.cover,
                      fallback: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.bgPrimary.withValues(alpha: 0.28),
                    colors.bgPrimary.withValues(alpha: 0.46),
                    colors.bgPrimary,
                  ],
                  stops: const [0, 0.58, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 24,
              children: [
                DecoratedBox(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x47000000),
                        blurRadius: 14,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: SizedBox.square(
                    dimension: _coverSize,
                    child: ClipOval(
                      child: source == null
                          ? coverFallback
                          : MediaImage(
                              source: source,
                              fit: BoxFit.cover,
                              fallback: coverFallback,
                            ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(
                        'Künstler:in',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      Row(
                        spacing: 8,
                        children: [
                          Flexible(
                            child: Text(
                              artist.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.headlineLarge,
                            ),
                          ),
                          MediaItemProviderIcon(
                            item: artist,
                            hitTargetSize: const Size.square(16),
                            canChangeProvider: false,
                          ),
                        ],
                      ),
                      if (_controller.isLoadingMetadata)
                        const Text('Wird geladen…')
                      else if (_controller.artist == null)
                        const Text(
                          'Künstlerprofil konnte nicht geladen werden.',
                        )
                      else if (!_controller.isLoadingAlbums)
                        Text('${_controller.albums.length} Alben'),
                      TvMediaSection(
                        children: [
                          OutlinedButton.icon(
                            style: tvActionButtonStyle(context),
                            autofocus: hasPlayableTracks,
                            onPressed: hasPlayableTracks
                                ? _controller.playArtist
                                : null,
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Abspielen'),
                          ),
                          OutlinedButton.icon(
                            style: tvActionButtonStyle(context),
                            onPressed: hasPlayableTracks
                                ? _controller.shuffleArtist
                                : null,
                            icon: const Icon(Icons.shuffle),
                            label: const Text('Zufällig'),
                          ),
                          OutlinedButton.icon(
                            style: tvActionButtonStyle(context),
                            autofocus:
                                !hasPlayableTracks &&
                                !_controller.isLoadingTopTracks &&
                                _controller.artist != null,
                            onPressed: _controller.artist == null
                                ? null
                                : _controller.startArtistRadio,
                            icon: const Icon(Icons.radio_outlined),
                            label: const Text('Radio'),
                          ),
                          if (widget.userDataController != null)
                            IconButton(
                              style: tvActionButtonStyle(context),
                              tooltip: _controller.isArtistFavorite
                                  ? 'Favorit entfernen'
                                  : 'Als Favorit markieren',
                              onPressed: _controller.artist == null
                                  ? null
                                  : _controller.toggleArtistFavorite,
                              icon: Icon(
                                _controller.isArtistFavorite
                                    ? Icons.favorite
                                    : Icons.favorite_border,
                              ),
                            ),
                          IconButton(
                            style: tvActionButtonStyle(context),
                            tooltip: 'Weitere Optionen',
                            onPressed: _controller.artist == null
                                ? null
                                : () => _showHeaderMenu(artist),
                            icon: const Icon(Icons.more_vert_outlined),
                          ),
                          if (!_controller.isLoadingMetadata &&
                              _controller.artist == null)
                            OutlinedButton(
                              style: tvActionButtonStyle(context),
                              autofocus: !hasPlayableTracks,
                              onPressed: _controller.loadArtist,
                              child: const Text('Erneut versuchen'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showHeaderMenu(Artist artist) async {
    final isFavorite = _controller.isArtistFavorite;
    final action = await showTvContextMenu(
      context: context,
      title: artist.name,
      actions: [
        ContextMenuAction(
          label: 'Radio starten',
          icon: Icons.radio_outlined,
          onSelected: _controller.startArtistRadio,
        ),
        ContextMenuAction(
          label: 'Als Nächstes spielen',
          icon: Icons.keyboard_return,
          iconQuarterTurns: 2,
          onSelected: () => widget.coreBridge.queuePlayMedia([
            artist,
          ], option: QueueOption.next),
        ),
        ContextMenuAction(
          label: 'Als Letztes spielen',
          icon: Icons.last_page,
          onSelected: () => widget.coreBridge.queuePlayMedia([
            artist,
          ], option: QueueOption.add),
        ),
        if (widget.userDataController != null) ...[
          const ContextMenuAction.separator(),
          ContextMenuAction(
            label: isFavorite
                ? 'Aus Favoriten entfernen'
                : 'Zu Favoriten hinzufügen',
            icon: isFavorite
                ? Icons.favorite_outlined
                : Icons.favorite_border_outlined,
            onSelected: _controller.toggleArtistFavorite,
          ),
        ],
      ],
    );
    if (action == null || !mounted) return;
    try {
      await action.onSelected();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Aktion konnte nicht ausgeführt werden.')),
      );
    }
  }

  Widget _buildDescription(String description) => OutlinedButton(
    style: ButtonStyle(
      alignment: Alignment.centerLeft,
      padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
      foregroundColor: WidgetStatePropertyAll(
        Theme.of(context).colorScheme.onSurface,
      ),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.focused)
              ? Theme.of(context).colorScheme.outlineVariant
              : Colors.transparent,
        ),
      ),
    ),
    onPressed: () => _showDescription(description),
    child: SizedBox(
      width: double.infinity,
      child: Text(
        description,
        style: Theme.of(context).textTheme.bodyMedium,
        maxLines: ArtistDetailController.descriptionCollapsedMaxLines,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );

  Future<void> _showDescription(String description) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(_controller.artistName),
      backgroundColor: context.mashinColors.bgSecondary,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      content: SizedBox(
        width: 480,
        child: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.arrowUp): ScrollIntent(
              direction: AxisDirection.up,
            ),
            SingleActivator(LogicalKeyboardKey.arrowDown): ScrollIntent(
              direction: AxisDirection.down,
            ),
          },
          child: SingleChildScrollView(
            primary: true,
            child: Focus(autofocus: true, child: Text(description)),
          ),
        ),
      ),
    ),
  );

  Widget _buildCatalogSection({
    required String title,
    required bool isLoading,
    required CatalogQueryKind kind,
    required bool hasItems,
    required Widget shelf,
  }) {
    if (hasItems) return shelf;
    final hasError = _controller.hasSectionError(kind);
    return TvMediaSection(
      title: title,
      emptyText: isLoading ? 'Wird geladen…' : 'Keine Einträge verfügbar',
      children: [
        if (hasError && !isLoading)
          OutlinedButton(
            style: tvActionButtonStyle(context),
            onPressed: () => _controller.retrySection(kind),
            child: const Text('Laden fehlgeschlagen. Erneut versuchen'),
          ),
      ],
    );
  }
}
