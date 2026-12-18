import 'dart:async';

import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../../app/theme/app_theme.dart';
import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_events.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_mobile.dart';
import '../shared/context_menu/playlist_menu_actions.dart';
import '../core/core_userdata.dart';
import '../shared/widgets/media_row_section_mobile.dart';
import '../shared/widgets/media_table_section_mobile.dart';
import 'search_controller.dart' as feature_search;

/// Mobile search page with local search input and stacked result sections.
class SearchScreenMobile extends StatefulWidget {
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final UserData? userDataController;
  final ValueChanged<Artist>? onOpenArtist;
  final ValueChanged<Album>? onOpenAlbum;
  final ValueChanged<Playlist>? onOpenPlaylist;

  const SearchScreenMobile({
    super.key,
    required this.coreBridge,
    required this.coreEvents,
    this.userDataController,
    this.onOpenArtist,
    this.onOpenAlbum,
    this.onOpenPlaylist,
  });

  @override
  State<SearchScreenMobile> createState() => _SearchScreenMobileState();
}

class _SearchScreenMobileState extends State<SearchScreenMobile> {
  final TextEditingController _queryController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final _hasQueryText = ValueNotifier(false);

  late final feature_search.SearchController _controller;

  // Input and search session lifecycle.
  @override
  void initState() {
    super.initState();
    _queryController.addListener(_syncQueryActions);
    _controller = feature_search.SearchController(
      coreBridge: widget.coreBridge,
      userDataController: widget.userDataController,
    );
    _controller.requestChanges.addListener(_onControllerChanged);
    widget.userDataController?.favoritesChanges.addListener(_onUserDataChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    _hasQueryText.dispose();
    _searchFocusNode.dispose();
    _controller.requestChanges.removeListener(_onControllerChanged);
    _controller.dispose();
    widget.userDataController?.favoritesChanges.removeListener(
      _onUserDataChanged,
    );
    super.dispose();
  }

  // Explicit search and clear commands.
  void _submitSearch() {
    unawaited(_controller.runSearch(_queryController.text.trim()));
  }

  void _clearSearch() {
    _queryController.clear();
    _controller.resetResults();
  }

  // Selection and composing ranges can change without affecting the actions.
  void _syncQueryActions() {
    _hasQueryText.value = _queryController.text.isNotEmpty;
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onUserDataChanged() {
    _controller.refreshFavoriteStatuses();
  }

  Artist? _primaryArtistOf(MediaItem item) {
    final List<Artist> artists = switch (item) {
      Track track => track.artists,
      Album album => album.artists,
      _ => const <Artist>[],
    };
    return artists.firstOrNull;
  }

  List<ContextMenuAction> _buildSelectionMenuActions<T extends MediaItem>(
    List<T> selectedItems,
  ) {
    final List<MediaItem> targets = selectedItems.cast<MediaItem>();
    final MediaItem item = targets.first;
    final List<Track> tracks = targets.whereType<Track>().toList(
      growable: false,
    );
    final bool isSingleTarget = targets.length == 1;
    final UserData? userData = widget.userDataController;
    final bool allFavorite = targets.every(
      (MediaItem target) => userData?.isFavorite(target) ?? target.favorite,
    );
    final List<ContextMenuAction> actions = <ContextMenuAction>[
      ContextMenuAction(
        label: 'Abspielen',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.play_arrow,
        onSelected: () => widget.coreBridge.queuePlayMedia(targets),
      ),
      if (item is Album || item is Playlist || item is Artist)
        ContextMenuAction(
          label: 'Zufällig abspielen',
          isEnabled: targets.any((target) => target.canPlay),
          icon: Icons.shuffle_outlined,
          onSelected: () =>
              widget.coreBridge.queuePlayMedia(targets, shuffle: true),
        ),
      ContextMenuAction(
        label: 'Radio starten',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.radio_outlined,
        onSelected: () => widget.coreBridge.startRadio(targets),
      ),
      ContextMenuAction(
        label: 'Als Nächstes spielen',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.keyboard_return,
        iconQuarterTurns: 2,
        onSelected: () =>
            widget.coreBridge.queuePlayMedia(targets, option: QueueOption.next),
      ),
      ContextMenuAction(
        label: 'Als Letztes spielen',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.last_page,
        onSelected: () =>
            widget.coreBridge.queuePlayMedia(targets, option: QueueOption.add),
      ),
    ];

    if (isSingleTarget) {
      final Artist? primaryArtist = item is Artist
          ? item
          : _primaryArtistOf(item);
      final Album? primaryAlbum = item is Track
          ? item.album
          : (item is Album ? item : null);
      final bool canOpenPlaylist =
          item is Playlist && widget.onOpenPlaylist != null;
      if ((primaryArtist != null && widget.onOpenArtist != null) ||
          (primaryAlbum != null && widget.onOpenAlbum != null) ||
          canOpenPlaylist) {
        actions.add(const ContextMenuAction.separator());
        if (primaryArtist != null && widget.onOpenArtist != null) {
          actions.add(
            ContextMenuAction(
              label: 'Künstler:in öffnen',
              icon: Icons.person_outline,
              onSelected: () => widget.onOpenArtist!(primaryArtist),
            ),
          );
        }
        if (primaryAlbum != null && widget.onOpenAlbum != null) {
          actions.add(
            ContextMenuAction(
              label: 'Album öffnen',
              icon: Icons.album_outlined,
              onSelected: () => widget.onOpenAlbum!(primaryAlbum),
            ),
          );
        }
        if (canOpenPlaylist) {
          actions.add(
            ContextMenuAction(
              label: 'Wiedergabeliste öffnen',
              icon: Icons.queue_music_outlined,
              onSelected: () => widget.onOpenPlaylist!(item),
            ),
          );
        }
      }
    }

    if (tracks.isNotEmpty &&
        userData != null &&
        userData.playlists.isNotEmpty) {
      actions
        ..add(const ContextMenuAction.separator())
        ..add(
          ContextMenuAction.submenu(
            label: 'Zu Wiedergabeliste hinzufügen',
            icon: Icons.playlist_add_outlined,
            children: PlaylistMenuActions(
              playlists: userData.playlists,
              tracks: tracks,
              addPlaylistTracks: userData.addPlaylistTracks,
            ),
          ),
        );
    }
    actions
      ..add(const ContextMenuAction.separator())
      ..add(
        ContextMenuAction(
          label: allFavorite
              ? 'Aus Favoriten entfernen'
              : 'Zu Favoriten hinzufügen',
          clearsSelectionOnSuccess: allFavorite,
          icon: allFavorite
              ? Icons.favorite_outlined
              : Icons.favorite_border_outlined,
          isEnabled: userData != null,
          onSelected: () => userData?.setFavorite(targets, !allFavorite),
        ),
      );
    return actions;
  }

  Future<void> _showSelectionMenu<T extends MediaItem>(List<T> items) {
    return const MobileContextMenuPresenter().showContextMenu(
      context: context,
      actions: _buildSelectionMenuActions(items),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
      children: <Widget>[
        PageHeadingMobile(
          title: 'Suche',
          status: ListenableBuilder(
            listenable: Listenable.merge([_controller, _controller.readStatusListenable]),
            builder: (context, child) => PageLoadStatus(
              isLoading: _controller.isPageLoading,
              hasLoadError: _controller.hasPageLoadError,
            ),
          ),
        ),
        const SizedBox(height: 20),
        _buildSearchField(),
        const SizedBox(height: 20),
        if (!_controller.hasSearchRequest)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.bgSecondary,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Text(
              'Gib einen Suchbegriff ein, um Ergebnisse anzuzeigen.',
              style: TextStyle(color: colors.textSecondary),
            ),
          )
        else ...<Widget>[
          _resultSection(
            MediaType.track,
            () => SizedBox(
              height: 234,
              child: CustomScrollView(
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                slivers: <Widget>[
                  MediaTableSectionMobile<Track>(
                    title: 'Tracks',
                    startsTrackRadio: true,
                    items: _controller.tracks,
                    isLoading: _controller.isLoadingTracks,
                    emptyText: 'Keine Tracks gefunden.',
                    maxItemsPerPage: 3,
                    coreBridge: widget.coreBridge,
                    coreEvents: widget.coreEvents,
                    onSelectionMenuTap: (List<Track> items) =>
                        unawaited(_showSelectionMenu(items)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
          _resultSection(
            MediaType.album,
            () => MediaRowSectionMobile<Album>(
              title: 'Alben',
              isLoading: _controller.isLoadingAlbums,
              items: _controller.albums,
              emptyText: 'Keine Alben gefunden.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: widget.onOpenAlbum,
              onSelectionMenuTap: (List<Album> items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
          ),
          const SizedBox(height: 32),
          _resultSection(
            MediaType.playlist,
            () => MediaRowSectionMobile<Playlist>(
              title: 'Playlists',
              isLoading: _controller.isLoadingPlaylists,
              items: _controller.playlists,
              emptyText: 'Keine Playlists gefunden.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: widget.onOpenPlaylist,
              onSelectionMenuTap: (List<Playlist> items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
          ),
          const SizedBox(height: 32),
          _resultSection(
            MediaType.artist,
            () => MediaRowSectionMobile<Artist>(
              title: 'Artists',
              isLoading: _controller.isLoadingArtists,
              items: _controller.artists,
              emptyText: 'Keine Artists gefunden.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: widget.onOpenArtist,
              onSelectionMenuTap: (List<Artist> items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
          ),
        ],
      ],
    );
  }

  // Changing the draft leaves all previously submitted result sections mounted.
  Widget _buildSearchField() => ValueListenableBuilder<bool>(
    valueListenable: _hasQueryText,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Suchen',
          onPressed: _submitSearch,
          icon: const Icon(Icons.search_outlined),
        ),
        IconButton(
          tooltip: 'Leeren',
          onPressed: _clearSearch,
          icon: const Icon(Icons.close_outlined),
        ),
      ],
    ),
    builder: (context, hasQueryText, actions) => TextField(
      controller: _queryController,
      focusNode: _searchFocusNode,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Tracks, Alben, Playlists, Artists',
        prefixIcon: const Icon(Icons.search_outlined),
        suffixIcon: hasQueryText ? actions : null,
      ),
      onSubmitted: (_) => _submitSearch(),
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
    ),
  );

  Widget _resultSection(MediaType type, Widget Function() builder) =>
      ListenableBuilder(
        listenable: _controller.sectionChanges(type),
        builder: (context, child) => builder(),
      );
}
