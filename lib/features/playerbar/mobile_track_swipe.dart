import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide RepeatMode;

import '../core/core_models.dart';

/// The queue remains authoritative while the compact player previews a skip.
class MobileTrackSwipe extends StatefulWidget {
  const MobileTrackSwipe({
    super.key,
    required this.queue,
    required this.currentTrack,
    required this.previewBuilder,
    required this.onPrevious,
    required this.onNext,
  });

  final Queue queue;
  final Widget currentTrack;
  final Widget Function(QueueItem) previewBuilder;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;

  @override
  State<MobileTrackSwipe> createState() => _MobileTrackSwipeState();

  // The server already supplies the playback order, including shuffle.
  QueueItem? _entry(int step) {
    final index = queue.currentIndex;
    final items = queue.items;
    if (index == null || index < 0 || index >= items.length) return null;
    if (step == 0) return items[index];
    if (items.length < 2) return null;
    final target = index + step;
    if (target >= 0 && target < items.length) return items[target];
    return queue.repeatMode == RepeatMode.all
        ? items[target % items.length]
        : null;
  }

  LocalKey? _entryKey(int step) {
    final entry = _entry(step);
    if (entry == null) return null;
    if (entry.queueItemId.isNotEmpty) {
      return ValueKey((queue.queueId, entry.queueItemId));
    }
    final index = (queue.currentIndex! + step) % queue.items.length;
    return ValueKey((queue.queueId, entry.mediaItem.itemId, index));
  }
}

class _MobileTrackSwipeState extends State<MobileTrackSwipe>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 220);
  static const _commitDistance = 0.3;
  static const _flingVelocity = 500.0;

  late final _offset = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  MobileTrackSwipe? _swipeOrigin;
  LocalKey? _targetKey;
  Timer? _confirmationTimer;
  double? _dragDistance;
  int _fadeRevision = 0;

  // A fast queue event must not replace either track in the middle of a slide.
  @override
  void didUpdateWidget(covariant MobileTrackSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = widget._entryKey(0);
    if (current == oldWidget._entryKey(0)) return;
    if (_targetKey != null && current == _targetKey) {
      _confirmationTimer?.cancel();
      if (!_offset.isAnimating) _reset();
      return;
    }
    _fadeRevision++;
    _reset();
  }

  @override
  void dispose() {
    _confirmationTimer?.cancel();
    _offset.dispose();
    super.dispose();
  }

  // Request one transport step on release, independently of the slide duration.
  Future<void> _requestStep(int step) async {
    _targetKey = widget._entryKey(step);
    _swipeOrigin = widget;
    final timer = _confirmationTimer = Timer(
      const Duration(seconds: 2),
      _returnToCurrent,
    );
    // At a queue boundary the player may restart or choose a new item remotely.
    final destination = _targetKey == null ? 0.0 : -step.toDouble();
    _slideTo(destination).then((_) {
      if (mounted && _targetKey != null && _targetKey == widget._entryKey(0)) {
        setState(_reset);
      }
    });
    try {
      await (step == 1 ? widget.onNext() : widget.onPrevious());
    } catch (_) {
      if (mounted && timer.isActive) _returnToCurrent();
      return;
    }
    if (mounted && timer.isActive && _targetKey == null) _returnToCurrent();
  }

  // A rejected or unconfirmed skip returns to the last confirmed track.
  void _returnToCurrent() {
    setState(_clearRequest);
    _slideTo(0);
  }

  void _clearRequest() {
    _confirmationTimer?.cancel();
    _confirmationTimer = null;
    _targetKey = null;
    _swipeOrigin = null;
  }

  void _reset() {
    _clearRequest();
    _dragDistance = null;
    _offset.value = 0;
  }

  // A nearly completed drag only needs a short settling motion.
  TickerFuture _slideTo(double destination) => _offset.animateTo(
    destination,
    duration: _duration * (destination - _offset.value).abs().clamp(0.45, 1.0),
    curve: Curves.easeOutCubic,
  );

  // Keep the text, artwork and button layout stable throughout the gesture.
  @override
  Widget build(BuildContext context) {
    final source = _swipeOrigin ?? widget;
    return GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: _startDrag,
      onHorizontalDragUpdate: _updateDrag,
      onHorizontalDragEnd: _endDrag,
      onHorizontalDragCancel: _cancelDrag,
      // Flutter also ends accepted drags on pointer cancellation.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerCancel: (_) => _cancelDrag(),
        child: ClipRect(
          child: AnimatedSwitcher(
            duration: _duration,
            child: Stack(
              key: ValueKey(_fadeRevision),
              fit: StackFit.expand,
              children: [
                for (final step in [-1, 0, 1])
                  if (step == 0 || source._entry(step) != null)
                    _buildTrack(source, step),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTrack(MobileTrackSwipe source, int step) {
    final position = step.toDouble();
    // With two tracks on repeat the same neighbour appears on both sides.
    final isDuplicate =
        step == -1 &&
        source.queue.items.length == 2 &&
        source.queue.repeatMode == RepeatMode.all;
    return SlideTransition(
      key: isDuplicate
          ? const ValueKey('repeat-previous')
          : source._entryKey(step),
      position: Tween<Offset>(
        begin: Offset(position, 0),
        end: Offset(position + 1, 0),
      ).animate(_offset),
      child: ExcludeSemantics(
        excluding: step != 0,
        child: RepaintBoundary(
          child: step == 0
              ? source.currentTrack
              : source.previewBuilder(source._entry(step)!),
        ),
      ),
    );
  }

  // Only horizontal motion that won the gesture arena can issue a command.
  void _startDrag(DragStartDetails details) {
    if (_swipeOrigin != null) return;
    _offset.stop();
    _dragDistance = _offset.value;
  }

  void _updateDrag(DragUpdateDetails details) {
    final previous = _dragDistance;
    if (previous == null) return;
    final width = context.size!.width;
    if (width <= 0) return;
    final distance = (previous + details.delta.dx / width).clamp(-1.0, 1.0);
    _dragDistance = distance;
    _offset.value = widget._entry(distance < 0 ? 1 : -1) == null
        ? distance * 0.08
        : distance;
  }

  void _endDrag(DragEndDetails details) {
    final distance = _dragDistance;
    if (distance == null) return;
    _dragDistance = null;
    final velocity = details.primaryVelocity ?? 0;
    final isFling = velocity.abs() >= _flingVelocity;
    if (isFling ? velocity * distance <= 0 : distance.abs() < _commitDistance) {
      _slideTo(0);
      return;
    }
    unawaited(_requestStep(distance < 0 ? 1 : -1));
  }

  void _cancelDrag() {
    if (_dragDistance == null) return;
    _dragDistance = null;
    _slideTo(0);
  }
}
