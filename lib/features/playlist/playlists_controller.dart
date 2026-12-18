import 'package:flutter/foundation.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';

class PlaylistsController extends ChangeNotifier {
  PlaylistsController({
    required this.coreBridge,
    required this.userDataController,
  }) {
    userDataController.playlistsChanges.addListener(_onPlaylistsChanged);
  }

  final MashinCoreBridgeApi coreBridge;
  final UserData userDataController;
  bool _isDisposed = false;
  bool _isLoadingSnapshot = true;
  bool _hasLoadError = false;
  static final _durationByTracks = Expando<int>();

  // Only list and status changes belong to the page. Visible subtitles
  // subscribe to their own playlist's tracks.
  @override
  void dispose() {
    _isDisposed = true;
    userDataController.playlistsChanges.removeListener(_onPlaylistsChanged);
    super.dispose();
  }

  // Snapshot reads update status without gating cached or independently published playlists.
  Future<void> load() async {
    if (_isDisposed) return;
    if (!_isLoadingSnapshot) {
      _isLoadingSnapshot = true;
      _hasLoadError = false;
      notifyListeners();
    }
    try {
      await userDataController.ensureLibrarySnapshot();
    } catch (_) {
      if (!_isDisposed) _hasLoadError = true;
    } finally {
      _isLoadingSnapshot = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  // Playlist playback commands.
  Future<void> play(List<Track> tracks) => coreBridge.queuePlayMedia(tracks);

  Future<void> shuffle(List<Track> tracks) =>
      coreBridge.queuePlayMedia(tracks, shuffle: true);

  Future<void> playNext(List<Track> tracks) =>
      coreBridge.queuePlayMedia(tracks, option: QueueOption.next);

  Future<void> playLast(List<Track> tracks) =>
      coreBridge.queuePlayMedia(tracks, option: QueueOption.add);

  Future<Playlist?> createPlaylist(String name) =>
      userDataController.createPrivatePlaylist(name);

  Future<bool> renamePlaylist(Playlist playlist, String name) =>
      userDataController.renamePlaylist(playlist, name);

  Future<bool> refreshPrivatePlaylistCover(Playlist playlist) =>
      userDataController.refreshPrivatePlaylistCover(playlist);

  Future<void> deletePlaylists(List<Playlist> playlists) async {
    for (final Playlist playlist in playlists) {
      await userDataController.removePlaylist(playlist);
    }
  }

  // Current page projection.
  List<Playlist> get playlists => userDataController.playlists;
  bool get isRefreshing =>
      playlists.isNotEmpty && userDataController.isLoadingPlaylists;
  bool get isLoading =>
      !_hasLoadError &&
      (_isLoadingSnapshot || userDataController.isLoadingPlaylists);
  bool get hasPageLoadError =>
      _hasLoadError || userDataController.hasPlaylistsLoadError;
  bool get hasLoadError => _hasLoadError && playlists.isEmpty;

  // UserData replaces immutable track lists on edits. A weak key reuses the
  // total across page visits without keeping a removed playlist alive.
  ({int trackCount, int totalSeconds}) summaryFor(Playlist playlist) {
    final tracks = userDataController.tracksForPlaylist(playlist.itemId);
    if (tracks.isEmpty) return (trackCount: 0, totalSeconds: 0);
    final totalSeconds = _durationByTracks[tracks] ??= tracks.fold<int>(
      0,
      (sum, track) => sum + track.duration,
    );
    return (trackCount: tracks.length, totalSeconds: totalSeconds);
  }

  // Opening the menu only checks availability. A combined queue is needed
  // once the user actually chooses a playback action.
  bool hasTracks(List<Playlist> playlists) => playlists.any(
    (playlist) =>
        userDataController.tracksForPlaylist(playlist.itemId).isNotEmpty,
  );

  List<Track> tracksFor(List<Playlist> playlists) {
    if (playlists.length == 1) {
      return userDataController.tracksForPlaylist(playlists.single.itemId);
    }
    return playlists
        .expand(
          (playlist) => userDataController.tracksForPlaylist(playlist.itemId),
        )
        .toList(growable: false);
  }

  // The list can arrive after an unsuccessful initial read.
  void _onPlaylistsChanged() {
    if (playlists.isNotEmpty) _hasLoadError = false;
    notifyListeners();
  }
}
