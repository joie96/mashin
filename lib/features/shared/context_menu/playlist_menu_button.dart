import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import '../../core/core_userdata.dart';
import 'context_menu_controller.dart';
import 'playlist_menu_actions.dart';

/// Only this control depends on the available playlists. Resolve the menu
/// against the latest snapshot when pressed, even during a playback update.
class PlaylistMenuButton extends StatelessWidget {
  const PlaylistMenuButton({
    super.key,
    required this.track,
    required this.userDataController,
    required this.showMenu,
    required this.builder,
  });

  final Track? track;
  final UserData? userDataController;
  final Future<void> Function({
    required BuildContext context,
    required List<ContextMenuAction> actions,
  })
  showMenu;
  final Widget Function(VoidCallback? onPressed) builder;

  @override
  Widget build(BuildContext context) {
    final controller = userDataController;
    final target = track;
    if (controller == null || target == null) return builder(null);
    return ListenableBuilder(
      listenable: controller.playlistsChanges,
      builder: (context, _) => builder(
        controller.playlists.isEmpty
            ? null
            : () => showMenu(
                context: context,
                actions: PlaylistMenuActions(
                  playlists: controller.playlists,
                  tracks: [target],
                  addPlaylistTracks: controller.addPlaylistTracks,
                ),
              ),
      ),
    );
  }
}
