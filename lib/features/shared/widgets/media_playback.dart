import 'package:flutter/material.dart';

import '../../core/core_events.dart';
import '../../core/core_models.dart';

// Section playback follows the displayed order and always skips invalid IDs.
Iterable<T> playbackOrderFrom<T>(List<T> items, int startIndex) sync* {
  if (startIndex < 0 || startIndex >= items.length) return;
  yield* items.skip(startIndex);
}

MediaItem? mediaItemForPlayback(Object? entry) => switch (entry) {
  QueueItem() => entry.mediaItem,
  MediaItem() => entry,
  _ => null,
};

bool canStartPlayback(Object? entry) =>
    _hasPlayableSource(mediaItemForPlayback(entry));

bool _hasPlayableSource(MediaItem? item) =>
    item != null &&
    item.canPlay &&
    item.itemId.trim().isNotEmpty &&
    item.provider.trim().isNotEmpty;

/// A radio seed or a collection header needs only the first playable entry.
/// Track queues and shuffle commands keep every eligible item, including repeats.
List<T> playableItemsFrom<T extends MediaItem>(
  List<Object?> items, {
  int startIndex = 0,
  bool shouldStopAfterFirst = false,
}) {
  final result = <T>[];
  for (final entry in playbackOrderFrom(items, startIndex)) {
    final item = mediaItemForPlayback(entry);
    if (item is! T || !_hasPlayableSource(item)) continue;
    result.add(item);
    if (shouldStopAfterFirst) break;
  }
  return result;
}

/// Matches playback selections through their URI or exact provider mappings.
bool isSamePlaybackTrack(MediaItem left, MediaItem right) {
  if (left.mediaType != right.mediaType) return false;
  final String leftUri = left.uri?.trim() ?? '';
  final String rightUri = right.uri?.trim() ?? '';
  if (leftUri.isNotEmpty &&
      rightUri.isNotEmpty &&
      leftUri.toLowerCase() == rightUri.toLowerCase()) {
    return true;
  }

  bool matchesRight(String provider, String itemId) {
    if (provider.isEmpty || itemId.isEmpty) return false;
    if (provider == right.provider.trim() && itemId == right.itemId.trim()) {
      return true;
    }
    for (final mapping in right.providerMappings) {
      if (provider == mapping.providerInstance.trim() &&
          itemId == mapping.itemId.trim()) {
        return true;
      }
    }
    return false;
  }

  if (matchesRight(left.provider.trim(), left.itemId.trim())) return true;
  for (final mapping in left.providerMappings) {
    if (matchesRight(mapping.providerInstance.trim(), mapping.itemId.trim())) {
      return true;
    }
  }
  return false;
}

/// Only rows entering or leaving the current selection rebuild on track changes.
class PlaybackAwareBuilder extends StatefulWidget {
  final MashinCoreBridgeEvents? coreEvents;
  final MediaItem? item;
  final Widget Function(BuildContext context, bool isCurrent) builder;

  const PlaybackAwareBuilder({
    super.key,
    this.coreEvents,
    required this.item,
    required this.builder,
  });

  @override
  State<PlaybackAwareBuilder> createState() => _PlaybackAwareBuilderState();
}

class _PlaybackAwareBuilderState extends State<PlaybackAwareBuilder> {
  late bool _isCurrent;

  // A recycled list row may switch its item or its playback session.
  @override
  void initState() {
    super.initState();
    widget.coreEvents?.currentMediaChanges.addListener(_onCurrentMediaChanged);
    _isCurrent = _matchesDisplayedMedia();
  }

  @override
  void didUpdateWidget(PlaybackAwareBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coreEvents != widget.coreEvents) {
      oldWidget.coreEvents?.currentMediaChanges.removeListener(
        _onCurrentMediaChanged,
      );
      widget.coreEvents?.currentMediaChanges.addListener(
        _onCurrentMediaChanged,
      );
    }
    if (!identical(oldWidget.item, widget.item) ||
        oldWidget.coreEvents != widget.coreEvents) {
      _isCurrent = _matchesDisplayedMedia();
    }
  }

  @override
  void dispose() {
    widget.coreEvents?.currentMediaChanges.removeListener(
      _onCurrentMediaChanged,
    );
    super.dispose();
  }

  // Read the latest selection without subscribing to position or volume.
  @override
  Widget build(BuildContext context) => widget.builder(context, _isCurrent);

  bool _matchesDisplayedMedia() {
    final current = widget.coreEvents?.mediaSessionState.displayedMedia;
    final item = widget.item;
    return current != null &&
        item != null &&
        isSamePlaybackTrack(item, current);
  }

  void _onCurrentMediaChanged() {
    final isCurrent = _matchesDisplayedMedia();
    if (_isCurrent != isCurrent) setState(() => _isCurrent = isCurrent);
  }
}
