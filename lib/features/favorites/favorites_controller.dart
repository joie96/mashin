import 'package:flutter/foundation.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';

/// Observes the session's favorites once its initial snapshot is available.
class FavoritesController extends ChangeNotifier {
  FavoritesController({
    required this.coreBridge,
    required this.userDataController,
  }) {
    _hasReadSnapshot = userDataController.hasCurrentLibrarySnapshot;
    _isLoadingSnapshot = !_hasReadSnapshot;
    userDataController.favoritesChanges.addListener(_onUserDataChanged);
  }

  final MashinCoreBridgeApi coreBridge;
  final UserData userDataController;

  bool _isDisposed = false;
  late bool _isLoadingSnapshot;
  late bool _hasReadSnapshot;
  bool _hasLoadError = false;

  // A current snapshot already participates in live updates on the first frame.
  Future<void> load() async {
    if (_isDisposed) return;
    if (_hasReadSnapshot &&
        !_hasLoadError &&
        userDataController.hasCurrentLibrarySnapshot) {
      return;
    }
    _isLoadingSnapshot = true;
    _hasLoadError = false;
    notifyListeners();
    try {
      await userDataController.ensureLibrarySnapshot();
      if (!_isDisposed) _hasReadSnapshot = true;
    } catch (_) {
      if (!_isDisposed) _hasLoadError = true;
    } finally {
      _isLoadingSnapshot = false;
      notifyListeners();
    }
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  void _onUserDataChanged() {
    if (_hasReadSnapshot) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    userDataController.favoritesChanges.removeListener(_onUserDataChanged);
    super.dispose();
  }

  // The native favorites snapshot completes all four categories together.
  bool get isRefreshing =>
      userDataController.isLoadingFavorites &&
      (tracks.isNotEmpty ||
          albums.isNotEmpty ||
          playlists.isNotEmpty ||
          artists.isNotEmpty);
  bool get isLoading =>
      !_hasLoadError &&
      (_isLoadingSnapshot || userDataController.isLoadingFavorites);
  bool get hasLoadError => _hasLoadError;
  bool get hasPageLoadError =>
      _hasLoadError || userDataController.hasFavoritesLoadError;

  List<Track> get tracks =>
      _hasReadSnapshot ? userDataController.favoriteTracks : const [];
  List<Album> get albums =>
      _hasReadSnapshot ? userDataController.favoriteAlbums : const [];
  List<Playlist> get playlists =>
      _hasReadSnapshot ? userDataController.favoritePlaylists : const [];
  List<Artist> get artists =>
      _hasReadSnapshot ? userDataController.favoriteArtists : const [];

  List<Playlist> get playlistsForAdding => userDataController.playlists;

  // Radio
  Future<void> startTrackRadio(Track track) async {
    if (track.itemId.trim().isEmpty || track.provider.trim().isEmpty) {
      return;
    }

    try {
      await coreBridge.startRadio(<MediaItem>[track]);
    } catch (_) {
      // Ignore playback failures to keep the UI responsive.
    }
  }

  Future<void> startItemRadio(MediaItem item) async {
    if (item.itemId.trim().isEmpty || item.provider.trim().isEmpty) {
      return;
    }

    try {
      await coreBridge.startRadio(<MediaItem>[item]);
    } catch (_) {
      // Ignore playback failures to keep the UI responsive.
    }
  }

  Future<void> startArtistRadio(Artist artist) async {
    if (artist.itemId.trim().isEmpty || artist.provider.trim().isEmpty) {
      return;
    }

    try {
      await coreBridge.startRadio(<MediaItem>[artist]);
    } catch (_) {
      // Ignore playback failures to keep the UI responsive.
    }
  }

  // Favorites
  bool isItemFavorite(MediaItem item) => item.favorite;

  // Submit multi-selection as one native change and one optimistic projection.
  Future<void> setFavorite(Iterable<MediaItem> items, bool isFavorite) async {
    await userDataController.setFavorite(items, isFavorite);
  }

  Future<void> addTracksToPlaylist(
    String playlistId,
    List<Track> tracksToAdd,
  ) async {
    if (playlistId.trim().isEmpty || tracksToAdd.isEmpty) {
      return;
    }
    await userDataController.addPlaylistTracks(playlistId, tracksToAdd);
  }
}
