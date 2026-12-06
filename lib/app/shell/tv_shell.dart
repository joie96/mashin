import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/shared/widgets/media_section_tv.dart';
import '../theme/app_theme.dart';

enum TvDestination {
  home('Home', Icons.home_outlined),
  explore('Entdecken', Icons.explore_outlined),
  favorites('Favoriten', Icons.favorite_border),
  playlists('Playlists', Icons.queue_music),
  search('Suche', Icons.search),
  settings('Einstellungen', Icons.settings_outlined);

  const TvDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}

class TvShell extends StatefulWidget {
  const TvShell({super.key, required this.buildPage});

  final Widget Function(TvDestination destination) buildPage;

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  static const double _collapsedRailWidth = 54;
  static const double _expandedRailWidth = 164;
  static const double _contentGap = 16;

  final _content = FocusScopeNode(debugLabel: 'TV content');
  final _navigation = [
    for (final destination in TvDestination.values)
      FocusNode(debugLabel: destination.label),
  ];
  final _pages = {
    TvDestination.home: FocusScopeNode(debugLabel: 'TV Home content'),
  };
  final _lastPageFocus = <TvDestination, FocusNode>{};
  TvDestination _destination = TvDestination.home;
  bool _isNavigationExpanded = false;

  @override
  void dispose() {
    _content.dispose();
    for (final page in _pages.values) {
      page.dispose();
    }
    for (final node in _navigation) {
      node.dispose();
    }
    super.dispose();
  }

  void _activate(TvDestination destination) {
    _rememberContentFocus();
    setState(() {
      _pages.putIfAbsent(
        destination,
        () => FocusScopeNode(debugLabel: 'TV ${destination.label} content'),
      );
      _destination = destination;
      _isNavigationExpanded = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _destination != destination) return;
      _focusContent();
    });
  }

  void _focusNavigation() {
    _rememberContentFocus();
    setState(() => _isNavigationExpanded = true);
    _navigation[_destination.index].requestFocus();
  }

  void _focusContent() {
    final page = _pages[_destination]!;
    final lastFocus = _lastPageFocus[_destination];
    if (lastFocus != null &&
        lastFocus.canRequestFocus &&
        lastFocus.ancestors.contains(page)) {
      lastFocus.requestFocus();
    } else {
      final ordered = ReadingOrderTraversalPolicy().sortDescendants(
        page.traversalDescendants,
        page,
      );
      (ordered.firstOrNull ?? page).requestFocus();
    }
  }

  void _rememberContentFocus() {
    final focused = FocusManager.instance.primaryFocus;
    if (focused != null && focused.ancestors.contains(_pages[_destination])) {
      _lastPageFocus[_destination] = focused;
    }
  }

  bool get _hasReadOnlyPage => switch (_destination) {
    TvDestination.explore ||
    TvDestination.favorites ||
    TvDestination.playlists => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SafeArea(
            right: false,
            minimum: const EdgeInsets.only(left: 20, top: 12, bottom: 12),
            child: AnimatedContainer(
              key: const ValueKey('tv-navigation-rail'),
              width: _isNavigationExpanded
                  ? _expandedRailWidth
                  : _collapsedRailWidth,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: _isNavigationExpanded
                    ? colors.bgSecondary
                    : colors.bgPrimary,
              ),
              child: FocusTraversalGroup(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final extent = (constraints.maxHeight / 7).clamp(
                      32.0,
                      56.0,
                    );
                    return Column(
                      children: [
                        for (final destination in TvDestination.values) ...[
                          if (destination == TvDestination.settings)
                            const Spacer(),
                          SizedBox(
                            width: double.infinity,
                            height: extent,
                            child: Focus(
                              canRequestFocus: false,
                              onKeyEvent: (_, event) {
                                if (event is KeyUpEvent) {
                                  return KeyEventResult.ignored;
                                }
                                if (event.logicalKey ==
                                    LogicalKeyboardKey.arrowRight) {
                                  if (event is KeyDownEvent) {
                                    _activate(destination);
                                  }
                                  return KeyEventResult.handled;
                                }
                                final target = switch (event.logicalKey) {
                                  LogicalKeyboardKey.arrowUp =>
                                    destination.index - 1,
                                  LogicalKeyboardKey.arrowDown =>
                                    destination.index + 1,
                                  _ => null,
                                };
                                if (target == null) {
                                  return KeyEventResult.ignored;
                                }
                                if (target >= 0 &&
                                    target < _navigation.length) {
                                  _navigation[target].requestFocus();
                                }
                                return KeyEventResult.handled;
                              },
                              child: TextButton(
                                key: ValueKey(destination),
                                autofocus: destination == TvDestination.home,
                                focusNode: _navigation[destination.index],
                                onPressed: () => _activate(destination),
                                style: ButtonStyle(
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.zero,
                                  ),
                                  foregroundColor:
                                      WidgetStateProperty.resolveWith(
                                        (states) => destination == _destination
                                            ? colors.onAccent
                                            : states.contains(
                                                WidgetState.focused,
                                              )
                                            ? colors.bgPrimary
                                            : colors.textPrimary,
                                      ),
                                  backgroundColor:
                                      WidgetStateProperty.resolveWith(
                                        (states) => destination == _destination
                                            ? colors.accent
                                            : states.contains(
                                                WidgetState.focused,
                                              )
                                            ? colors.textPrimary
                                            : Colors.transparent,
                                      ),
                                  side: WidgetStateProperty.resolveWith(
                                    (states) =>
                                        destination == _destination &&
                                            states.contains(WidgetState.focused)
                                        ? BorderSide(
                                            color: colors.onAccent,
                                            width: 2,
                                          )
                                        : BorderSide.none,
                                  ),
                                ),
                                child: Semantics(
                                  label: destination.label,
                                  selected: destination == _destination,
                                  excludeSemantics: true,
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: _collapsedRailWidth,
                                        child: Icon(destination.icon),
                                      ),
                                      Expanded(
                                        child: AnimatedOpacity(
                                          opacity: _isNavigationExpanded
                                              ? 1
                                              : 0,
                                          duration: const Duration(
                                            milliseconds: 140,
                                          ),
                                          child: Text(
                                            destination.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.clip,
                                            softWrap: false,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(width: _contentGap),
          Expanded(
            child: NotificationListener<TvShelfStartNotification>(
              onNotification: (_) {
                _focusNavigation();
                return true;
              },
              child: _buildContent(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() => FocusScope(
    node: _content,
    onKeyEvent: (_, event) {
      if (!_hasReadOnlyPage ||
          event is! KeyDownEvent ||
          event.logicalKey != LogicalKeyboardKey.arrowLeft) {
        return KeyEventResult.ignored;
      }
      _focusNavigation();
      return KeyEventResult.handled;
    },
    child: ListenableBuilder(
      listenable: _content,
      builder: (context, child) => PopScope<void>(
        canPop: !_content.hasFocus && _destination == TvDestination.home,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _focusNavigation();
          if (!_content.hasFocus && _destination != TvDestination.home) {
            setState(() => _destination = TvDestination.home);
            _navigation[TvDestination.home.index].requestFocus();
          }
        },
        child: child!,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final MapEntry(key: destination, value: page) in _pages.entries)
            Visibility(
              key: ValueKey(destination),
              visible: _destination == destination,
              maintainState: true,
              child: FocusScope(
                node: page,
                child: widget.buildPage(destination),
              ),
            ),
        ],
      ),
    ),
  );
}
