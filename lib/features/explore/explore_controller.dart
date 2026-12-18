import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_userdata.dart';

class ExploreController extends ChangeNotifier {
  ExploreController({required this.coreBridge, this.userDataController}) {
    _readSubscription = coreBridge.catalogReadChanges.listen((change) {
      if (!_isDisposed &&
          _snapshotRefresh != null &&
          _recommendationStatus.update(change, _snapshot)) {
        _readStatusNotifier.notifyListeners();
      }
    });
    _eventSubscription = coreBridge.events.listen((event) {
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'cache_cleared' &&
          event['cache'] == 'database') {
        unawaited(load(refresh: false));
      }
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'recommendations_updated' &&
          event['view'] == 'explore') {
        _applySnapshot(
          RecommendationSnapshot.fromJson(
            event['snapshot'] as Map<String, dynamic>,
          ),
        );
      }
      if (!_isDisposed &&
          _hasStartedLoading &&
          event['type'] == 'recommendations_changed') {
        unawaited(load(refresh: false));
      }
    });
  }

  final MashinCoreBridgeApi coreBridge;
  final UserData? userDataController;
  StreamSubscription<Map<String, dynamic>>? _eventSubscription;
  StreamSubscription<CatalogReadChange>? _readSubscription;
  final _recommendationStatus = RecommendationReadStatus();
  final _readStatusNotifier = ChangeNotifier();
  Future<void>? _snapshotRefresh;
  bool _needsSnapshotRefresh = false;
  bool _shouldRefreshRecommendations = false;
  RecommendationSnapshot _snapshot = const RecommendationSnapshot(
    isLoading: true,
  );
  int _recommendationSequence = 0;
  bool _hasStartedLoading = false;

  bool _isDisposed = false;
  bool _isLoading = true;
  bool _hasLoadError = false;
  List<RecommendationFolder> _folders = const [];
  final _foldersById = <String, List<RecommendationFolder>>{};
  final _folderLoadingById = <String, bool>{};
  final _itemsByFolderAndType = <(String, String?, Type), List<MediaItem>>{};

  // Lifecycle.
  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_eventSubscription?.cancel());
    unawaited(_readSubscription?.cancel());
    _readStatusNotifier.dispose();
    super.dispose();
  }

  // Recommendation snapshots.
  bool get isLoading => _isLoading;
  bool get isPageLoading => _isLoading || _recommendationStatus.isRefreshing;
  bool get hasLoadError => _hasLoadError;
  bool get hasPageLoadError =>
      _hasLoadError || _snapshot.folders.any((folder) => folder.hasLoadError);
  bool isFolderLoading(String itemId) =>
      _folderLoadingById[itemId] ?? _snapshot.isLoading;
  Listenable get readStatusListenable => _readStatusNotifier;
  bool isFolderRefreshing(String itemId) =>
      _recommendationStatus.isFolderRefreshing(_snapshot, itemId);

  // Named charts combine providers. A genre row belongs to one source folder.
  List<T> itemsForFolder<T extends MediaItem>(
    String itemId, {
    String? provider,
  }) {
    final folders = _foldersById[itemId];
    if (folders == null) return List<T>.empty();
    return _itemsByFolderAndType.putIfAbsent(
          (itemId, provider, T),
          () => List<T>.unmodifiable(
            folders
                .where(
                  (folder) => provider == null || folder.provider == provider,
                )
                .expand((folder) => folder.items)
                .whereType<T>(),
          ),
        )
        as List<T>;
  }

  List<RecommendationFolder> foldersWithPrefix(String prefix) => _folders
      .where((folder) => folder.itemId.startsWith(prefix))
      .toList(growable: false);

  Future<void> load({bool refresh = true}) {
    if (_isDisposed) return Future.value();
    _hasStartedLoading = true;
    _needsSnapshotRefresh = true;
    _shouldRefreshRecommendations |= refresh;
    return _snapshotRefresh ??= Future<void>.microtask(() async {
      try {
        while (_needsSnapshotRefresh && !_isDisposed) {
          _needsSnapshotRefresh = false;
          final shouldRefresh = _shouldRefreshRecommendations;
          _shouldRefreshRecommendations = false;
          await _loadSnapshot(refresh: shouldRefresh);
        }
      } finally {
        _snapshotRefresh = null;
      }
    });
  }

  Future<void> _loadSnapshot({required bool refresh}) async {
    _isLoading = _snapshot.isLoading;
    _hasLoadError = false;
    notifyListeners();
    try {
      final snapshot = await coreBridge.getRecommendations(
        view: RecommendationView.explore,
        refresh: refresh,
      );
      if (_isDisposed) return;
      _applySnapshot(snapshot);
    } catch (_) {
      if (!_isDisposed) {
        _hasLoadError = true;
        _snapshot = RecommendationSnapshot(folders: _snapshot.folders);
        _isLoading = false;
        notifyListeners();
      }
    } finally {
      if (!_isDisposed && _recommendationStatus.clear()) {
        _readStatusNotifier.notifyListeners();
      }
    }
  }

  void _applySnapshot(RecommendationSnapshot snapshot) {
    if (_isDisposed) return;
    if (snapshot.revision != 0 && snapshot.revision < _snapshot.revision) {
      return;
    }
    final delta = snapshot.delta;
    final updatedFolders = delta == null ? null : snapshot.folders.toSet();
    if (delta != null) {
      if (snapshot.revision == _snapshot.revision &&
          delta.sequence <= _recommendationSequence) {
        return;
      }
      final isNewRead = snapshot.revision > _snapshot.revision;
      if (delta.sequence != (isNewRead ? 1 : _recommendationSequence + 1)) {
        unawaited(load(refresh: false));
        return;
      }
      try {
        snapshot = snapshot.applyTo(
          isNewRead ? const RecommendationSnapshot() : _snapshot,
        );
      } on StateError {
        unawaited(load(refresh: false));
        return;
      }
      _recommendationSequence = delta.sequence;
    } else {
      if (snapshot.revision != 0 &&
          snapshot.revision == _snapshot.revision &&
          _recommendationSequence > 0) {
        return;
      }
      _recommendationSequence = 0;
    }
    final previous = _folders;
    final hadLoading = _isLoading;
    final hadLoadError = _hasLoadError;
    _snapshot = snapshot;
    _isLoading = snapshot.isLoading;
    _hasLoadError = snapshot.hasLoadError;
    final previousByIdentity = {
      for (final folder in previous) (folder.provider, folder.itemId): folder,
    };
    // Deltas preserve unchanged source folders. Reuse their projections and
    // retain missing sections only while the inventory is incomplete.
    final next = <RecommendationFolder>[];
    _folderLoadingById.clear();
    for (final folder in snapshot.folders) {
      _folderLoadingById[folder.itemId] =
          folder.isLoading || (_folderLoadingById[folder.itemId] ?? false);
      final retained = previousByIdentity.remove((
        folder.provider,
        folder.itemId,
      ));
      if (retained != null && updatedFolders?.contains(folder) == false) {
        next.add(retained);
      } else {
        next.add(_projectFolder(folder, retained));
      }
    }
    if (snapshot.isLoading || snapshot.hasLoadError) {
      next.addAll(previousByIdentity.values);
    }
    final hasChanges = !listEquals(previous, next);
    if (hasChanges) _replaceFolders(next);
    if (hasChanges ||
        hadLoading != _isLoading ||
        hadLoadError != _hasLoadError) {
      notifyListeners();
    }
  }

  // Submit multi-selection as one native change and one optimistic projection.
  Future<void> setFavorite(Iterable<MediaItem> items, bool isFavorite) async {
    await userDataController?.setFavorite(items, isFavorite);
  }

  void refreshFavoriteStatuses() {
    if (_isDisposed || userDataController == null) return;
    List<RecommendationFolder>? updated;
    for (final (index, folder) in _folders.indexed) {
      final items = _withFavoriteStatuses(folder.items);
      if (identical(items, folder.items)) continue;
      updated ??= _folders.toList(growable: false);
      updated[index] = _folderWithItems(folder, items);
    }
    if (updated == null) return;
    _replaceFolders(updated);
    notifyListeners();
  }

  // Providers can share a folder ID. Keep each typed list until the contributing
  // folders or their relative order change.
  void _replaceFolders(List<RecommendationFolder> next) {
    final byId = <String, List<RecommendationFolder>>{};
    for (final folder in next) {
      (byId[folder.itemId] ??= []).add(folder);
    }
    _itemsByFolderAndType.removeWhere(
      (key, _) => !listEquals(_foldersById[key.$1], byId[key.$1]),
    );
    _foldersById
      ..clear()
      ..addAll(byId);
    _folders = next;
  }

  // Folder mapping.
  RecommendationFolder _projectFolder(
    RecommendationFolder folder,
    RecommendationFolder? previous,
  ) {
    final shouldRetainContents =
        (folder.isLoading || folder.hasLoadError) && previous != null;
    final items = shouldRetainContents
        ? previous.items
        : _withFavoriteStatuses(
            folder.items
                .where(
                  (item) =>
                      item.itemId.trim().isNotEmpty &&
                      item.provider.trim().isNotEmpty,
                )
                .toList(growable: false),
          );
    final tracks = shouldRetainContents
        ? previous.playlistTracks
        : folder.playlistTracks;
    if (previous != null &&
        previous.title == folder.title &&
        previous.subtitle == folder.subtitle &&
        previous.isLoading == folder.isLoading &&
        previous.hasLoadError == folder.hasLoadError &&
        hasSameMediaListContent(previous.items, items) &&
        hasSameMediaListContent(previous.playlistTracks, tracks)) {
      return previous;
    }
    return _folderWithItems(folder, items, playlistTracks: tracks);
  }

  RecommendationFolder _folderWithItems(
    RecommendationFolder folder,
    List<MediaItem> items, {
    List<Track>? playlistTracks,
  }) {
    return RecommendationFolder(
      itemId: folder.itemId,
      provider: folder.provider,
      title: folder.title,
      subtitle: folder.subtitle,
      items: items,
      playlistTracks: playlistTracks ?? folder.playlistTracks,
      isLoading: folder.isLoading,
      hasLoadError: folder.hasLoadError,
    );
  }

  List<T> _withFavoriteStatuses<T extends MediaItem>(List<T> items) =>
      userDataController?.withFavoriteStatuses(items) ?? items;
}
