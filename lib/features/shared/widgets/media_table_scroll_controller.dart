import 'dart:async';

import 'package:flutter/widgets.dart';

/// The queue and both table layouts must agree on each fixed row's extent.
const double mediaTableRowExtent = 64;

/// A newly opened table starts at the playback cursor. Manual scrolling stays
/// independent until that cursor moves, even when the item list is refreshed.
class MediaTableScrollController extends ScrollController {
  MediaTableScrollController({
    required int? currentIndex,
    required int itemCount,
  }) : _currentIndex = _validIndex(currentIndex, itemCount),
       super(keepScrollOffset: false);

  int? _currentIndex;
  bool _isUpdateScheduled = false;

  // Each newly attached viewport starts at the latest playback cursor.
  @override
  double get initialScrollOffset => _offsetFor(_currentIndex);

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _MediaTablePosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
  );

  // A queued frame may outlive the overlay.
  @override
  void dispose() {
    _currentIndex = null;
    super.dispose();
  }

  // Use the latest cursor and the dimensions of the newly laid out snapshot.
  void followCurrentRow({required int? currentIndex, required int itemCount}) {
    final index = _validIndex(currentIndex, itemCount);
    if (index == _currentIndex) return;
    _currentIndex = index;
    if (index == null || _isUpdateScheduled) return;
    _isUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isUpdateScheduled = false;
      if (_currentIndex == null || !hasClients) return;
      final desiredOffset = _offsetFor(_currentIndex);
      final target = desiredOffset
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      // Reversing immediately may target the current offset while the old
      // animation is still running. A large seek can skip intermediate rows.
      if (target == offset) {
        if (position.isScrollingNotifier.value) jumpTo(target);
      } else if ((target - offset).abs() > position.viewportDimension) {
        jumpTo(target);
      } else {
        unawaited(
          animateTo(
            target,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // A cursor can precede its queue contents while a snapshot is loading.
  static int? _validIndex(int? index, int itemCount) =>
      index != null && index >= 0 && index < itemCount ? index : null;

  // Leave one row of context above the active track when possible.
  static double _offsetFor(int? index) =>
      index == null || index < 2 ? 0 : (index - 1) * mediaTableRowExtent;
}

class _MediaTablePosition extends ScrollPositionWithSingleContext {
  _MediaTablePosition({
    required super.physics,
    required super.context,
    required super.initialPixels,
    required super.keepScrollOffset,
    required super.oldPosition,
  });

  // The actual viewport height is first known during layout. Correct the
  // last few rows before painting to avoid a visible overscroll on opening.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (!haveDimensions && pixels > maxScrollExtent) {
      correctPixels(maxScrollExtent);
      return false;
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
