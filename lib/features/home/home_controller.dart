import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/core_models.dart';
import '../core/core_bridge.dart';
import '../core/core_userdata.dart';

class HomeArtistSection {
  const HomeArtistSection({
    required this.folderIdentity,
    required this.title,
    required this.artists,
  });

  final (String provider, String itemId) folderIdentity;
  final String title;
  final List<Artist> artists;
}

class HomeController extends ChangeNotifier {
  HomeController({
    required this.coreBridge,
    this.userDataController,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _playerStateSubscription = coreBridge.playerStateChanges.listen(
      _handlePlaybackChanged,
    );
    _eventSubscription = coreBridge.events.listen((event) {
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'provider_instances_changed') {
        unawaited(_loadRecentListens());
      }
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'cache_cleared' &&
          event['cache'] == 'database') {
        unawaited(_refreshRecommendationFolders(requiresRestart: true));
        unawaited(_loadRecentListens());
      }
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'recommendations_updated' &&
          event['view'] == 'home') {
        _applyRecommendationSnapshot(
          RecommendationSnapshot.fromJson(
            event['snapshot'] as Map<String, dynamic>,
          ),
        );
      }
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'recommendations_changed') {
        unawaited(_refreshRecommendationFolders());
      }
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'user_data_changed' &&
          _hasRecentListensLoadError &&
          !_isReadingRecentListens &&
          _recentListensRecoveryAttempts < 3) {
        _recentListensRecoveryAttempts++;
        unawaited(_loadRecentListens());
      }
    });
    _catalogSubscription = coreBridge.catalogUpdates.listen((update) {
      if (_isDisposed ||
          !_hasStartedLoading ||
          update.kind != CatalogQueryKind.recentlyPlayed ||
          update.limit != _recentLimit) {
        return;
      }
      _acceptRecentListens(update.tracks);
    });
    _readSubscription = coreBridge.catalogReadChanges.listen((change) {
      if (_isDisposed || !_hasStartedLoading) return;
      if (_recommendationRefresh != null &&
          _recommendationStatus.update(change, _snapshot)) {
        _readStatusNotifier.notifyListeners();
      }
      if (change.kind != CatalogQueryKind.recentlyPlayed ||
          change.limit != _recentLimit) {
        return;
      }
      _recentReadState = change;
      _readStatusNotifier.notifyListeners();
    });
  }

  final MashinCoreBridgeApi coreBridge;
  final UserData? userDataController;
  final DateTime Function() _now;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Map<String, dynamic>>? _eventSubscription;
  StreamSubscription<CatalogUpdate>? _catalogSubscription;
  StreamSubscription<CatalogReadChange>? _readSubscription;
  static const _recentLimit = 40;
  CatalogReadChange? _recentReadState;
  final _readStatusNotifier = ChangeNotifier();
  final _recommendationStatus = RecommendationReadStatus();
  bool _hasStartedLoading = false;
  Future<void>? _recommendationRefresh;
  bool _needsRecommendationRefresh = false;
  bool _shouldRefreshRecommendations = false;
  final Map<(String, String), HomeArtistSection> _loadedArtistSections = {};
  RecommendationSnapshot _snapshot = const RecommendationSnapshot(
    isLoading: true,
  );
  int _recommendationSequence = 0;

  bool _isDisposed = false;
  final ChangeNotifier _recommendationsNotifier = ChangeNotifier();
  final ChangeNotifier _genrePlaylistsNotifier = ChangeNotifier();
  final ChangeNotifier _artistPlaylistsNotifier = ChangeNotifier();
  final ChangeNotifier _topTracksNotifier = ChangeNotifier();
  final ChangeNotifier _topArtistsNotifier = ChangeNotifier();
  final ChangeNotifier _artistSectionsNotifier = ChangeNotifier();
  final ChangeNotifier _personalSectionsNotifier = ChangeNotifier();
  final ChangeNotifier _recentListensNotifier = ChangeNotifier();

  bool _isLoadingRecommendations = true;
  bool _hasLoadError = false;
  bool _isLoadingGenrePlaylists = true;
  bool _isLoadingPlaylists = true;
  bool _isLoadingTopTracks = true;
  bool _isLoadingTopArtists = true;
  bool _isLoadingArtistSections = true;
  bool _isLoadingRecentListens = true;
  bool _isReadingRecentListens = false;
  bool _hasRecentListensLoadError = false;
  int _recentListensRecoveryAttempts = 0;
  static const _recentListensRefreshInterval = Duration(seconds: 30);
  PlayerState? _previousPlaybackState;
  DateTime? _previousPlaybackObservedAt;
  DateTime? _lastRecentListensReadAt;
  Duration _currentTrackPlayedDuration = Duration.zero;
  bool _shouldRefreshRecentListens = false;

  List<Track> _recommendationItems = const <Track>[];
  List<Playlist> _genrePlaylists = const <Playlist>[];
  List<Playlist> _artistPlaylists = const <Playlist>[];
  List<Track> _topTracks = const <Track>[];
  List<Artist> _topArtists = const <Artist>[];
  List<Artist> _artistRecommendations = const [];
  List<Album> _topAlbums = const [];
  List<Album> _albumRecommendations = const [];
  List<Track> _rediscoveryTracks = const [];
  List<HomeArtistSection> _artistSections = const <HomeArtistSection>[];
  List<Track> _recentListens = const <Track>[];

  bool get isLoadingRecommendations => _isLoadingRecommendations;
  bool get hasLoadError => _hasLoadError;
  bool get hasPageLoadError =>
      _hasLoadError ||
      _hasRecentListensLoadError ||
      _recentReadState?.hasLoadError == true ||
      _snapshot.folders.any((folder) => folder.hasLoadError);
  bool get isLoadingGenrePlaylists => _isLoadingGenrePlaylists;
  bool get isLoadingPlaylists => _isLoadingPlaylists;
  bool get isLoadingTopTracks => _isLoadingTopTracks;
  bool get isLoadingTopArtists => _isLoadingTopArtists;
  bool get isLoadingArtistSections => _isLoadingArtistSections;
  bool get isLoadingRecentListens => _isLoadingRecentListens;
  bool get isPageLoading =>
      _isLoadingRecentListens ||
      _recentReadState?.isRefreshing == true ||
      (!_hasLoadError && _snapshot.isLoading) ||
      _recommendationStatus.isRefreshing;
  CatalogReadChange? get recentReadState => _recentReadState;
  Listenable get readStatusListenable => _readStatusNotifier;

  List<Track> get recommendationItems => _recommendationItems;
  List<Playlist> get genrePlaylists => _genrePlaylists;
  List<Playlist> get artistPlaylists => _artistPlaylists;
  List<Track> get topTracks => _topTracks;
  List<Artist> get topArtists => _topArtists;
  List<Artist> get artistRecommendations => _artistRecommendations;
  List<Album> get topAlbums => _topAlbums;
  List<Album> get albumRecommendations => _albumRecommendations;
  List<Track> get rediscoveryTracks => _rediscoveryTracks;
  bool isFolderLoading(String itemId) =>
      !_hasLoadError && _snapshot.isFolderLoading(itemId);
    bool isFolderRefreshing(String itemId) =>
      _recommendationStatus.isFolderRefreshing(_snapshot, itemId);
  List<HomeArtistSection> get artistSections => _artistSections;
  List<Track> get recentListens => _recentListens;

  Listenable get recommendationsListenable => _recommendationsNotifier;
  Listenable get genrePlaylistsListenable => _genrePlaylistsNotifier;
  Listenable get artistPlaylistsListenable => _artistPlaylistsNotifier;
  Listenable get topTracksListenable => _topTracksNotifier;
  Listenable get topArtistsListenable => _topArtistsNotifier;
  Listenable get artistSectionsListenable => _artistSectionsNotifier;
  Listenable get personalSectionsListenable => _personalSectionsNotifier;
  Listenable get recentListensListenable => _recentListensNotifier;

  bool get showNoRecommendations =>
      !_isLoadingRecommendations && _recommendationItems.isEmpty;
  bool get showNoGenrePlaylists =>
      !_isLoadingGenrePlaylists && _genrePlaylists.isEmpty;
  bool get showNoArtistPlaylists =>
      !_isLoadingPlaylists && _artistPlaylists.isEmpty;
  bool get showNoTopTracks => !_isLoadingTopTracks && _topTracks.isEmpty;
  bool get showNoTopArtists => !_isLoadingTopArtists && _topArtists.isEmpty;
  bool get showNoArtistSections =>
      !_isLoadingArtistSections && _artistSections.isEmpty;
  bool get showNoRecentListens =>
      !_isLoadingRecentListens && _recentListens.isEmpty;

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  void _notifySection(ChangeNotifier notifier) {
    if (!_isDisposed) {
      notifier.notifyListeners();
    }
  }

  void _notifyRecommendationSections() {
    _notifySection(_recommendationsNotifier);
    _notifySection(_genrePlaylistsNotifier);
    _notifySection(_artistPlaylistsNotifier);
    _notifySection(_topTracksNotifier);
    _notifySection(_topArtistsNotifier);
    _notifySection(_artistSectionsNotifier);
    _notifySection(_personalSectionsNotifier);
  }

  Future<void> load({bool refresh = false}) async {
    if (_isDisposed) return;
    _hasStartedLoading = true;
    unawaited(_refreshRecommendationFolders(refresh: refresh));
    unawaited(_loadRecentListens());
  }

  // A favorite can be visible in several sections. Publish each changed
  // section once, after all lists have reached the same snapshot.
  void refreshFavoriteStatuses() {
    if (_isDisposed || userDataController == null) return;
    final changed = <ChangeNotifier>{};
    List<T> update<T extends MediaItem>(List<T> items, ChangeNotifier section) {
      final result = _withFavoriteStatuses(items);
      if (!identical(items, result)) changed.add(section);
      return result;
    }

    _recommendationItems = update(
      _recommendationItems,
      _recommendationsNotifier,
    );
    _genrePlaylists = update(_genrePlaylists, _genrePlaylistsNotifier);
    _artistPlaylists = update(_artistPlaylists, _artistPlaylistsNotifier);
    _topTracks = update(_topTracks, _topTracksNotifier);
    _topArtists = update(_topArtists, _topArtistsNotifier);
    _artistRecommendations = update(
      _artistRecommendations,
      _personalSectionsNotifier,
    );
    _topAlbums = update(_topAlbums, _personalSectionsNotifier);
    _albumRecommendations = update(
      _albumRecommendations,
      _personalSectionsNotifier,
    );
    _rediscoveryTracks = update(_rediscoveryTracks, _personalSectionsNotifier);
    _recentListens = update(_recentListens, _recentListensNotifier);
    List<HomeArtistSection>? updatedSections;
    for (final (index, section) in _artistSections.indexed) {
      final artists = update(section.artists, _artistSectionsNotifier);
      if (identical(artists, section.artists)) continue;
      updatedSections ??= _artistSections.toList(growable: false);
      updatedSections[index] = HomeArtistSection(
        folderIdentity: section.folderIdentity,
        title: section.title,
        artists: artists,
      );
    }
    if (updatedSections != null) _artistSections = updatedSections;
    if (changed.isEmpty) return;
    for (final section in changed) {
      _notifySection(section);
    }
    notifyListeners();
  }

  bool isItemFavorite(MediaItem item) => item.favorite;

  // Submit multi-selection as one native change and one optimistic projection.
  Future<void> setFavorite(Iterable<MediaItem> items, bool isFavorite) async {
    await userDataController?.setFavorite(items, isFavorite);
  }

  Future<void> playAll(Iterable<MediaItem> items) async {
    final List<MediaItem> playable = items.where(_isValidPlayable).toList();
    if (playable.isEmpty) {
      return;
    }

    try {
      await coreBridge.queuePlayMedia(playable);
    } catch (_) {
      // Playback failures should not break the home feed.
    }
  }

  Future<void> shuffleAll(Iterable<MediaItem> items) async {
    final List<MediaItem> playable = items.where(_isValidPlayable).toList();
    if (playable.isEmpty) {
      return;
    }

    try {
      await coreBridge.queuePlayMedia(playable, shuffle: true);
    } catch (_) {
      // Playback failures should not break the home feed.
    }
  }

  Future<void> _refreshRecommendationFolders({
    bool refresh = false,
    bool requiresRestart = false,
  }) {
    final pending = _recommendationRefresh;
    if (pending != null && !refresh && !requiresRestart) return pending;
    _shouldRefreshRecommendations |= refresh;
    _needsRecommendationRefresh = true;
    return _recommendationRefresh ??= Future<void>.microtask(() async {
      try {
        while (_needsRecommendationRefresh && !_isDisposed) {
          _needsRecommendationRefresh = false;
          final shouldRefresh = _shouldRefreshRecommendations;
          _shouldRefreshRecommendations = false;
          await _loadRecommendationFolders(refresh: shouldRefresh);
        }
      } finally {
        _recommendationRefresh = null;
      }
    });
  }

  Future<void> _loadRecommendationFolders({required bool refresh}) async {
    try {
      final snapshot = await coreBridge.getRecommendations(
        view: RecommendationView.home,
        refresh: refresh,
      );
      if (_isDisposed) return;
      _applyRecommendationSnapshot(snapshot);
    } catch (_) {
      if (_isDisposed) return;
      _hasLoadError = true;
      _isLoadingRecommendations = false;
      _isLoadingGenrePlaylists = false;
      _isLoadingPlaylists = false;
      _isLoadingTopTracks = false;
      _isLoadingTopArtists = false;
      _isLoadingArtistSections = false;
      _notifyRecommendationSections();
      notifyListeners();
    } finally {
      if (!_isDisposed && _recommendationStatus.clear()) {
        _readStatusNotifier.notifyListeners();
      }
    }
  }

  void _applyRecommendationSnapshot(RecommendationSnapshot snapshot) {
    if (_isDisposed) return;
    Set<String>? changedFolderIds;
    final delta = snapshot.delta;
    if (snapshot.revision != 0 && snapshot.revision < _snapshot.revision) {
      return;
    }
    if (delta != null) {
      if (snapshot.revision == _snapshot.revision &&
          delta.sequence <= _recommendationSequence) {
        return;
      }
      final isNewRead = snapshot.revision > _snapshot.revision;
      if (delta.sequence != (isNewRead ? 1 : _recommendationSequence + 1)) {
        unawaited(_refreshRecommendationFolders(requiresRestart: true));
        return;
      }
      final update = snapshot;
      try {
        snapshot = snapshot.applyTo(
          isNewRead ? const RecommendationSnapshot() : _snapshot,
        );
      } on StateError {
        unawaited(_refreshRecommendationFolders(requiresRestart: true));
        return;
      }
      final retained = snapshot.folders
          .map((folder) => (folder.provider, folder.itemId))
          .toSet();
      changedFolderIds = {
        for (final folder in update.folders) folder.itemId,
        for (final folder in _snapshot.folders)
          if (!retained.contains((folder.provider, folder.itemId)))
            folder.itemId,
      };
      _recommendationSequence = delta.sequence;
    } else {
      if (snapshot.revision != 0 &&
          snapshot.revision == _snapshot.revision &&
          _recommendationSequence > 0) {
        return;
      }
      _recommendationSequence = 0;
    }
    final previousPersonalLoading = [
      for (final identity in _personalFolderIds) isFolderLoading(identity),
    ];
    final wasLoadingSnapshot = _snapshot.isLoading;
    _snapshot = snapshot;
    if (wasLoadingSnapshot != snapshot.isLoading) {
      _readStatusNotifier.notifyListeners();
    }
    bool hasChanged(String identity) =>
        changedFolderIds == null || changedFolderIds.contains(identity);
    final previousRecommendations = _recommendationItems;
    final previousGenrePlaylists = _genrePlaylists;
    final previousArtistPlaylists = _artistPlaylists;
    final previousTopTracks = _topTracks;
    final previousTopArtists = _topArtists;
    final previousArtistSections = _artistSections;
    final previousArtistRecommendations = _artistRecommendations;
    final previousTopAlbums = _topAlbums;
    final previousAlbumRecommendations = _albumRecommendations;
    final previousRediscoveryTracks = _rediscoveryTracks;
    final previousLoading = [
      _isLoadingRecommendations,
      _isLoadingGenrePlaylists,
      _isLoadingPlaylists,
      _isLoadingTopTracks,
      _isLoadingTopArtists,
      _isLoadingArtistSections,
    ];
    final hadLoadError = _hasLoadError;
    _hasLoadError = snapshot.hasLoadError;
    final List<RecommendationFolder> recommendationFolders = snapshot.folders
        .where((folder) => folder.itemId.trim().isNotEmpty)
        .toList(growable: false);

    if (hasChanged('user_recommendations') &&
        !snapshot.isFolderLoading('user_recommendations') &&
        !snapshot.hasFolderLoadError('user_recommendations')) {
      _recommendationItems = _withFavoriteStatuses(
        _tracksFromFolder(recommendationFolders, 'user_recommendations'),
      );
    }
    if (hasChanged('user_genre_playlists_monthly') &&
        _canApplyFolder(snapshot, 'user_genre_playlists_monthly')) {
      _genrePlaylists = _withFavoriteStatuses(
        _playlistsFromFolder(
          recommendationFolders,
          'user_genre_playlists_monthly',
        ),
      );
    }
    if (hasChanged('user_artist_playlists_monthly') &&
        _canApplyFolder(snapshot, 'user_artist_playlists_monthly')) {
      _artistPlaylists = _withFavoriteStatuses(
        _playlistsFromFolder(
          recommendationFolders,
          'user_artist_playlists_monthly',
        ),
      );
    }
    if (hasChanged('user_top_tracks_monthly') &&
        _canApplyFolder(snapshot, 'user_top_tracks_monthly')) {
      _topTracks = _withFavoriteStatuses(
        _tracksFromFolder(recommendationFolders, 'user_top_tracks_monthly'),
      );
    }
    if (hasChanged('user_top_artists_monthly') &&
        _canApplyFolder(snapshot, 'user_top_artists_monthly')) {
      _topArtists = _withFavoriteStatuses(
        _artistsFromFolder(recommendationFolders, 'user_top_artists_monthly'),
      );
    }
    if (hasChanged('user_artist_recommendations') &&
        _canApplyFolder(snapshot, 'user_artist_recommendations')) {
      _artistRecommendations = _retainMediaList(
        previousArtistRecommendations,
        _withFavoriteStatuses(
          _artistsFromFolder(
            recommendationFolders,
            'user_artist_recommendations',
          ),
        ),
      );
    }
    if (hasChanged('user_top_albums_monthly') &&
        _canApplyFolder(snapshot, 'user_top_albums_monthly')) {
      _topAlbums = _retainMediaList(
        previousTopAlbums,
        _withFavoriteStatuses(
          _albumsFromFolder(recommendationFolders, 'user_top_albums_monthly'),
        ),
      );
    }
    if (hasChanged('user_album_recommendations') &&
        _canApplyFolder(snapshot, 'user_album_recommendations')) {
      _albumRecommendations = _retainMediaList(
        previousAlbumRecommendations,
        _withFavoriteStatuses(
          _albumsFromFolder(
            recommendationFolders,
            'user_album_recommendations',
          ),
        ),
      );
    }
    if (hasChanged('user_rediscovery_tracks') &&
        _canApplyFolder(snapshot, 'user_rediscovery_tracks')) {
      _rediscoveryTracks = _retainMediaList(
        previousRediscoveryTracks,
        _withFavoriteStatuses(
          _tracksFromFolder(recommendationFolders, 'user_rediscovery_tracks'),
        ),
      );
    }
    if (changedFolderIds == null ||
        changedFolderIds.any(
          (identity) => identity.startsWith('user_genre_artists_'),
        )) {
      final List<HomeArtistSection> genreSections = _artistSectionsFromFolders(
        recommendationFolders,
        'user_genre_artists_',
      );
      final artistSections = genreSections;
      if (artistSections.isNotEmpty ||
          (!snapshot.isLoading && !snapshot.hasLoadError)) {
        _artistSections = artistSections;
      }
    }
    _isLoadingRecommendations = snapshot.isFolderLoading(
      'user_recommendations',
    );
    _isLoadingGenrePlaylists = snapshot.isFolderLoading(
      'user_genre_playlists_monthly',
    );
    _isLoadingPlaylists = snapshot.isFolderLoading(
      'user_artist_playlists_monthly',
    );
    _isLoadingTopTracks = snapshot.isFolderLoading('user_top_tracks_monthly');
    _isLoadingTopArtists = snapshot.isFolderLoading('user_top_artists_monthly');
    _isLoadingArtistSections = snapshot.isLoading && _artistSections.isEmpty;
    _recommendationItems = _retainMediaList(
      previousRecommendations,
      _recommendationItems,
    );
    _genrePlaylists = _retainMediaList(previousGenrePlaylists, _genrePlaylists);
    _artistPlaylists = _retainMediaList(
      previousArtistPlaylists,
      _artistPlaylists,
    );
    _topTracks = _retainMediaList(previousTopTracks, _topTracks);
    _topArtists = _retainMediaList(previousTopArtists, _topArtists);
    if (previousArtistSections.length == _artistSections.length &&
        _artistSections.indexed.every((entry) {
          final previous = previousArtistSections[entry.$1];
          final current = entry.$2;
          return previous.folderIdentity == current.folderIdentity &&
              previous.title == current.title &&
              hasSameMediaListContent(previous.artists, current.artists);
        })) {
      _artistSections = previousArtistSections;
    }
    final changes = [
      !identical(previousRecommendations, _recommendationItems) ||
          previousLoading[0] != _isLoadingRecommendations,
      !identical(previousGenrePlaylists, _genrePlaylists) ||
          previousLoading[1] != _isLoadingGenrePlaylists,
      !identical(previousArtistPlaylists, _artistPlaylists) ||
          previousLoading[2] != _isLoadingPlaylists,
      !identical(previousTopTracks, _topTracks) ||
          previousLoading[3] != _isLoadingTopTracks,
      !identical(previousTopArtists, _topArtists) ||
          previousLoading[4] != _isLoadingTopArtists,
      !identical(previousArtistSections, _artistSections) ||
          previousLoading[5] != _isLoadingArtistSections,
    ];
    final notifiers = [
      _recommendationsNotifier,
      _genrePlaylistsNotifier,
      _artistPlaylistsNotifier,
      _topTracksNotifier,
      _topArtistsNotifier,
      _artistSectionsNotifier,
    ];
    for (var index = 0; index < changes.length; index++) {
      if (changes[index]) _notifySection(notifiers[index]);
    }
    final hasPersonalChanges =
        !identical(previousArtistRecommendations, _artistRecommendations) ||
        !identical(previousTopAlbums, _topAlbums) ||
        !identical(previousAlbumRecommendations, _albumRecommendations) ||
        !identical(previousRediscoveryTracks, _rediscoveryTracks) ||
        _personalFolderIds.indexed.any(
          (entry) =>
              previousPersonalLoading[entry.$1] != isFolderLoading(entry.$2),
        );
    if (hasPersonalChanges) _notifySection(_personalSectionsNotifier);
    if (changes.any((hasChanged) => hasChanged) ||
        hasPersonalChanges ||
        hadLoadError != _hasLoadError) {
      notifyListeners();
    }
  }

  // Retain view selections and unchanged content across cache/server publications.
  bool _canApplyFolder(RecommendationSnapshot snapshot, String itemId) =>
      !snapshot.isFolderLoading(itemId) && !snapshot.hasFolderLoadError(itemId);

  List<T> _retainMediaList<T extends MediaItem>(
    List<T> previous,
    List<T> incoming,
  ) => hasSameMediaListContent(previous, incoming) ? previous : incoming;

  static const _personalFolderIds = [
    'user_artist_recommendations',
    'user_top_albums_monthly',
    'user_album_recommendations',
    'user_rediscovery_tracks',
  ];

  // Playback observation and history refresh.
  void _handlePlaybackChanged(PlayerState state) {
    if (_isDisposed || !_hasStartedLoading) return;
    final now = _now();
    final previous = _previousPlaybackState;
    final observedAt = _previousPlaybackObservedAt;
    if (state.connectionState != CoreConnectionState.online) {
      _previousPlaybackState = null;
      _previousPlaybackObservedAt = null;
      _currentTrackPlayedDuration = Duration.zero;
      return;
    }
    if (previous?.playbackState == PlayState.playing &&
        previous?.currentQueueItemId != null &&
        observedAt != null &&
        !now.isBefore(observedAt)) {
      _currentTrackPlayedDuration += now.difference(observedAt);
    }
    final hasChangedTrack =
        previous?.currentQueueItemId != null &&
        previous!.currentQueueItemId != state.currentQueueItemId;
    final hasEndedPlayback =
        previous?.currentQueueItemId != null &&
        previous!.playbackState != PlayState.idle &&
        state.playbackState == PlayState.idle;
    final hasRepeatedTrack =
        previous?.currentQueueItemId != null &&
        previous!.currentQueueItemId == state.currentQueueItemId &&
        previous.playbackState == PlayState.playing &&
        state.playbackState == PlayState.playing &&
        (previous.durationMillis ?? 0) > 0 &&
        (previous.positionMillis ?? 0) >= previous.durationMillis! - 1500 &&
        (state.positionMillis ?? 1501) <= 1500;
    final hasFinishedTrack =
        hasChangedTrack || hasEndedPlayback || hasRepeatedTrack;
    final hasPlayedLongEnough =
        _currentTrackPlayedDuration >= _recentListensRefreshInterval;
    _previousPlaybackState = state;
    _previousPlaybackObservedAt = now;
    if (hasFinishedTrack) _currentTrackPlayedDuration = Duration.zero;
    if (!hasFinishedTrack || !hasPlayedLongEnough) return;
    final lastReadAt = _lastRecentListensReadAt;
    if (lastReadAt != null &&
        now.difference(lastReadAt) < _recentListensRefreshInterval) {
      return;
    }
    if (_isReadingRecentListens) {
      _shouldRefreshRecentListens = true;
    } else {
      unawaited(_loadRecentListens());
    }
  }

  // Early and terminal history values share the same projection and notification.
  void _acceptRecentListens(List<Track> tracks) {
    final incoming = _withFavoriteStatuses(tracks);
    final hasChanged = !hasSameMediaListContent(_recentListens, incoming);
    if (!hasChanged && !_isLoadingRecentListens) return;
    if (hasChanged) _recentListens = incoming;
    _isLoadingRecentListens = false;
    _notifySection(_recentListensNotifier);
    notifyListeners();
  }

  Future<void> _loadRecentListens() async {
    if (_isDisposed || _isReadingRecentListens) return;
    _isReadingRecentListens = true;
    _shouldRefreshRecentListens = false;
    _lastRecentListensReadAt = _now();
    if (_hasRecentListensLoadError) {
      _hasRecentListensLoadError = false;
      _readStatusNotifier.notifyListeners();
    }
    if (_recentListens.isEmpty && !_isLoadingRecentListens) {
      _isLoadingRecentListens = true;
      _notifySection(_recentListensNotifier);
      notifyListeners();
    }
    try {
      final recent = await coreBridge.getRecentlyPlayedTracks(limit: _recentLimit);
      if (_isDisposed) return;
      _acceptRecentListens(recent.whereType<Track>().toList(growable: false));
    } catch (_) {
      if (_isDisposed) return;
      _hasRecentListensLoadError = true;
      _readStatusNotifier.notifyListeners();
      if (_isLoadingRecentListens) _acceptRecentListens(const []);
    } finally {
      _isReadingRecentListens = false;
      if (_shouldRefreshRecentListens) {
        unawaited(_loadRecentListens());
      }
    }
  }

  List<T> _withFavoriteStatuses<T extends MediaItem>(List<T> items) =>
      userDataController?.withFavoriteStatuses(items) ?? items;

  bool _isValidPlayable(MediaItem item) {
    return item.itemId.trim().isNotEmpty && item.provider.trim().isNotEmpty;
  }

  RecommendationFolder? _findFolderById(
    List<RecommendationFolder> folders,
    String itemId,
  ) {
    for (final RecommendationFolder folder in folders) {
      if (folder.itemId.toLowerCase() == itemId.toLowerCase()) {
        return folder;
      }
    }
    return null;
  }

  List<Track> _tracksFromFolder(
    List<RecommendationFolder> folders,
    String itemId,
  ) {
    return _findFolderById(folders, itemId)?.items
            .whereType<Track>()
            .where(_isValidPlayable)
            .toList(growable: false) ??
        const <Track>[];
  }

  List<Artist> _artistsFromFolder(
    List<RecommendationFolder> folders,
    String itemId,
  ) {
    return _findFolderById(folders, itemId)?.items
            .whereType<Artist>()
            .where(_isValidPlayable)
            .toList(growable: false) ??
        const <Artist>[];
  }

  List<Playlist> _playlistsFromFolder(
    List<RecommendationFolder> folders,
    String itemId,
  ) {
    return _findFolderById(folders, itemId)?.items
            .whereType<Playlist>()
            .where(_isValidPlayable)
            .toList(growable: false) ??
        const <Playlist>[];
  }

  List<Album> _albumsFromFolder(
    List<RecommendationFolder> folders,
    String itemId,
  ) =>
      _findFolderById(folders, itemId)?.items
          .whereType<Album>()
          .where(_isValidPlayable)
          .toList(growable: false) ??
      const [];

  List<HomeArtistSection> _artistSectionsFromFolders(
    List<RecommendationFolder> folders,
    String prefix,
  ) {
    final candidates = folders
        .where((folder) => folder.itemId.toLowerCase().startsWith(prefix))
        .toList();
    if (candidates.isEmpty) return const [];
    final sections = <HomeArtistSection>[];
    for (final folder in candidates) {
      final identity = (folder.provider, folder.itemId);
      final previous = _loadedArtistSections[identity];
      if (folder.isLoading || folder.hasLoadError) {
        if (previous != null) {
          sections.add(
            HomeArtistSection(
              folderIdentity: identity,
              title: previous.title,
              artists: _withFavoriteStatuses(previous.artists),
            ),
          );
        }
        continue;
      }
      final artists = folder.items
          .whereType<Artist>()
          .where(_isValidPlayable)
          .toList();
      final candidate = HomeArtistSection(
        folderIdentity: identity,
        title: folder.title,
        artists: artists,
      );
      final section =
          previous != null &&
              previous.title == candidate.title &&
              hasSameMediaListContent(previous.artists, candidate.artists)
          ? previous
          : candidate;
      _loadedArtistSections[identity] = section;
      if (section.artists.isNotEmpty) {
        sections.add(
          HomeArtistSection(
            folderIdentity: identity,
            title: section.title,
            artists: _withFavoriteStatuses(section.artists),
          ),
        );
      }
    }
    return sections;
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_playerStateSubscription?.cancel());
    unawaited(_eventSubscription?.cancel());
    unawaited(_catalogSubscription?.cancel());
    unawaited(_readSubscription?.cancel());
    _readStatusNotifier.dispose();
    _recommendationsNotifier.dispose();
    _genrePlaylistsNotifier.dispose();
    _artistPlaylistsNotifier.dispose();
    _topTracksNotifier.dispose();
    _topArtistsNotifier.dispose();
    _artistSectionsNotifier.dispose();
    _personalSectionsNotifier.dispose();
    _recentListensNotifier.dispose();
    super.dispose();
  }
}
