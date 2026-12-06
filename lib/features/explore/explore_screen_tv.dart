import 'package:flutter/material.dart';

import '../../app/session/app_session_controller.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import 'explore_controller.dart';

class ExploreScreenTv extends StatefulWidget {
  const ExploreScreenTv({super.key, required this.session});
  final AppSessionController session;

  @override
  State<ExploreScreenTv> createState() => _ExploreScreenTvState();
}

class _ExploreScreenTvState extends State<ExploreScreenTv> {
  late final _controller = ExploreController(
    coreBridge: widget.session.coreBridge,
    userDataController: widget.session.userDataController,
  )..load(refresh: false);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final tile = sessionMediaTileBuilder(context, widget.session.coreBridge);
      final folders = _controller.foldersWithPrefix('');
      final openingFolder = folders
          .where((folder) => folder.items.isNotEmpty)
          .firstOrNull;
      final openingTiles =
          openingFolder?.items.map(tile).toList() ?? const <TvMediaTile>[];
      return TvPage(
        title: 'Entdecken',
        isContentReadOnly: openingFolder == null,
        openingShelf: openingFolder == null
            ? null
            : (
                section: MediaRowSectionTv(
                  title: openingFolder.title,
                  items: openingTiles,
                ),
                firstTile: openingTiles.first,
              ),
        status: _controller.hasLoadError
            ? 'Entdecken konnte nicht geladen werden'
            : _controller.isLoading
            ? 'Wird geladen…'
            : folders.isEmpty
            ? 'Keine Empfehlungen verfügbar'
            : null,
        sections: [
          for (final folder in folders)
            if (folder != openingFolder)
              MediaRowSectionTv(
                title: folder.title,
                items: folder.items.map(tile).toList(),
              ),
        ],
      );
    },
  );
}
