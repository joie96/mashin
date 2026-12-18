import 'dart:collection';

import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import 'context_menu_controller.dart';

/// Keeps the menu's original playlist snapshot and track selection. Reading
/// the length or opening the parent menu never builds per-playlist callbacks.
final class PlaylistMenuActions
    extends UnmodifiableListView<ContextMenuAction> {
  PlaylistMenuActions({
    required List<Playlist> playlists,
    required List<Track> tracks,
    required Future<void> Function(String playlistId, List<Track> tracks)
    addPlaylistTracks,
    IconData icon = Icons.playlist_play_outlined,
  }) : super(
         playlists.map(
           (playlist) => ContextMenuAction(
             label: playlist.name,
             icon: icon,
             onSelected: () => addPlaylistTracks(playlist.itemId, tracks),
           ),
         ),
       );
}
