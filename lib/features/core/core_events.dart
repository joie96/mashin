import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'core_bridge.dart';
import 'core_models.dart';

class _PendingMode<T extends Object> {
  _PendingMode(this.read);

  final T Function(Queue) read;
  T? value;
  int revision = 0;
  Timer? confirmationTimeout;

  // Only a completed command can be acknowledged by a queue update.
  void confirm(Queue queue) {
    if (confirmationTimeout != null && read(queue) == value) clear();
  }

  void clear() {
    revision++;
    confirmationTimeout?.cancel();
    confirmationTimeout = null;
    value = null;
  }
}

/// Projects immutable core events into the Flutter media-session render state.
class MashinCoreBridgeEvents extends ChangeNotifier {
  MashinCoreBridgeEvents({required this.coreBridge});

  final MashinCoreBridgeApi coreBridge;
  StreamSubscription<Queue>? _queueSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  MediaSessionState _mediaSessionState = const MediaSessionState();
  Queue _confirmedQueue = const Queue();
  final _autoplay = _PendingMode<bool>((queue) => queue.autoplayEnabled);
  final _shuffle = _PendingMode<bool>((queue) => queue.shuffleEnabled);
  final _repeat = _PendingMode<RepeatMode>((queue) => queue.repeatMode);
  bool _isStarted = false;
  bool _isDisposed = false;
  String? _requestedMediaPresentation;
  final ChangeNotifier _playbackProgressChanges = ChangeNotifier();
  final ChangeNotifier _queueChanges = ChangeNotifier();
  final ChangeNotifier _currentMediaChanges = ChangeNotifier();

  bool get isStarted => _isStarted;
  MediaSessionState get mediaSessionState => _mediaSessionState;
  Listenable get playbackProgressChanges => _playbackProgressChanges;
  Listenable get queueChanges => _queueChanges;
  Listenable get currentMediaChanges => _currentMediaChanges;

  // Subscription lifecycle and account-state reset.
  Future<void> start() async {
    if (_isStarted) {
      return;
    }

    _queueSubscription = coreBridge.queueChanges.listen(_handleQueueChanged);
    _playerStateSubscription = coreBridge.playerStateChanges.listen(
      _handlePlayerStateChanged,
    );
    _isStarted = true;
    await Future.wait(<Future<void>>[
      coreBridge.refreshQueue(),
      coreBridge.refreshPlayerState(),
    ]);
  }

  // A new login can restart subscriptions without retaining the previous account's state.
  Future<void> reset() async {
    _isStarted = false;
    _clearPendingModes();
    _confirmedQueue = const Queue();
    final queueSubscription = _queueSubscription;
    final playerStateSubscription = _playerStateSubscription;
    _queueSubscription = null;
    _playerStateSubscription = null;
    await Future.wait<void>([
      if (queueSubscription != null) queueSubscription.cancel(),
      if (playerStateSubscription != null) playerStateSubscription.cancel(),
    ]);
    if (_isDisposed) return;
    _mediaSessionState = const MediaSessionState();
    _requestedMediaPresentation = null;
    _playbackProgressChanges.notifyListeners();
    _queueChanges.notifyListeners();
    _currentMediaChanges.notifyListeners();
    _notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _clearPendingModes();
    unawaited(_queueSubscription?.cancel());
    unawaited(_playerStateSubscription?.cancel());
    _queueSubscription = null;
    _playerStateSubscription = null;
    _playbackProgressChanges.dispose();
    _queueChanges.dispose();
    _currentMediaChanges.dispose();
    super.dispose();
  }

  // Repeated taps build on the visible mode, even before the next frame.
  Future<void> toggleAutoplay() => _submitMode(
    _autoplay,
    !_mediaSessionState.queue.autoplayEnabled,
    coreBridge.setAutoplay,
  );

  Future<void> toggleShuffle() => _submitMode(
    _shuffle,
    !_mediaSessionState.queue.shuffleEnabled,
    coreBridge.transportShuffle,
  );

  Future<void> cycleRepeatMode() => _submitMode(
    _repeat,
    switch (_mediaSessionState.queue.repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    },
    coreBridge.transportRepeatMode,
  );

