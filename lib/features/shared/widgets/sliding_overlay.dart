import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';

typedef SlidingOverlayContentBuilder =
    Widget Function(
      ValueChanged<double> onDismissDragUpdate,
      ValueChanged<double> onDismissDragEnd,
    );

/// The shell owns the opening gesture. The mounted panel owns dismissal
/// until the closing animation releases its content through OverlayLifecycle.
class SlidingOverlay extends StatefulWidget {
  const SlidingOverlay({
    super.key,
    required this.isOpen,
    required this.buildContent,
    required this.onClose,
    required this.onAnimationEnd,
    this.openProgress,
    this.dismissThreshold,
    this.bottomInset = 0,
    this.maxWidth = double.infinity,
    this.hasTopBorder = false,
  });

  static const animationDuration = Duration(milliseconds: 260);
  final bool isOpen;
  final SlidingOverlayContentBuilder buildContent;
  final VoidCallback onClose;
  final VoidCallback onAnimationEnd;
  final ValueListenable<double>? openProgress;
  final double? dismissThreshold;
  final double bottomInset;
  final double maxWidth;
  final bool hasTopBorder;

  @override
  State<SlidingOverlay> createState() => _SlidingOverlayState();
}

class _SlidingOverlayState extends State<SlidingOverlay> {
  final _dismissOffset = ValueNotifier<double>(0);

  @override
  void dispose() {
    _dismissOffset.dispose();
    super.dispose();
  }

  // Keep the content outside the listeners that move it on every drag frame.
  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final content = Center(
      child: Container(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        height: double.infinity,
        width: double.infinity,
        decoration: BoxDecoration(
          color: colors.bgSecondary,
          border: widget.hasTopBorder
              ? Border(top: BorderSide(color: colors.border))
              : null,
        ),
        child: widget.buildContent(_updateDismissDrag, _endDismissDrag),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomInset),
      child: LayoutBuilder(
        builder: (context, constraints) => ListenableBuilder(
          listenable: Listenable.merge([widget.openProgress, _dismissOffset]),
          child: content,
          builder: (context, child) =>
              _buildTransition(constraints.maxHeight, child!),
        ),
      ),
    );
  }

  Widget _buildTransition(double height, Widget content) {
    final progress = widget.isOpen ? 1.0 : widget.openProgress?.value ?? 0.0;
    final duration = !widget.isOpen && progress > 0
        ? Duration.zero
        : SlidingOverlay.animationDuration;
    final offset = _dismissOffset.value;
    return IgnorePointer(
      ignoring: progress == 0,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedOpacity(
            duration: duration,
            curve: Curves.easeOutCubic,
            opacity: progress,
            child: GestureDetector(
              onTap: widget.onClose,
              child: const ColoredBox(color: Colors.black54),
            ),
          ),
          ClipRect(
            child: AnimatedSlide(
              duration: duration,
              curve: Curves.easeOutCubic,
              offset: Offset(0, 1 - progress),
              onEnd: _finishTransition,
              child: AnimatedSlide(
                duration: offset == 0 && widget.isOpen
                    ? SlidingOverlay.animationDuration
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                offset: Offset(0, height > 0 ? offset / height : 0),
                child: content,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Upward corrections undo only the corresponding portion of the pull.
  void _updateDismissDrag(double delta) {
    if (!widget.isOpen || widget.dismissThreshold == null) return;
    _dismissOffset.value = (_dismissOffset.value + delta * 0.92).clamp(
      0.0,
      double.infinity,
    );
  }

  void _endDismissDrag(double velocity) {
    final threshold = widget.dismissThreshold;
    if (!widget.isOpen || threshold == null || _dismissOffset.value == 0) {
      return;
    }
    if (_dismissOffset.value >= threshold || velocity > 700) {
      widget.onClose();
    } else {
      _dismissOffset.value = 0;
    }
  }

  void _finishTransition() {
    if (!widget.isOpen) _dismissOffset.value = 0;
    widget.onAnimationEnd();
  }
}
