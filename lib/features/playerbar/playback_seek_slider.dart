import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/core_events.dart';
import '../core/core_models.dart';

/// Restricts position and buffer updates to the rendered progress controls.
class PlaybackProgressBuilder extends StatelessWidget {
  const PlaybackProgressBuilder({
    super.key,
    required this.coreEvents,
    required this.builder,
  });

  final MashinCoreBridgeEvents coreEvents;
  final Widget Function(BuildContext context, PlayerState playerState) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: coreEvents.playbackProgressChanges,
    builder: (context, child) =>
        builder(context, coreEvents.mediaSessionState.playerState),
  );
}

class PlaybackSeekSlider extends StatefulWidget {
  const PlaybackSeekSlider({
    super.key,
    required this.value,
    required this.max,
    required this.enabled,
    required this.onSeek,
    this.min = 0,
    this.displayValue,
    this.bufferedValue,
    this.keyboardSeekDelay,
  });

  final double value;
  final double min;
  final double max;
  final double? displayValue;
  final double? bufferedValue;
  final bool enabled;
  final Future<void> Function(double) onSeek;
  final Duration? keyboardSeekDelay;

  @override
  State<PlaybackSeekSlider> createState() => _PlaybackSeekSliderState();
}

class _PlaybackSeekSliderState extends State<PlaybackSeekSlider> {
  late final _keyboardFocus = FocusNode(onKeyEvent: _handleSeekKey);
  double? _dragValue;
  double? _keyboardTarget;
  Timer? _keyboardSeekTimer;

  @override
  void didUpdateWidget(covariant PlaybackSeekSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || widget.keyboardSeekDelay == null) {
      _cancelKeyboardSeek();
    }
  }

  @override
  void dispose() {
    _cancelKeyboardSeek();
    _keyboardFocus.dispose();
    super.dispose();
  }

  // Keep repeated remote steps independent of the last Core position.
  KeyEventResult _handleSeekKey(FocusNode node, KeyEvent event) {
    final delay = widget.keyboardSeekDelay;
    if (!widget.enabled ||
        delay == null ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      node.focusInDirection(TraversalDirection.down);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      node.focusInDirection(TraversalDirection.up);
      return KeyEventResult.handled;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    final sign = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final previous = _keyboardTarget ?? widget.value;
    final next = (previous + 5 * direction * sign)
      .clamp(widget.min, widget.max);
    if (next == previous) return KeyEventResult.handled;
    setState(() => _keyboardTarget = next);
    _keyboardSeekTimer?.cancel();
    late final Timer timer;
    timer = Timer(delay, () async {
      try {
        await widget.onSeek(next.clamp(widget.min, widget.max));
      } finally {
        if (mounted && identical(_keyboardSeekTimer, timer)) {
          setState(_cancelKeyboardSeek);
        }
      }
    });
    _keyboardSeekTimer = timer;
    return KeyEventResult.handled;
  }

  void _cancelKeyboardSeek() {
    _keyboardSeekTimer?.cancel();
    _keyboardSeekTimer = null;
    _keyboardTarget = null;
  }

  // Drag previews stay local; playback commands are sent only on release.
  @override
  Widget build(BuildContext context) {
    final double value =
      (_dragValue ?? _keyboardTarget ?? widget.displayValue ?? widget.value)
        .clamp(widget.min, widget.max)
        .toDouble();
    final double? bufferedValue = widget.bufferedValue
        ?.clamp(widget.min, widget.max)
        .toDouble();

    return Slider(
      focusNode: widget.keyboardSeekDelay == null ? null : _keyboardFocus,
      value: value,
      min: widget.min,
      max: widget.max,
      secondaryTrackValue:
          widget.enabled && bufferedValue != null && bufferedValue > value
          ? bufferedValue
          : null,
      secondaryActiveColor: Theme.of(
        context,
      ).colorScheme.onSurface.withValues(alpha: 0.18),
      padding: EdgeInsets.zero,
        onChangeStart: widget.enabled && _keyboardTarget != null
          ? (_) => setState(_cancelKeyboardSeek)
          : null,
      onChanged: widget.enabled
          ? (double next) => setState(() => _dragValue = next)
          : null,
      onChangeEnd: widget.enabled
          ? (double next) {
              setState(() => _dragValue = null);
              unawaited(widget.onSeek(next));
            }
          : null,
    );
  }
}
