import 'dart:async';

import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_events.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_mobile.dart';
import '../shared/context_menu/playlist_menu_actions.dart';
import '../core/core_userdata.dart';
import '../shared/widgets/media_row_section_mobile.dart';
import '../shared/widgets/media_table_section_mobile.dart';
import '../shared/widgets/mobile_media_sections.dart';
import 'favorites_controller.dart';

/// Mobile favorites page: stacked track table plus album/playlist/artist rows.
/// Only tracks expose a tap-to-open context menu, mirroring the other migrated
/// mobile detail pages (album/artist/playlist).
class FavoritesScreenMobile extends StatefulWidget {
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final UserData userDataController;
  final ValueChanged<Artist>? onOpenArtist;
  final ValueChanged<Album>? onOpenAlbum;
  final ValueChanged<Playlist>? onOpenPlaylist;

  const FavoritesScreenMobile({
    super.key,
    required this.coreBridge,
    required this.coreEvents,
    required this.userDataController,
    this.onOpenArtist,
    this.onOpenAlbum,
    this.onOpenPlaylist,
  });

  @override
  State<FavoritesScreenMobile> createState() => _FavoritesScreenMobileState();
}

class _FavoritesScreenMobileState extends State<FavoritesScreenMobile> {
  late final FavoritesController _controller;

