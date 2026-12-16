import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';

class PageHeadingMobile extends StatelessWidget {
  const PageHeadingMobile({super.key, required this.title, required this.status});

  final String title;
  final Widget status;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      status,
    ],
  );
}

/// Reserves one slot in the page header, including during retries.
class PageLoadStatus extends StatefulWidget {
  const PageLoadStatus({
    super.key,
    required this.isLoading,
    required this.hasLoadError,
    this.isTv = false,
    this.hasBackdrop = false,
  });

  final bool isLoading;
  final bool hasLoadError;
  final bool isTv;
  final bool hasBackdrop;

  @override
  State<PageLoadStatus> createState() => _PageLoadStatusState();
}

class _PageLoadStatusState extends State<PageLoadStatus> {
  Timer? _delay;
  bool _isVisible = false;

  // Only delay the indicator, never delivery of cached media.
  @override
  void initState() {
    super.initState();
    _updateVisibility();
  }

  @override
  void didUpdateWidget(PageLoadStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLoading != widget.isLoading) _updateVisibility();
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  void _updateVisibility() {
    _delay?.cancel();
    _isVisible = false;
    if (widget.isLoading) {
      _delay = Timer(const Duration(milliseconds: 300), () {
        setState(() => _isVisible = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.mashinColors.accent;
    const message = 'Daten konnten nicht geladen werden';
    Widget? indicator;
    if (_isVisible) {
      indicator = SizedBox.square(
        dimension: widget.isTv ? 22 : 16,
        child: CircularProgressIndicator(
          strokeWidth: widget.isTv ? 3 : 2,
          color: accent,
          backgroundColor: Colors.transparent,
          semanticsLabel: 'Daten werden geladen',
        ),
      );
    } else if (widget.hasLoadError && !widget.isLoading) {
      final icon = Icon(
        Icons.cloud_off_outlined,
        size: widget.isTv ? 26 : 20,
        color: accent,
      );
      indicator = widget.isTv
          ? Semantics(label: message, liveRegion: true, child: icon)
          : Tooltip(message: message, child: icon);
      if (widget.hasBackdrop) {
        indicator = DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.mashinColors.bgPrimary.withValues(alpha: 0.9),
          ),
          child: Center(child: indicator),
        );
      }
    }
    return SizedBox.square(
      dimension: (widget.isTv ? 32 : 24) + (widget.hasBackdrop ? 8.0 : 0.0),
      child: Center(child: indicator),
    );
  }
}