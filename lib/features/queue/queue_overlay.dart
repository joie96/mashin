import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

typedef QueueOverlayContentBuilder =
    Widget Function(
      ValueChanged<double> onDismissDragUpdate,
      ValueChanged<double> onDismissDragEnd,
    );

class QueueOverlay extends StatefulWidget {
  const QueueOverlay({
    required this.isOpen,
    required this.buildContent,
    this.bottomInset = 0,
    this.maxWidth = double.infinity,
    this.hasTopBorder = false,
    this.allowsDragDismiss = false,
    this.openProgress = 0,
    required this.onClose,
    required this.onAnimationEnd,
    super.key,
  });

  final bool isOpen;
  final QueueOverlayContentBuilder buildContent;
  final double bottomInset;
  final double maxWidth;
  final bool hasTopBorder;
  final bool allowsDragDismiss;
  final double openProgress;
  final VoidCallback onClose;
  final VoidCallback onAnimationEnd;

  /// Public so callers can wait for the close animation before navigating away.
  static const Duration animationDuration = Duration(milliseconds: 260);

  @override
  State<QueueOverlay> createState() => _QueueOverlayState();
}

class _QueueOverlayState extends State<QueueOverlay> {
  static const double _dismissThreshold = 120;
  static const double _dragResistance = 0.92;
  static const Duration _overlayAnimationDuration =
      QueueOverlay.animationDuration;
  double _dragOffset = 0;
  Duration _dragOffsetAnimationDuration = Duration.zero;

  void _handleDismissDragUpdate(double downwardDelta) {
    if (!widget.isOpen || !widget.allowsDragDismiss || downwardDelta <= 0) {
      return;
    }

    setState(() {
      _dragOffsetAnimationDuration = Duration.zero;
      _dragOffset = math.max(0, _dragOffset + downwardDelta * _dragResistance);
    });
  }

  void _handleDismissDragEnd(double primaryVelocity) {
    if (!widget.isOpen || !widget.allowsDragDismiss) {
      return;
    }

    if (_dragOffset <= 0) {
      return;
    }

    if (_dragOffset >= _dismissThreshold || primaryVelocity > 700) {
      setState(() {
        _dragOffsetAnimationDuration = Duration.zero;
      });
      widget.onClose();
      return;
    }

    setState(() {
      _dragOffsetAnimationDuration = _overlayAnimationDuration;
      _dragOffset = 0;
    });
  }

  @override
  void didUpdateWidget(covariant QueueOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isOpen && _dragOffset != 0) {
      _dragOffsetAnimationDuration = Duration.zero;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final double effectiveOpenProgress = widget.isOpen
        ? 1
        : widget.openProgress.clamp(0, 1).toDouble();
    final bool isInteractivelyOpening =
        !widget.isOpen && effectiveOpenProgress > 0;
    final bool interactable = effectiveOpenProgress > 0 || _dragOffset > 0;
    final double panelBottomInset = widget.bottomInset;

    return IgnorePointer(
      ignoring: !interactable,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double viewportHeight = constraints.maxHeight;
          final double panelHeight = (viewportHeight - panelBottomInset)
              .clamp(0, viewportHeight)
              .toDouble();

          return Stack(
            children: <Widget>[
              Positioned.fill(
                bottom: panelBottomInset,
                child: AnimatedOpacity(
                  duration: isInteractivelyOpening
                      ? Duration.zero
                      : _overlayAnimationDuration,
                  curve: Curves.easeOutCubic,
                  opacity: effectiveOpenProgress,
                  child: GestureDetector(
                    onTap: widget.onClose,
                    child: Container(color: Colors.black54),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: panelBottomInset,
                height: panelHeight,
                child: ClipRect(
                  child: AnimatedSlide(
                    duration: isInteractivelyOpening
                        ? Duration.zero
                        : _overlayAnimationDuration,
                    curve: Curves.easeOutCubic,
                    offset: Offset(0, 1 - effectiveOpenProgress),
                    onEnd: () {
                      if (!widget.isOpen && _dragOffset != 0) {
                        setState(() {
                          _dragOffsetAnimationDuration = Duration.zero;
                          _dragOffset = 0;
                        });
                      }
                      widget.onAnimationEnd();
                    },
                    child: AnimatedSlide(
                      duration: _dragOffsetAnimationDuration,
                      curve: Curves.easeOutCubic,
                      offset: Offset(
                        0,
                        panelHeight <= 0 ? 0 : _dragOffset / panelHeight,
                      ),
                      onEnd: () {
                        if (_dragOffsetAnimationDuration != Duration.zero) {
                          setState(() {
                            _dragOffsetAnimationDuration = Duration.zero;
                          });
                        }
                      },
                      child: Center(
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: widget.maxWidth,
                            minHeight: panelHeight,
                            maxHeight: panelHeight,
                          ),
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            border: widget.hasTopBorder
                                ? Border(top: BorderSide(color: colors.border))
                                : null,
                          ),
                          child: widget.buildContent(
                            _handleDismissDragUpdate,
                            _handleDismissDragEnd,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
