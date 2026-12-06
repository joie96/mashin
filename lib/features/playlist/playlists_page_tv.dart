import 'package:flutter/material.dart';

import '../../app/session/app_session_controller.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import 'playlists_controller.dart';

class PlaylistsPageTv extends StatefulWidget {
  const PlaylistsPageTv({super.key, required this.session});
  final AppSessionController session;

  @override
  State<PlaylistsPageTv> createState() => _PlaylistsPageTvState();
}

class _PlaylistsPageTvState extends State<PlaylistsPageTv> {
  late final _controller = switch (widget.session.userDataController) {
    final userData? => PlaylistsController(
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
    if (controller == null)
      return const TvPage(
        title: 'Playlists',
        sections: [],
        isContentReadOnly: true,
      );
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tile = sessionMediaTileBuilder(
          context,
          widget.session.coreBridge,
        );
        return TvPage(
          title: 'Playlists',
          isContentReadOnly: controller.playlists.isEmpty,
          status: controller.hasLoadError
              ? 'Playlists konnten nicht geladen werden'
              : controller.isLoading
              ? 'Wird geladen…'
              : null,
          sections: [
            MediaRowSectionTv(
              title: 'Deine Playlists',
              items: controller.playlists.map(tile).toList(),
            ),
          ],
        );
      },
    );
  }
}