  @override
  void initState() {
    super.initState();
    _controller = FavoritesController(
      coreBridge: widget.coreBridge,
      userDataController: widget.userDataController,
    )..addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.load());
    });
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  Artist? _primaryArtistOf(Track track) {
    for (final Artist artist in track.artists) {
      if (artist.itemId.trim().isNotEmpty &&
          artist.provider.trim().isNotEmpty) {
        return artist;
      }
    }
    return null;
  }

  List<ContextMenuAction> _buildPlaylistSubmenu(Track track) {
    return PlaylistMenuActions(
      playlists: _controller.playlistsForAdding,
      tracks: <Track>[track],
      addPlaylistTracks: _controller.addTracksToPlaylist,
    );
  }

  List<ContextMenuAction> _buildTrackMenuActions(Track track) {
    final bool isFavorite = _controller.isItemFavorite(track);
    final Artist? primaryArtist = _primaryArtistOf(track);
    final Album? primaryAlbum = track.album;
    final List<ContextMenuAction> playlistActions = _buildPlaylistSubmenu(
      track,
    );

    return <ContextMenuAction>[
      ContextMenuAction(
        label: 'Abspielen',
        isEnabled: track.canPlay,
        icon: Icons.play_arrow,
        onSelected: () => widget.coreBridge.queuePlayMedia(<MediaItem>[track]),
      ),
      ContextMenuAction(
        label: 'Radio starten',
        isEnabled: track.canPlay,
        icon: Icons.radio_outlined,
        onSelected: () => _controller.startTrackRadio(track),
      ),
      ContextMenuAction(
        label: 'Als Nächstes spielen',
        isEnabled: track.canPlay,
        icon: Icons.keyboard_return,
        iconQuarterTurns: 2,
        onSelected: () => widget.coreBridge.queuePlayMedia(<MediaItem>[
          track,
        ], option: QueueOption.next),
      ),
      ContextMenuAction(
        label: 'Als Letztes spielen',
        isEnabled: track.canPlay,
        icon: Icons.last_page,
        onSelected: () => widget.coreBridge.queuePlayMedia(<MediaItem>[
          track,
        ], option: QueueOption.add),
      ),
      if (primaryArtist != null || primaryAlbum != null) ...<ContextMenuAction>[
        const ContextMenuAction.separator(),
        if (primaryArtist != null && widget.onOpenArtist != null)
          ContextMenuAction(
            label: 'Künstler:in öffnen',
            icon: Icons.person_outline,
            onSelected: () => widget.onOpenArtist!(primaryArtist),
          ),
        if (primaryAlbum != null && widget.onOpenAlbum != null)
          ContextMenuAction(
            label: 'Album öffnen',
            icon: Icons.album_outlined,
            onSelected: () => widget.onOpenAlbum!(primaryAlbum),
          ),
      ],
      if (playlistActions.isNotEmpty) ...<ContextMenuAction>[
        const ContextMenuAction.separator(),
        ContextMenuAction.submenu(
          label: 'Zu Wiedergabeliste hinzufügen',
          icon: Icons.playlist_add_outlined,
          children: playlistActions,
        ),
      ],
      const ContextMenuAction.separator(),
      ContextMenuAction(
        label: isFavorite
            ? 'Aus Favoriten entfernen'
            : 'Zu Favoriten hinzufügen',
        clearsSelectionOnSuccess: isFavorite,
        icon: isFavorite
            ? Icons.favorite_outlined
            : Icons.favorite_border_outlined,
        onSelected: () => _controller.setFavorite([track], !isFavorite),
      ),
    ];
  }

  Future<void> _showTrackMenu(Track track) {
    return const MobileContextMenuPresenter().showContextMenu(
      context: context,
      actions: _buildTrackMenuActions(track),
    );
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
    final bool allFavorite = targets.every(_controller.isItemFavorite);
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
        onSelected: () => item is Artist && isSingleTarget
            ? _controller.startArtistRadio(item)
            : widget.coreBridge.startRadio(targets),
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
          : (item is Track ? _primaryArtistOf(item) : null);
      final Album? primaryAlbum = item is Track
          ? item.album
          : (item is Album ? item : null);
      if ((primaryArtist != null && widget.onOpenArtist != null) ||
          (primaryAlbum != null && widget.onOpenAlbum != null)) {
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
      }
    }

    final List<ContextMenuAction> playlistActions = tracks.isEmpty
        ? const <ContextMenuAction>[]
        : PlaylistMenuActions(
            playlists: _controller.playlistsForAdding,
            tracks: tracks,
            addPlaylistTracks: _controller.addTracksToPlaylist,
          );
    if (playlistActions.isNotEmpty) {
      actions
        ..add(const ContextMenuAction.separator())
        ..add(
          ContextMenuAction.submenu(
            label: 'Zu Wiedergabeliste hinzufügen',
            icon: Icons.playlist_add_outlined,
            children: playlistActions,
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
          onSelected: () => _controller.setFavorite(targets, !allFavorite),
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

  // The track table shares the vertical viewport with the other shelves.
  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeadingMobile(
                  title: 'Favoriten',
                  status: PageLoadStatus(
                    isLoading: _controller.isLoading,
                    hasLoadError: _controller.hasPageLoadError,
                  ),
                ),
                const SizedBox(height: 20),
                if (_controller.hasLoadError)
                  const Text('Favoriten konnten nicht geladen werden.'),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 32),
          sliver: MediaTableSectionMobile<Track>(
            title: 'Titel',
            startsTrackRadio: true,
            items: _controller.tracks,
            isLoading: _controller.isLoading,
            emptyText: 'Keine favorisierten Titel.',
            maxItemsPerPage: 3,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onRowTap: (Track item, int _) => unawaited(_showTrackMenu(item)),
            onSelectionMenuTap: (List<Track> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        MobileMediaSections(
          key: const PageStorageKey('favorites'),
          sections: [
            MediaRowSectionMobile<Album>(
              key: const PageStorageKey('favorite-albums'),
              title: 'Alben',
              isLoading: _controller.isLoading,
              items: _controller.albums,
              emptyText: 'Keine favorisierten Alben.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: widget.onOpenAlbum,
              onSelectionMenuTap: (List<Album> items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
            MediaRowSectionMobile<Playlist>(
              key: const PageStorageKey('favorite-playlists'),
              title: 'Playlists',
              isLoading: _controller.isLoading,
              items: _controller.playlists,
              emptyText: 'Keine favorisierten Playlists.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: widget.onOpenPlaylist,
              onSelectionMenuTap: (List<Playlist> items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
            MediaRowSectionMobile<Artist>(
              key: const PageStorageKey('favorite-artists'),
              title: 'Artists',
              isLoading: _controller.isLoading,
              items: _controller.artists,
              emptyText: 'Keine favorisierten Artists.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: widget.onOpenArtist,
              onSelectionMenuTap: (List<Artist> items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
          ],
        ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 28)),
      ],
    );
  }
}
