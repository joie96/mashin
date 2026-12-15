import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../../app/session/app_session_controller.dart';
import '../shared/widgets/media_list_section_tv.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import 'favorites_controller.dart';

class FavoritesScreenTv extends StatefulWidget {
  const FavoritesScreenTv({super.key, required this.session});
  final AppSessionController session;

  @override
  State<FavoritesScreenTv> createState() => _FavoritesScreenTvState();
}

class _FavoritesScreenTvState extends State<FavoritesScreenTv> {
  late final _controller = switch (widget.session.userDataController) {
    final userData? => FavoritesController(
      coreBridge: widget.session.coreBridge,
      userDataController: userData,
    )..load(),
    null => null,
  };

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const TvPage(
        title: 'Favoriten',
        sections: [],
        isContentReadOnly: true,
      );
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tile = sessionMediaTileBuilder(
          context,
          widget.session.coreBridge,
          userDataController: widget.session.userDataController,
        );
        return TvPage(
          title: 'Favoriten',
          preloadShelves: true,
          loadStatus: PageLoadStatus(
            isTv: true,
            isLoading: controller.isLoading,
            hasLoadError: controller.hasPageLoadError,
          ),
          isContentReadOnly:
              controller.tracks.isEmpty &&
              controller.albums.isEmpty &&
              controller.playlists.isEmpty &&
              controller.artists.isEmpty,
          status: controller.hasLoadError
              ? 'Favoriten konnten nicht geladen werden'
              : null,
          sections: [
            MediaListSectionTv(
              key: const ValueKey('tracks'),
              title: 'Titel',
              items: TvShelfTiles(controller.tracks, tile),
            ),
            MediaRowSectionTv(
              key: const ValueKey('albums'),
              title: 'Alben',
              items: TvShelfTiles(controller.albums, tile),
            ),
            MediaRowSectionTv(
              key: const ValueKey('playlists'),
              title: 'Playlists',
              items: TvShelfTiles(controller.playlists, tile),
            ),
            MediaRowSectionTv(
              key: const ValueKey('artists'),
              title: 'Künstler:innen',
              items: TvShelfTiles(controller.artists, tile),
            ),
          ],
        );
      },
    );
  }
}
