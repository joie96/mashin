import 'dart:async';

import 'package:flutter/material.dart';

import '../shared/widgets/media_item_provider_icon.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_events.dart';
import '../core/core_userdata.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_desktop.dart';
import '../shared/widgets/media_list_section_desktop.dart';
import '../shared/widgets/media_row_section_desktop.dart';
import '../shared/widgets/page_load_status_desktop.dart';
import 'explore_controller.dart';

class ExploreScreenDesktop extends StatefulWidget {
  const ExploreScreenDesktop({
    super.key,
    required this.coreBridge,
    required this.coreEvents,
    this.userDataController,
    this.onOpenArtist,
    this.onOpenAlbum,
    this.onOpenPlaylist,
  });

  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final UserData? userDataController;
  final ValueChanged<Artist>? onOpenArtist;
  final ValueChanged<Album>? onOpenAlbum;
  final ValueChanged<Playlist>? onOpenPlaylist;

  @override
  State<ExploreScreenDesktop> createState() => _ExploreScreenDesktopState();
}

class _ExploreScreenDesktopState extends State<ExploreScreenDesktop> {
  late ExploreController _controller;
  bool _isPageVisible = true;
  List<Track> _selectedGlobalChartTracks = const <Track>[];
  List<Track> _selectedGermanChartTracks = const <Track>[];

