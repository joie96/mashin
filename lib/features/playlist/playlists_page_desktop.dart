import 'dart:async';

import 'package:flutter/material.dart';

import '../core/core_bridge.dart';
import '../core/core_events.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';
import '../shared/widgets/media_table_section_desktop.dart';
import '../shared/widgets/page_load_status_desktop.dart';
import 'playlist_name_dialog.dart';
import 'playlists_controller.dart';

class PlaylistsPageDesktop extends StatefulWidget {
  const PlaylistsPageDesktop({
    super.key,
    required this.coreBridge,
    required this.coreEvents,
    required this.userDataController,
    required this.onOpenPlaylist,
  });

  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final UserData userDataController;
  final ValueChanged<Playlist> onOpenPlaylist;

  @override
  State<PlaylistsPageDesktop> createState() => _PlaylistsPageDesktopState();
}

class _PlaylistsPageDesktopState extends State<PlaylistsPageDesktop> {
  late final _controller = PlaylistsController(
    coreBridge: widget.coreBridge,
    userDataController: widget.userDataController,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.load());
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _createPlaylist() async {
    final name = await showPlaylistNameDialog(context: context);
    if (mounted && name != null) await _controller.createPlaylist(name);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Wiedergabeliste erstellen',
              onPressed: _createPlaylist,
              icon: const Icon(Icons.add_outlined),
            ),
            PageLoadStatus(
              isLoading: _controller.isLoading,
              hasLoadError: _controller.hasPageLoadError,
            ),
          ],
        ),
        MediaTableSectionDesktop<Playlist>(
          title: 'Playlists',
          items: _controller.playlists,
          isLoading: _controller.isLoading,
          emptyText: _controller.hasLoadError
              ? 'Wiedergabelisten konnten nicht geladen werden.'
              : 'Keine Wiedergabelisten vorhanden.',
          maxItemsPerPage: 25,
          enableSelection: false,
          coreBridge: widget.coreBridge,
          coreEvents: widget.coreEvents,
          onPlaylistTap: widget.onOpenPlaylist,
          onRowDoubleTap: (playlist, _) => widget.onOpenPlaylist(playlist),
        ),
      ],
    ),
  );
}
