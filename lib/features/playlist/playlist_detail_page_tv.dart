import 'dart:async';

import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/detail_page_lifecycle.dart';
import '../shared/widgets/collection_detail_header_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/media_table_section_tv.dart';
import 'playlist_detail_controller.dart';
import 'playlist_name_dialog.dart';
import 'playlist_sort_dialog.dart';

class PlaylistDetailPageTv extends StatefulWidget {
  const PlaylistDetailPageTv({
    super.key,
    required this.playlist,
    required this.coreBridge,
    required this.buildTile,
    this.userDataController,
  });

  final Playlist playlist;
  final MashinCoreBridgeApi coreBridge;
  final TvMediaTile Function(BuildContext, MediaItem) buildTile;
  final UserData? userDataController;

  @override
  State<PlaylistDetailPageTv> createState() => _PlaylistDetailPageTvState();
}

class _PlaylistDetailPageTvState extends State<PlaylistDetailPageTv>
    with DetailPageLifecycle<PlaylistDetailPageTv> {
  late final PlaylistDetailController _controller;
  late final Listenable _details;

  // The route owns the catalog reads and suspends them when covered.
  @override
  void initState() {
    super.initState();
    _controller = PlaylistDetailController(
      coreBridge: widget.coreBridge,
      itemId: widget.playlist.itemId,
      providerInstanceIdOrDomain: widget.playlist.provider,
      userDataController: widget.userDataController,
    );
    _details = Listenable.merge([
      _controller,
      _controller.readStatusListenable,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.loadPlaylist());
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

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: _details,
      builder: (context, _) {
        final playlist = _controller.playlist ?? widget.playlist;
        final tracks = _controller.tracks;
        final hasPlayableTracks = tracks.any((track) => track.canPlay);
        final userData = widget.userDataController;
        return TvPage(
          title: playlist.name,
          loadStatus: PageLoadStatus(
            isTv: true,
            hasBackdrop: true,
            isLoading: _controller.isPageLoading,
            hasLoadError: _controller.hasPageLoadError,
          ),
          pageHeader: CollectionDetailHeaderTv(
            item: playlist,
            category: 'Wiedergabeliste',
            metadata: [
              ?(_controller.ownerName ?? playlist.owner),
              if (!_controller.isLoadingTracks) ...[
                _controller.tracksCountText,
                _controller.totalDurationText,
              ],
            ],
            onPlay: hasPlayableTracks ? _controller.playPlaylist : null,
            onShuffle: hasPlayableTracks ? _controller.shufflePlaylist : null,
            isFavorite: _controller.isPlaylistFavorite,
            onToggleFavorite: _controller.canTogglePlaylistFavorite
                ? _controller.togglePlaylistFavorite
                : null,
            menuActions: [
              ...collectionDetailMenuActionsTv(
                bridge: widget.coreBridge,
                item: playlist,
                selection: _controller.sectionProvider,
                onSelectProvider: _controller.selectProvider,
              ),
              if (userData != null && _controller.isPrivatePlaylist) ...[
                const ContextMenuAction.separator(),
                if (_controller.canSortPlaylist)
                  ContextMenuAction(
                    label: 'Inhalt sortieren',
                    icon: Icons.sort,
                    isEnabled: _controller.canApplyPlaylistSort,
                    onSelected: () => showPlaylistSortDialog(
                      context: context,
                      controller: _controller,
                      layout: PlaylistSortDialogLayout.tv,
                    ),
                  ),
                ContextMenuAction(
                  label: 'Umbenennen',
                  icon: Icons.edit_outlined,
                  onSelected: () => _renamePlaylist(userData, playlist),
                ),
                ContextMenuAction(
                  label: 'Cover aktualisieren',
                  icon: Icons.image_outlined,
                  isEnabled: playlist.isEditable,
                  onSelected: () =>
                      userData.refreshPrivatePlaylistCover(playlist),
                ),
                ContextMenuAction(
                  label: 'Löschen',
                  icon: Icons.delete_outline,
                  isDestructive: true,
                  onSelected: () => _deletePlaylist(userData, playlist),
                ),
              ],
            ],
          ),
          sections: [
            if (tracks.isEmpty && _controller.isLoadingTracks)
              const Padding(
                padding: EdgeInsets.only(left: 16),
                child: Text('Titel werden geladen…'),
              )
            else if (tracks.isEmpty &&
                (_controller.playlist == null ||
                    _controller.tracksReadState?.error != null))
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: CollectionDetailRetryTv(
                  onRetry: _controller.loadPlaylist,
                ),
              )
            else
              MediaTableSectionTv(
                title: 'Titelliste',
                items: tracks,
                buildTile: (track) => widget.buildTile(context, track),
                buildAdditionalSelectionActions: _buildTrackActions,
              ),
          ],
        );
      },
    ),
  );

  List<ContextMenuAction> _buildTrackActions(List<MediaItem> items) {
    final tracks = items.whereType<Track>().toList();
    if (!_controller.isEditable || tracks.isEmpty) return [];
    return [
      const ContextMenuAction.separator(),
      ContextMenuAction(
        label: 'Aus Wiedergabeliste entfernen',
        icon: Icons.playlist_remove_outlined,
        isDestructive: true,
        onSelected: () async {
          for (final track in tracks) {
            await _controller.removeTrack(track);
          }
        },
      ),
    ];
  }

  // Private playlist management uses the same persistence as desktop.
  Future<void> _renamePlaylist(UserData userData, Playlist playlist) async {
    final name = await showPlaylistNameDialog(
      context: context,
      playlist: playlist,
      usesTvNavigation: true,
    );
    if (name == null || !mounted) return;
    if (await userData.renamePlaylist(playlist, name) && mounted) {
      await _controller.loadPlaylist();
    }
  }

  Future<void> _deletePlaylist(UserData userData, Playlist playlist) async {
    final confirmed = await showDeletePlaylistDialog(
      context: context,
      playlistName: playlist.name,
      usesTvNavigation: true,
    );
    if (!confirmed || !mounted) return;
    if (await userData.removePlaylist(playlist) && mounted) {
      Navigator.of(context).pop();
    }
  }
}
