import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_theme.dart';

class PlayerPageTv extends StatefulWidget {
  const PlayerPageTv({
    super.key,
    required this.backdrop,
    required this.heading,
    required this.progress,
    required this.controls,
    required this.queue,
    required this.transportFocus,
    required this.onQueueExpanded,
    required this.onQueueCollapsed,
  });

  final Widget backdrop;
  final Widget heading;
  final Widget progress;
  final Widget controls;
  final Widget queue;
  final FocusNode transportFocus;
  final VoidCallback onQueueExpanded;
  final VoidCallback onQueueCollapsed;

  @override
  State<PlayerPageTv> createState() => _PlayerPageTvState();
}

class _PlayerPageTvState extends State<PlayerPageTv> {
  bool _isQueueExpanded = false;

  // Move focus with the panel so D-pad input cannot reach the hidden area.
  void _setQueueExpanded(bool isExpanded) {
    setState(() => _isQueueExpanded = isExpanded);
    if (isExpanded) {
      widget.onQueueExpanded();
    } else {
      widget.onQueueCollapsed();
      widget.transportFocus.requestFocus();
    }
  }

  KeyEventResult _handleDirection(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!_isQueueExpanded && event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _setQueueExpanded(true);
      return KeyEventResult.handled;
    }
    if (_isQueueExpanded && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _setQueueExpanded(false);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return PopScope(
      canPop: !_isQueueExpanded,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isQueueExpanded) _setQueueExpanded(false);
      },
      child: Scaffold(
        body: Focus(
          canRequestFocus: false,
          onKeyEvent: _handleDirection,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final height = constraints.maxHeight;
              final inset = (constraints.maxWidth * 0.067).clamp(16.0, 96.0);
              return Stack(
                children: [
                  Positioned.fill(child: widget.backdrop),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            colors.bgPrimary.withValues(alpha: 0.48),
                            colors.bgPrimary.withValues(alpha: 0.76),
                            colors.bgPrimary,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: height * 0.11,
                    left: inset,
                    right: inset,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: _isQueueExpanded ? 0 : 1,
                      child: ExcludeSemantics(
                        excluding: _isQueueExpanded,
                        child: widget.heading,
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    key: const ValueKey('tv-player-panel'),
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    top: height * (_isQueueExpanded ? 0.09 : 0.59),
                    left: 0,
                    right: 0,
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: inset),
                          child: Column(
                            children: [widget.progress, widget.controls],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Warteschlange',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        widget.queue,
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