  Future<void> _submitMode<T extends Object>(
    _PendingMode<T> mode,
    T value,
    Future<void> Function(T) submit,
  ) async {
    mode.clear();
    final revision = mode.revision;
    mode.value = value;
    _publishQueue();
    void finish() {
      if (revision != mode.revision) return;
      mode.clear();
      _publishQueue();
    }

    try {
      await submit(value);
    } catch (_) {
      finish();
      rethrow;
    }
    if (revision != mode.revision) return;
    if (mode.read(_confirmedQueue) == value) {
      mode.clear();
    } else {
      // Command completion can precede the queue event.
      mode.confirmationTimeout = Timer(const Duration(seconds: 3), finish);
    }
  }

  void _clearPendingModes() {
    _autoplay.clear();
    _shuffle.clear();
    _repeat.clear();
  }

  // Snapshots advance before narrowly scoped render notifications are delivered.
  void _handleQueueChanged(Queue queue) {
    if (_isDisposed) return;
    if (queue.queueId != _confirmedQueue.queueId) _clearPendingModes();
    _confirmedQueue = queue;
    _autoplay.confirm(queue);
    _shuffle.confirm(queue);
    _repeat.confirm(queue);
    _publishQueue();
  }

  void _publishQueue() {
    if (_isDisposed) return;
    final queue = _confirmedQueue;
    final previousMedia = _mediaSessionState.displayedMedia;
    _mediaSessionState = MediaSessionState(
      queue: Queue(
        queueId: queue.queueId,
        items: queue.items,
        currentIndex: queue.currentIndex,
        shuffleEnabled: _shuffle.value ?? queue.shuffleEnabled,
        autoplayEnabled: _autoplay.value ?? queue.autoplayEnabled,
        repeatMode: _repeat.value ?? queue.repeatMode,
      ),
      playerState: _mediaSessionState.playerState,
    );
    _queueChanges.notifyListeners();
    if (!_hasSameMediaIdentity(
      previousMedia,
      _mediaSessionState.displayedMedia,
    )) {
      _currentMediaChanges.notifyListeners();
    }
    _notifyListeners();
  }

  void _handlePlayerStateChanged(PlayerState playerState) {
    if (_isDisposed) return;
    final previousState = _mediaSessionState.playerState;
    final previousMedia = _mediaSessionState.displayedMedia;
    final requestedMedia = playerState.requestedMedia;
    final requestedPresentation = requestedMedia == null
        ? null
        : jsonEncode(createMusicAssistantMediaItemPayload(requestedMedia));
    final hasPresentationChanged =
        (
          previousState.activeMode,
          previousState.connectionState,
          previousState.playbackState,
          previousState.currentQueueItemId,
          previousState.currentIndex,
          previousState.durationMillis,
          previousState.volume,
          previousState.muted,
          _requestedMediaPresentation,
        ) !=
        (
          playerState.activeMode,
          playerState.connectionState,
          playerState.playbackState,
          playerState.currentQueueItemId,
          playerState.currentIndex,
          playerState.durationMillis,
          playerState.volume,
          playerState.muted,
          requestedPresentation,
        );
    final hasProgressChanged =
        (
          previousState.positionMillis,
          previousState.bufferedPositionMillis,
          previousState.durationMillis,
        ) !=
        (
          playerState.positionMillis,
          playerState.bufferedPositionMillis,
          playerState.durationMillis,
        );
    _requestedMediaPresentation = requestedPresentation;
    _mediaSessionState = MediaSessionState(
      queue: _mediaSessionState.queue,
      playerState: playerState,
    );
    if (!_hasSameMediaIdentity(
      previousMedia,
      _mediaSessionState.displayedMedia,
    )) {
      _currentMediaChanges.notifyListeners();
    }
    if (hasPresentationChanged) _notifyListeners();
    if (hasProgressChanged) _playbackProgressChanges.notifyListeners();
  }

  // Media identity includes exact provider mappings used by playback row matching.
  bool _hasSameMediaIdentity(MediaItem? previous, MediaItem? current) {
    if (identical(previous, current)) return true;
    if (previous == null || current == null) return false;
    return (
              previous.mediaType,
              previous.provider,
              previous.itemId,
              previous.uri,
            ) ==
            (
              current.mediaType,
              current.provider,
              current.itemId,
              current.uri,
            ) &&
        setEquals(
          previous.providerMappings
              .map((mapping) => (mapping.providerInstance, mapping.itemId))
              .toSet(),
          current.providerMappings
              .map((mapping) => (mapping.providerInstance, mapping.itemId))
              .toSet(),
        );
  }

  void _notifyListeners() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }
}
