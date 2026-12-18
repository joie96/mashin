import 'package:flutter/material.dart';

enum DesktopPageTransition {
  slideAndFade(Duration(milliseconds: 220), Curves.easeInOutCubic, 50),
  fade(Duration(milliseconds: 140), Curves.easeOut, 0);

  const DesktopPageTransition(this.phaseDuration, this.curve, this.distance);

  final Duration phaseDuration;
  final Curve curve;
  final double distance;
}

typedef _PageFrame = ({double opacity, double dx});

/// The section owns the target index so its controls remain responsive.
/// The pager switches the visible content only at the transparent midpoint.
class DesktopMediaPager extends StatefulWidget {
  const DesktopMediaPager({
    super.key,
    required this.pageIndex,
    required this.pageCount,
    required this.pageBuilder,
    required this.transition,
    this.shouldPrebuildNextPage = false,
  }) : assert(pageIndex >= 0 && pageIndex < pageCount);

  final int pageIndex;
  final int pageCount;
  final DesktopPageTransition transition;
  final Widget Function(int pageIndex) pageBuilder;

  /// Text tiles can prepare their layout offstage. Media-heavy sections warm
  /// adjacent images separately to avoid mounting hidden playback listeners.
  final bool shouldPrebuildNextPage;

  @override
  State<DesktopMediaPager> createState() => _DesktopMediaPagerState();
}

class _DesktopMediaPagerState extends State<DesktopMediaPager>
    with SingleTickerProviderStateMixin {
  static const _PageFrame _rest = (opacity: 1, dx: 0);
  late final AnimationController _progress;
  final _pages = <int, Widget>{};
  late int _visiblePage;
  late int _sourcePage;
  _PageFrame _departure = _rest;

  // A single clock keeps the content swap aligned with the two fade phases.
  @override
  void initState() {
    super.initState();
    _sourcePage = _visiblePage = widget.pageIndex;
    _progress = AnimationController(vsync: this, value: 1)
      ..addListener(_onProgressChanged);
  }

  @override
  void didUpdateWidget(covariant DesktopMediaPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pageCount != oldWidget.pageCount ||
        widget.transition != oldWidget.transition ||
        MediaQuery.disableAnimationsOf(context)) {
      _pages.clear();
      _sourcePage = _visiblePage = widget.pageIndex;
      _departure = _rest;
      _progress.value = 1;
    } else if (widget.pageIndex == oldWidget.pageIndex) {
      _pages.clear();
    } else {
      _changeTarget(oldWidget.pageIndex);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  // Repeated clicks can redirect a pending swap without restarting the exit.
  void _changeTarget(int previousTarget) {
    _pages.remove(widget.pageIndex);
    final direction = (widget.pageIndex - _visiblePage).sign;
    if (_visiblePage != previousTarget &&
        direction == (previousTarget - _visiblePage).sign) {
      return;
    }
    _departure = _frame(previousTarget);
    _sourcePage = _visiblePage;
    _progress.duration =
        widget.transition.phaseDuration * (direction == 0 ? 1 : 2);
    _progress.forward(from: 0);
  }

  // Reversing before the swap restores the current page from its exact pose.
  _PageFrame _frame(int target) {
    final t = _progress.value;
    if (t == 1) return _rest;
    final style = widget.transition;
    final travel = (target - _sourcePage).sign * style.distance;
    if (_sourcePage != target && t >= 0.5) {
      final opacity = style.curve.transform(t * 2 - 1);
      return (opacity: opacity, dx: travel * (1 - opacity));
    }
    final isReturning = _sourcePage == target;
    final fraction = style.curve.transform(isReturning ? t : t * 2);
    final endOpacity = isReturning ? 1.0 : 0.0;
    return (
      opacity:
          _departure.opacity + (endOpacity - _departure.opacity) * fraction,
      dx: _departure.dx + (-travel - _departure.dx) * fraction,
    );
  }

  void _onProgressChanged() {
    final page = _progress.value < 0.5 ? _sourcePage : widget.pageIndex;
    if (page != _visiblePage || !_progress.isAnimating) {
      setState(() => _visiblePage = page);
    }
  }

  // Prepare the destination during the exit. At rest only text tiles retain
  // an extra page, while image-heavy controls use their artwork preloader.
  int? get _preparedPage {
    if (_visiblePage != widget.pageIndex) return widget.pageIndex;
    if (!widget.shouldPrebuildNextPage || _progress.isAnimating) return null;
    final next = _visiblePage + 1;
    return next < widget.pageCount ? next : null;
  }

  @override
  Widget build(BuildContext context) {
    final prepared = _preparedPage;
    _pages.removeWhere(
      (index, _) => index != _visiblePage && index != prepared,
    );
    return ClipRect(
      child: IgnorePointer(
        ignoring: _progress.isAnimating,
        child: AnimatedBuilder(
          animation: _progress,
          builder: (context, child) {
            final frame = _frame(widget.pageIndex);
            return Opacity(
              opacity: frame.opacity,
              child: widget.transition == DesktopPageTransition.fade
                  ? child
                  : Transform.translate(
                      offset: Offset(frame.dx, 0),
                      child: child,
                    ),
            );
          },
          child: Stack(
            alignment: Alignment.topLeft,
            fit: StackFit.passthrough,
            children: [
              _buildPage(_visiblePage),
              if (prepared != null) _buildPage(prepared),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPage(int index) {
    final isOffstage = index != _visiblePage;
    return Offstage(
      key: ValueKey(index),
      offstage: isOffstage,
      child: ExcludeFocus(
        excluding: isOffstage,
        child: RepaintBoundary(
          child: _pages[index] ??= widget.pageBuilder(index),
        ),
      ),
    );
  }
}
