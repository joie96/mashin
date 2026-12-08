import 'dart:async';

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
  static const _inactivityDelay = Duration(minutes: 5);
  final _progressFocus = FocusNode(debugLabel: 'TV player progress group');
  Timer? _inactivityTimer;
  LogicalKeyboardKey? _wakeKey;
  bool _isCurrentRoute = false;
  bool _isBackdropOnly = false;
  bool _isQueueExpanded = false;

  // Only the foreground player route owns the timeout and remote input.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrentRoute = ModalRoute.isCurrentOf(context) ?? true;
    if (_isCurrentRoute == isCurrentRoute) return;
    _isCurrentRoute = isCurrentRoute;
    _restartInactivityTimer();
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handlePlayerKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_handlePlayerKey);
    _inactivityTimer?.cancel();
    _progressFocus.dispose();
    super.dispose();
  }

  void _restartInactivityTimer() {
    _inactivityTimer?.cancel();
    if (_isCurrentRoute && !_isBackdropOnly) {
      _inactivityTimer = Timer(_inactivityDelay, _showBackdropOnly);
    }
  }

  void _showBackdropOnly() {
    _inactivityTimer?.cancel();
    if (_isQueueExpanded) widget.onQueueCollapsed();
    setState(() {
      _isQueueExpanded = false;
      _isBackdropOnly = true;
    });
  }

  void _restorePlayerControls() {
    setState(() => _isBackdropOnly = false);
    _restartInactivityTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isCurrentRoute && !_isBackdropOnly) {
        widget.transportFocus.requestFocus();
      }
    });
  }

  KeyEventResult _handlePlayerKey(KeyEvent event) {
    if (!_isCurrentRoute) return KeyEventResult.ignored;
    if (_wakeKey == event.logicalKey) {
      if (event is KeyUpEvent) _wakeKey = null;
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (_isBackdropOnly) {
      if (event is! KeyDownEvent) return KeyEventResult.handled;
      _wakeKey = event.logicalKey;
      _restorePlayerControls();
      return KeyEventResult.handled;
    }
    _restartInactivityTimer();
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.arrowUp &&
        _progressFocus.hasFocus) {
      _showBackdropOnly();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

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
      canPop: !_isQueueExpanded && !_isBackdropOnly,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isBackdropOnly) {
          _restorePlayerControls();
        } else if (_isQueueExpanded) {
          _restartInactivityTimer();
          _setQueueExpanded(false);
        }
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
                  if (!_isBackdropOnly)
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
                  if (!_isBackdropOnly)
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
                  if (!_isBackdropOnly)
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
                              children: [
                                Focus(
                                  focusNode: _progressFocus,
                                  canRequestFocus: false,
                                  child: widget.progress,
                                ),
                                widget.controls,
                              ],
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
