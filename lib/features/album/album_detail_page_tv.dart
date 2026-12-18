import 'dart:async';

import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';
import '../shared/detail_page_lifecycle.dart';
import '../shared/widgets/collection_detail_header_tv.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/media_table_section_tv.dart';
import 'album_detail_controller.dart';

class AlbumDetailPageTv extends StatefulWidget {
  const AlbumDetailPageTv({
    super.key,
    required this.album,
    required this.coreBridge,
    required this.buildTile,
    this.userDataController,
  });

  final Album album;
  final MashinCoreBridgeApi coreBridge;
  final TvMediaTile Function(BuildContext, MediaItem) buildTile;
  final UserData? userDataController;

  @override
  State<AlbumDetailPageTv> createState() => _AlbumDetailPageTvState();
}

class _AlbumDetailPageTvState extends State<AlbumDetailPageTv>
    with DetailPageLifecycle<AlbumDetailPageTv> {
  late final AlbumDetailController _controller;
  late final Listenable _details;

  // The route owns the catalog reads and suspends them when covered.
  @override
  void initState() {
    super.initState();
    _controller = AlbumDetailController(
      coreBridge: widget.coreBridge,
      itemId: widget.album.itemId,
      providerInstanceIdOrDomain: widget.album.provider,
      userDataController: widget.userDataController,
    );
    _details = Listenable.merge([
      _controller,
      _controller.metadataListenable,
      _controller.tracksListenable,
      _controller.relatedListenable,
      _controller.readStatusListenable,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.loadAlbum());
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
        final album = _controller.album ?? widget.album;
        final tracks = _controller.tracks;
        final hasPlayableTracks = tracks.any((track) => track.canPlay);
        final description =
            _controller.description ?? album.metadata?.description;
        final artists = album.artists.map((artist) => artist.name).join(', ');
        return TvPage(
          title: album.name,
          loadStatus: PageLoadStatus(
            isTv: true,
            hasBackdrop: true,
            isLoading: _controller.isPageLoading,
            hasLoadError: _controller.hasPageLoadError,
          ),
          pageHeader: CollectionDetailHeaderTv(
            item: album,
            category: 'Album',
            metadata: [
              if (artists.isNotEmpty) artists,
              if (album.year case final year? when year > 0) '$year',
              if (!_controller.isLoadingTracks && _controller.album != null)
                '${tracks.length} Titel',
            ],
            onPlay: hasPlayableTracks ? _controller.playAlbum : null,
            onShuffle: hasPlayableTracks ? _controller.shuffleAlbum : null,
            isFavorite: _controller.isAlbumFavorite,
            onToggleFavorite:
                widget.userDataController != null && _controller.album != null
                ? _controller.toggleAlbumFavorite
                : null,
            menuActions: collectionDetailMenuActionsTv(
              bridge: widget.coreBridge,
              item: album,
              selection: _controller.sectionProvider,
              onSelectProvider: _controller.selectProvider,
            ),
          ),
          sections: [
            for (final section in [
              if (description != null && description.trim().isNotEmpty)
                CollectionDescriptionTv(
                  title: 'Beschreibung',
                  text: description,
                ),
              if (tracks.isEmpty && _controller.isLoadingTracks)
                const Text('Titel werden geladen…')
              else if (tracks.isEmpty &&
                  (_controller.album == null ||
                      _controller.tracksReadState?.error != null))
                CollectionDetailRetryTv(onRetry: _controller.loadAlbum)
              else
                MediaTableSectionTv(
                  title: 'Titelliste',
                  items: tracks,
                  buildTile: (track) => widget.buildTile(context, track),
                ),
              if (_controller.otherAlbums.isNotEmpty)
                MediaRowSectionTv(
                  title: 'Weitere Alben von ${_controller.artistName}',
                  items: TvShelfTiles(
                    _controller.otherAlbums,
                    (album) => widget.buildTile(context, album),
                  ),
                ),
              if (_controller.similarArtists.isNotEmpty)
                MediaRowSectionTv(
                  title: 'Ähnliche Interpreten',
                  items: TvShelfTiles(
                    _controller.similarArtists,
                    (artist) => widget.buildTile(context, artist),
                  ),
                  maxDetailLines: 0,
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
}