  // Controller lifecycle keeps observations active while the route is covered.
  @override
  void initState() {
    super.initState();
    _initializeController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isVisible = ModalRoute.isCurrentOf(context) ?? true;
    if (isVisible && !_isPageVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isPageVisible) unawaited(_controller.load());
      });
    }
    _isPageVisible = isVisible;
  }

  @override
  void didUpdateWidget(covariant ExploreScreenDesktop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userDataController != widget.userDataController ||
        oldWidget.coreBridge != widget.coreBridge) {
      oldWidget.userDataController?.favoritesChanges.removeListener(
        _onUserDataChanged,
      );
      _controller.dispose();
      _initializeController();
    }
  }

  @override
  void dispose() {
    widget.userDataController?.favoritesChanges.removeListener(
      _onUserDataChanged,
    );
    _controller.dispose();
    super.dispose();
  }

  void _initializeController() {
    _controller = ExploreController(
      coreBridge: widget.coreBridge,
      userDataController: widget.userDataController,
    );
    widget.userDataController?.favoritesChanges.addListener(_onUserDataChanged);
    final controller = _controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(controller, _controller))
        unawaited(controller.load());
    });
  }

  // Media navigation and commands.
  void _openItem(MediaItem item) {
    switch (item) {
      case Playlist playlist:
        widget.onOpenPlaylist?.call(playlist);
      case Album album:
        widget.onOpenAlbum?.call(album);
      case Artist artist:
        widget.onOpenArtist?.call(artist);
      case Track track:
        final album = track.album;
        if (album != null) widget.onOpenAlbum?.call(album);
      default:
        break;
    }
  }

  Future<void> _showMediaMenu(
    List<MediaItem> items, {
    BuildContext? anchor,
    Offset? position,
  }) async {
    if (items.isEmpty) return;
    final hasPlayableItems = items.any((item) => item.canPlay);
    final areAllFavorites = items.every((item) => item.favorite);
    final tracks = items.whereType<Track>().toList(growable: false);
    final userData = widget.userDataController;
    await const DesktopContextMenuPresenter().showContextMenu(
      context: context,
      anchorContext: anchor,
      globalPosition: position,
      actions: [
        ContextMenuAction(
          label: 'Abspielen',
          icon: Icons.play_arrow,
          isEnabled: hasPlayableItems,
          onSelected: () => widget.coreBridge.queuePlayMedia(items),
        ),
        ContextMenuAction(
          label: 'Zufällig abspielen',
          icon: Icons.shuffle,
          isEnabled: hasPlayableItems,
          onSelected: () =>
              widget.coreBridge.queuePlayMedia(items, shuffle: true),
        ),
        ContextMenuAction(
          label: 'Radio starten',
          icon: Icons.radio_outlined,
          isEnabled: hasPlayableItems,
          onSelected: () => widget.coreBridge.startRadio(items),
        ),
        ContextMenuAction(
          label: 'Als Nächstes spielen',
          icon: Icons.keyboard_return,
          iconQuarterTurns: 2,
          isEnabled: hasPlayableItems,
          onSelected: () =>
              widget.coreBridge.queuePlayMedia(items, option: QueueOption.next),
        ),
        ContextMenuAction(
          label: 'Als Letztes spielen',
          icon: Icons.last_page,
          isEnabled: hasPlayableItems,
          onSelected: () =>
              widget.coreBridge.queuePlayMedia(items, option: QueueOption.add),
        ),
        if (items.length == 1 && items.first is! Track)
          ContextMenuAction(
            label: 'Öffnen',
            icon: Icons.open_in_new,
            onSelected: () => _openItem(items.first),
          ),
        if (tracks.isNotEmpty &&
            userData != null &&
            userData.playlists.isNotEmpty)
          ContextMenuAction.submenu(
            label: 'Zu Wiedergabeliste hinzufügen',
            icon: Icons.playlist_add,
            children: userData.playlists
                .map(
                  (playlist) => ContextMenuAction(
                    label: playlist.name,
                    icon: Icons.playlist_play,
                    onSelected: () =>
                        userData.addPlaylistTracks(playlist.itemId, tracks),
                  ),
                )
                .toList(growable: false),
          ),
        const ContextMenuAction.separator(),
        ContextMenuAction(
          label: areAllFavorites
              ? 'Aus Favoriten entfernen'
              : 'Zu Favoriten hinzufügen',
          clearsSelectionOnSuccess: areAllFavorites,
          icon: areAllFavorites ? Icons.favorite : Icons.favorite_border,
          isEnabled: userData != null,
          onSelected: () async {
            for (final item in items) {
              await _controller.setFavorite(item, !areAllFavorites);
            }
          },
        ),
      ],
    );
  }

  // Desktop page layout and typed media sections.
  @override
  Widget build(BuildContext context) =>
      RecommendationProviderBadgeScope(child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, child) => CustomScrollView(
      slivers: [
        const SliverPadding(padding: EdgeInsets.only(top: 18)),
        _sectionSliver(
          PageHeadingDesktop(
            title: Text(
              'Entdecken',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            status: ListenableBuilder(
              listenable: _controller.readStatusListenable,
              builder: (context, child) => PageLoadStatus(
                isLoading: _controller.isPageLoading,
                hasLoadError: _controller.hasPageLoadError,
              ),
            ),
          ),
        ),
        if (_controller.hasLoadError)
          _sectionSliver(
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Empfehlungen konnten nicht geladen werden.'),
            ),
          ),
        const SliverPadding(padding: EdgeInsets.only(top: 20)),
        _sectionSliver(
          _mediaRow<Playlist>(
            'global_artist_radio_playlists',
            'Das hören andere',
            _controller.itemsForFolder<Playlist>(
              'global_artist_radio_playlists',
            ),
            'Keine Mixe verfügbar.',
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: 20)),
        _sectionSliver(
          _trackCharts(
            'global_top_tracks',
            'Track-Charts weltweit',
            onSelectionChanged: (items) => _selectedGlobalChartTracks = items,
            onSelectionMenuTap: () =>
                unawaited(_showMediaMenu(_selectedGlobalChartTracks)),
          ),
        ),
        for (final section in <Widget>[
          _mediaRow<Artist>(
            'global_top_artists',
            'Künstler-Charts weltweit',
            _controller.itemsForFolder<Artist>('global_top_artists'),
            'Keine Artist-Charts verfügbar.',
          ),
          _mediaRow<Playlist>(
            'global_seasonal_playlists',
            'Saisonale Playlists',
            _controller.itemsForFolder<Playlist>('global_seasonal_playlists'),
            'Keine saisonalen Playlists verfügbar.',
          ),
          _trackCharts(
            'de_top_tracks',
            'Track-Charts Deutschland',
            onSelectionChanged: (items) => _selectedGermanChartTracks = items,
            onSelectionMenuTap: () =>
                unawaited(_showMediaMenu(_selectedGermanChartTracks)),
          ),
          _mediaRow<Artist>(
            'de_top_artists',
            'Künstler-Charts Deutschland',
            _controller.itemsForFolder<Artist>('de_top_artists'),
            'Keine Künstler-Charts verfügbar.',
          ),
          _mediaRow<Playlist>(
            'global_mood_playlists',
            'Musik für deine Stimmung',
            _controller.itemsForFolder<Playlist>('global_mood_playlists'),
            'Keine Stimmungs-Playlists verfügbar.',
          ),
          _genrePlaylists(),
          for (final folder in _controller.foldersWithPrefix(
            'global_genre_artists_',
          ))
            _mediaRow<Artist>(
              folder.itemId,
              folder.title,
              folder.items.whereType<Artist>().toList(growable: false),
              'Keine Künstler:innen verfügbar.',
            ),
          _mediaRow<Playlist>(
            'global_decade_playlists',
            'Jahrzehnt-Playlists',
            _controller.itemsForFolder<Playlist>('global_decade_playlists'),
            'Keine Jahrzehnt-Playlists verfügbar.',
          ),
          _mediaRow<Album>(
            'global_popular_artist_albums',
            'Alben weltweit beliebter Künstler:innen',
            _controller.itemsForFolder<Album>('global_popular_artist_albums'),
            'Keine Alben verfügbar.',
          ),
          _mediaRow<Album>(
            'de_popular_artist_albums',
            'Alben in Deutschland beliebter Künstler:innen',
            _controller.itemsForFolder<Album>('de_popular_artist_albums'),
            'Keine Alben verfügbar.',
          ),
          for (final folder in _controller.foldersWithPrefix(
            'global_genre_albums_',
          ))
            _mediaRow<Album>(
              folder.itemId,
              folder.title,
              folder.items.whereType<Album>().toList(growable: false),
              'Keine Alben verfügbar.',
            ),
        ]) ...[
          const SliverPadding(padding: EdgeInsets.only(top: 20)),
          _sectionSliver(section),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 28)),
      ],
    ),
  );

  Widget _sectionSliver(Widget child) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    sliver: SliverToBoxAdapter(child: child),
  );

  Widget _trackCharts(
    String folderId,
    String title, {
    required ValueChanged<List<Track>> onSelectionChanged,
    required VoidCallback onSelectionMenuTap,
  }) => MediaListSectionDesktop<Track>(
    title: title,
    items: _controller.itemsForFolder<Track>(folderId),
    isLoading: _controller.isFolderLoading(folderId),
    emptyText: 'Keine Track-Charts verfügbar.',
    coreBridge: widget.coreBridge,
    coreEvents: widget.coreEvents,
    onSelectionChanged: onSelectionChanged,
    onSelectionMenuTap: onSelectionMenuTap,
    onItemMoreAnchorTap: (item, index, anchor) =>
        unawaited(_showMediaMenu([item], anchor: anchor)),
    onItemContextMenu: (item, index, position) =>
        unawaited(_showMediaMenu([item], position: position)),
    onItemSelectionContextMenu: (items, position) =>
        unawaited(_showMediaMenu(items, position: position)),
    onAlbumTap: widget.onOpenAlbum,
  );

  Widget _mediaRow<T extends MediaItem>(
    String folderId,
    String title,
    List<T> items,
    String emptyText,
  ) => MediaRowSectionDesktop<T>(
    title: title,
    items: items,
    emptyText: emptyText,
    isLoading: _controller.isFolderLoading(folderId),
    coreBridge: widget.coreBridge,
    coreEvents: widget.coreEvents,
    isRowFavorite: (item, index) => item.favorite,
    onRowFavoriteTap: widget.userDataController == null
        ? null
        : (item, index) => _controller.setFavorite(item, !item.favorite),
    onRowMoreAnchorTap: (item, index, anchor) =>
        unawaited(_showMediaMenu([item], anchor: anchor)),
    onRowContextMenu: (item, index, position) =>
        unawaited(_showMediaMenu([item], position: position)),
    onArtistTap: widget.onOpenArtist,
    onAlbumTap: widget.onOpenAlbum,
    onPlaylistTap: widget.onOpenPlaylist,
    showPlaylistDetails: false,
  );

  Widget _genrePlaylists() => MediaListSectionDesktop<Playlist>(
    title: 'Genres entdecken',
    items: _controller.itemsForFolder<Playlist>('global_genre_playlists'),
    isLoading: _controller.isFolderLoading('global_genre_playlists'),
    emptyText: 'Keine Genre-Playlists verfügbar.',
    coreBridge: widget.coreBridge,
    onItemTap: widget.onOpenPlaylist,
    onItemContextMenu: (item, index, position) =>
        unawaited(_showMediaMenu([item], position: position)),
  );

  // Favorite changes refresh only the controller's rendered media projection.
  void _onUserDataChanged() => _controller.refreshFavoriteStatuses();
}
