import 'package:flutter/material.dart';

import '../../core/core_events.dart';
import '../../core/core_models.dart';

Iterable<T> playbackOrderFrom<T>(List<T> items, int startIndex) sync* {
  if (startIndex < 0 || startIndex >= items.length) return;
  yield* items.skip(startIndex);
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

  Set<(String, String)> providerIdentities(MediaItem item) => {
    if (item.provider.trim().isNotEmpty && item.itemId.trim().isNotEmpty)
      (item.provider.trim(), item.itemId.trim()),
    for (final mapping in item.providerMappings)
      if (mapping.providerInstance.trim().isNotEmpty &&
          mapping.itemId.trim().isNotEmpty)
        (mapping.providerInstance.trim(), mapping.itemId.trim()),
  };

  final leftIdentities = providerIdentities(left);
  return providerIdentities(right).any(leftIdentities.contains);
}

/// Rebuilds [builder] with whether [item] is the currently active playback
/// track, so callers can style it (e.g. accent-colored title) without
/// showing a separate indicator icon.
class PlaybackAwareBuilder extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final MashinCoreBridgeEvents? controller = coreEvents;
    final MediaItem? mediaItem = item;
    if (controller == null || mediaItem == null) {
      return builder(context, false);
    }

    return ListenableBuilder(
      listenable: controller.currentMediaChanges,
      builder: (BuildContext context, Widget? child) {
        final MediaItem? currentItem =
            controller.mediaSessionState.displayedMedia;
        final bool isCurrent =
            currentItem != null && isSamePlaybackTrack(mediaItem, currentItem);
        return builder(context, isCurrent);
      },
    );
  }
}
