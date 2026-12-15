import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../../app/session/app_session_controller.dart';
import '../core/core_models.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import '../shared/widgets/tv_action_button_style.dart';
import 'playlist_name_dialog.dart';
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

  Future<void> _createPlaylist(PlaylistsController controller) async {
    final name = await showPlaylistNameDialog(
      context: context,
      usesTvNavigation: true,
    );
    if (!mounted || name == null) return;
    try {
      await controller.createPlaylist(name);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Wiedergabeliste konnte nicht erstellt werden.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const TvPage(
        title: 'Playlists',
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
          buildAdditionalSelectionActions: (items) =>
              _buildManagementActions(context, controller, items),
        );
        return TvPage(
          title: 'Playlists',
          loadStatus: PageLoadStatus(
            isTv: true,
            isLoading: controller.isLoading,
            hasLoadError: controller.hasPageLoadError,
          ),
          status: controller.hasLoadError
              ? 'Playlists konnten nicht geladen werden'
              : null,
          sections: [
            MediaRowSectionTv(
              title: 'Deine Playlists',
              items: controller.playlists.map(tile).toList(),
              maxDetailLines: 0,
              wrapsTiles: true,
              trailingTile: Padding(
                padding: const EdgeInsets.all(8),
                child: OutlinedButton(
                  style: tvActionButtonStyle(context).copyWith(
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                  onPressed: () => _createPlaylist(controller),
                  child: const Icon(
                    Icons.add,
                    size: 32,
                    semanticLabel: 'Wiedergabeliste erstellen',
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<ContextMenuAction> _buildManagementActions(
    BuildContext context,
    PlaylistsController controller,
    List<MediaItem> items,
  ) {
    final playlists = items.whereType<Playlist>().toList();
    if (playlists.isEmpty || !playlists.every((item) => item.isEditable)) {
      return [];
    }
    return [
      const ContextMenuAction.separator(),
      if (playlists.length == 1) ...[
        ContextMenuAction(
          label: 'Umbenennen',
          icon: Icons.edit_outlined,
          onSelected: () async {
            final playlist = playlists.single;
            final name = await showPlaylistNameDialog(
              context: context,
              playlist: playlist,
              usesTvNavigation: true,
            );
            if (name != null && context.mounted) {
              await controller.renamePlaylist(playlist, name);
            }
          },
        ),
        ContextMenuAction(
          label: 'Cover aktualisieren',
          icon: Icons.image_outlined,
          onSelected: () =>
              controller.refreshPrivatePlaylistCover(playlists.single),
        ),
      ],
      ContextMenuAction(
        label: 'Löschen',
        icon: Icons.delete_outline,
        isDestructive: true,
        onSelected: () async {
          final confirmed = await showDeletePlaylistDialog(
            context: context,
            usesTvNavigation: true,
            playlistName: playlists.length == 1
                ? playlists.single.name
                : '${playlists.length} Wiedergabelisten',
          );
          if (confirmed && context.mounted) {
            await controller.deletePlaylists(playlists);
          }
        },
      ),
    ];
  }
}
