import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/shared/detail_page_lifecycle.dart';
import '../../features/shared/widgets/media_section_tv.dart';
import '../theme/app_theme.dart';

enum TvDestination {
  home('Home', Icons.home_outlined, Icons.home),
  explore('Entdecken', Icons.explore_outlined, Icons.explore),
  favorites('Favoriten', Icons.favorite_border_outlined, Icons.favorite),
  playlists('Playlists', Icons.queue_music_outlined, Icons.queue_music),
  search('Suche', Icons.search_outlined, Icons.search),
  settings('Einstellungen', Icons.settings_outlined, Icons.settings);

  const TvDestination(this.label, this.icon, this.activeIcon);

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class TvShell extends StatefulWidget {
  const TvShell({super.key, required this.buildPage, this.buildNowPlaying});

  final Widget Function(TvDestination destination) buildPage;
  final Widget Function(bool isExpanded, double coverSlotWidth)?
  buildNowPlaying;

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> with SingleTickerProviderStateMixin {
  static const double _collapsedRailWidth = 74;
  static const double _expandedRailWidth = 184;
  static const double _railHorizontalPadding = 10;
  static const double _railButtonInset = 4;
  static const double _railIconSlotWidth =
      _collapsedRailWidth - 2 * (_railHorizontalPadding + _railButtonInset);
  static const double _railIconSize = 26;
  static const double _contentGap = 16;
  static const _railAnimationDuration = Duration(milliseconds: 240);

  final _isNavigationExpanded = ValueNotifier(false);
  late final _railAnimation = AnimationController(
    vsync: this,
    duration: _railAnimationDuration,
  );
  late final _railDisplacement = _railAnimation
      .drive(CurveTween(curve: Curves.easeInOutCubic))
      .drive(
        Tween<double>(begin: 0, end: _expandedRailWidth - _collapsedRailWidth),
      );
  final _content = FocusScopeNode(debugLabel: 'TV content');
  final _nowPlaying = FocusNode(debugLabel: 'TV now playing');
  final _contentNavigator = GlobalKey<NavigatorState>();
  final _navigation = [
    for (final destination in TvDestination.values)
      FocusNode(debugLabel: destination.label),
  ];
  final _pages = {
    TvDestination.home: FocusScopeNode(debugLabel: 'TV Home content'),
  };
  final _pageContents = <TvDestination, Widget>{};
  final _lastPageFocus = <TvDestination, FocusNode>{};
  FocusNode? _lastDetailFocus;
  TvDestination _destination = TvDestination.home;
  final _canPopContent = ValueNotifier(false);
  late final _backState = Listenable.merge([_content, _canPopContent]);

  // Menu switches preserve page widgets. A new session builder can update them.
  @override
  void initState() {
    super.initState();
    _scheduleContentFocus(_destination);
  }

  @override
  void didUpdateWidget(TvShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.buildPage != oldWidget.buildPage) _pageContents.clear();
  }

  @override
  void dispose() {
    _railAnimation.dispose();
    _isNavigationExpanded.dispose();
    _canPopContent.dispose();
    _content.dispose();
    _nowPlaying.dispose();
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
    _contentNavigator.currentState?.popUntil((route) => route.isFirst);
    _lastDetailFocus = null;
    setState(() {
      _pages.putIfAbsent(
        destination,
        () => FocusScopeNode(debugLabel: 'TV ${destination.label} content'),
      );
      _destination = destination;
    });
    _setNavigationExpanded(false);
    _scheduleContentFocus(destination, fromStart: true);
  }

  void _scheduleContentFocus(
    TvDestination destination, {
    bool fromStart = false,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _destination != destination) return;
      if (fromStart && TvPage.focusFromStart(_pages[destination]!)) return;
      _focusContent();
    });
  }

  void _focusNavigation() {
    _rememberContentFocus();
    _setNavigationExpanded(true);
    _navigation[_destination.index].requestFocus();
  }

  void _returnToContent() {
    _setNavigationExpanded(false);
    _focusContent();
  }

  void _setNavigationExpanded(bool isExpanded) {
    if (_isNavigationExpanded.value == isExpanded) return;
    _isNavigationExpanded.value = isExpanded;
    if (isExpanded) {
      _railAnimation.forward();
    } else {
      _railAnimation.reverse();
    }
  }

  void _focusContent() {
    if (_contentNavigator.currentState?.canPop() ?? false) {
      final lastFocus = _lastDetailFocus;
      if (lastFocus != null &&
          lastFocus.canRequestFocus &&
          lastFocus.ancestors.contains(_content)) {
        lastFocus.requestFocus();
      } else {
        _content.requestFocus();
      }
      return;
    }
    final page = _pages[_destination]!;
    final lastFocus = _lastPageFocus[_destination];
    if (lastFocus != null &&
        lastFocus.canRequestFocus &&
        !lastFocus.skipTraversal &&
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
    } else if (focused != null && focused.ancestors.contains(_content)) {
      _lastDetailFocus = focused;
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
      body: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              left: MediaQuery.paddingOf(context).left + _collapsedRailWidth,
              child: AnimatedBuilder(
                animation: _railDisplacement,
                builder: (context, child) => Transform.translate(
                  offset: Offset(_railDisplacement.value, 0),
                  child: child,
                ),
                child: RepaintBoundary(
                  child: NotificationListener<TvShelfStartNotification>(
                    onNotification: (_) {
                      _focusNavigation();
                      return true;
                    },
                    child: _buildContent(),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: SafeArea(
                right: false,
                minimum: const EdgeInsets.symmetric(vertical: 12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final extent = (constraints.maxHeight / 7).clamp(
                      32.0,
                      56.0,
                    );
                    return ValueListenableBuilder<bool>(
                      valueListenable: _isNavigationExpanded,
                      builder: (context, isNavigationExpanded, _) => AnimatedBuilder(
                        animation: _railDisplacement,
                        builder: (context, child) => SizedBox(
                          key: const ValueKey('tv-navigation-rail'),
                          width: _collapsedRailWidth + _railDisplacement.value,
                          child: child,
                        ),
                        child: AnimatedContainer(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _railHorizontalPadding,
                          ),
                          duration: _railAnimationDuration,
                          curve: Curves.easeInOutCubic,
                          clipBehavior: Clip.hardEdge,
                          decoration: BoxDecoration(
                            color: isNavigationExpanded
                                ? colors.bgSecondary
                                : colors.bgPrimary,
                          ),
                          foregroundDecoration: BoxDecoration(
                            border: Border(
                              right: BorderSide(
                                color: colors.border.withValues(alpha: 0.15),
                              ),
                            ),
                          ),
                          child: FocusTraversalGroup(
                            child: Column(
                              children: [
                                for (final destination
                                    in TvDestination.values) ...[
                                  if (destination ==
                                      TvDestination.settings) ...[
                                    const Spacer(),
                                    if (widget.buildNowPlaying
                                        case final buildEntry?)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: _railButtonInset,
                                        ),
                                        child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxHeight: extent,
                                          ),
                                          child: Focus(
                                            focusNode: _nowPlaying,
                                            canRequestFocus: false,
                                            onKeyEvent: (_, event) {
                                              if (event is KeyUpEvent) {
                                                return KeyEventResult.ignored;
                                              }
                                              switch (event.logicalKey) {
                                                case LogicalKeyboardKey.arrowUp:
                                                  _navigation[TvDestination
                                                          .search
                                                          .index]
                                                      .requestFocus();
                                                case LogicalKeyboardKey
                                                    .arrowDown:
                                                  _navigation[TvDestination
                                                          .settings
                                                          .index]
                                                      .requestFocus();
                                                case LogicalKeyboardKey
                                                    .arrowRight:
                                                  if (event is KeyDownEvent) {
                                                    _returnToContent();
                                                  }
                                                default:
                                                  return KeyEventResult.ignored;
                                              }
                                              return KeyEventResult.handled;
                                            },
                                            child: buildEntry(
                                              isNavigationExpanded,
                                              _railIconSlotWidth,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                  SizedBox(
                                    width: double.infinity,
                                    height: extent,
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: _railButtonInset,
                                        vertical: extent > _railIconSlotWidth
                                            ? (extent - _railIconSlotWidth) / 2
                                            : 0,
                                      ),
                                      child: Focus(
                                        canRequestFocus: false,
                                        onKeyEvent: (_, event) {
                                          if (event is KeyUpEvent) {
                                            return KeyEventResult.ignored;
                                          }
                                          if (event.logicalKey ==
                                              LogicalKeyboardKey.arrowRight) {
                                            if (event is KeyDownEvent) {
                                              _returnToContent();
                                            }
                                            return KeyEventResult.handled;
                                          }
                                          final target =
                                              switch (event.logicalKey) {
                                                LogicalKeyboardKey.arrowUp =>
                                                  destination.index - 1,
                                                LogicalKeyboardKey.arrowDown =>
                                                  destination.index + 1,
                                                _ => null,
                                              };
                                          if (target == null) {
                                            return KeyEventResult.ignored;
                                          }
                                          final crossesPlayer =
                                              (destination ==
                                                      TvDestination.search &&
                                                  target ==
                                                      TvDestination
                                                          .settings
                                                          .index) ||
                                              (destination ==
                                                      TvDestination.settings &&
                                                  target ==
                                                      TvDestination
                                                          .search
                                                          .index);
                                          final player = crossesPlayer
                                              ? _nowPlaying
                                                    .traversalDescendants
                                                    .firstOrNull
                                              : null;
                                          if (player != null) {
                                            player.requestFocus();
                                          } else if (target >= 0 &&
                                              target < _navigation.length) {
                                            _navigation[target].requestFocus();
                                          }
                                          return KeyEventResult.handled;
                                        },
                                        child: TextButton(
                                          key: ValueKey(destination),
                                          focusNode:
                                              _navigation[destination.index],
                                          onPressed: () =>
                                              _activate(destination),
                                          style: ButtonStyle(
                                            padding:
                                                const WidgetStatePropertyAll(
                                                  EdgeInsets.zero,
                                                ),
                                            foregroundColor:
                                                WidgetStateProperty.resolveWith(
                                                  (states) =>
                                                      destination ==
                                                          _destination
                                                      ? colors.onSelection
                                                      : states.contains(
                                                          WidgetState.focused,
                                                        )
                                                      ? colors.bgPrimary
                                                      : colors.textSecondary,
                                                ),
                                            backgroundColor:
                                                WidgetStateProperty.resolveWith(
                                                  (states) =>
                                                      destination ==
                                                          _destination
                                                      ? colors.selection
                                                      : states.contains(
                                                          WidgetState.focused,
                                                        )
                                                      ? colors.textPrimary
                                                      : Colors.transparent,
                                                ),
                                            side:
                                                WidgetStateProperty.resolveWith(
                                                  (states) =>
                                                      destination ==
                                                              _destination &&
                                                          states.contains(
                                                            WidgetState.focused,
                                                          )
                                                      ? BorderSide(
                                                          color: colors
                                                              .onSelection,
                                                          width: 2,
                                                        )
                                                      : BorderSide.none,
                                                ),
                                          ),
                                          child: Semantics(
                                            label: destination.label,
                                            selected:
                                                destination == _destination,
                                            excludeSemantics: true,
                                            child: Row(
                                              children: [
                                                SizedBox(
                                                  width: _railIconSlotWidth,
                                                  child: AnimatedSwitcher(
                                                    duration: const Duration(
                                                      milliseconds: 180,
                                                    ),
                                                    switchInCurve:
                                                        Curves.easeOutCubic,
                                                    switchOutCurve:
                                                        Curves.easeInCubic,
                                                    transitionBuilder:
                                                        (
                                                          child,
                                                          animation,
                                                        ) => FadeTransition(
                                                          opacity: animation,
                                                          child:
                                                              ScaleTransition(
                                                                scale:
                                                                    animation,
                                                                child: child,
                                                              ),
                                                        ),
                                                    child: Icon(
                                                      destination ==
                                                              _destination
                                                          ? destination
                                                                .activeIcon
                                                          : destination.icon,
                                                      key: ValueKey(
                                                        destination ==
                                                            _destination,
                                                      ),
                                                      size: _railIconSize,
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: AnimatedOpacity(
                                                    opacity:
                                                        isNavigationExpanded
                                                        ? 1
                                                        : 0,
                                                    duration: const Duration(
                                                      milliseconds: 140,
                                                    ),
                                                    child: Text(
                                                      destination.label,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.clip,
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
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Only the outer back handler observes route notifications. Rebuilding the
  // nested Navigator here would publish another notification after each frame.
  Widget _buildContent() => FocusScope(
    node: _content,
    onKeyEvent: (_, event) {
      if ((!_hasReadOnlyPage && !_canPopContent.value) ||
          event is! KeyDownEvent ||
          event.logicalKey != LogicalKeyboardKey.arrowLeft) {
        return KeyEventResult.ignored;
      }
      _focusNavigation();
      return KeyEventResult.handled;
    },
    child: ListenableBuilder(
      listenable: _backState,
      builder: (context, child) => PopScope<void>(
        canPop:
            !_canPopContent.value &&
            !_content.hasFocus &&
            _destination == TvDestination.home,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_contentNavigator.currentState case final navigator?
              when _canPopContent.value || navigator.canPop()) {
            final shouldRestoreContent = !_content.hasFocus;
            navigator.maybePop().then((_) {
              if (!mounted) return;
              if (shouldRestoreContent) _returnToContent();
            });
            return;
          }
          _focusNavigation();
          if (!_content.hasFocus && _destination != TvDestination.home) {
            setState(() => _destination = TvDestination.home);
            _navigation[TvDestination.home.index].requestFocus();
          }
        },
        child: child!,
      ),
      child: NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          _canPopContent.value = notification.canHandlePop;
          return true;
        },
        child: Navigator(
          key: _contentNavigator,
          observers: [detailPageRouteObserver],
          pages: [
            MaterialPage<void>(
              key: const ValueKey('tv-destination-pages'),
              child: Padding(
                padding: const EdgeInsets.only(left: _contentGap),
                child: _buildDestinationPages(),
              ),
            ),
          ],
          onDidRemovePage: (_) {},
        ),
      ),
    ),
  );

  Widget _buildDestinationPages() => Stack(
    fit: StackFit.expand,
    children: [
      for (final MapEntry(key: destination, value: page) in _pages.entries)
        Visibility(
          key: ValueKey(destination),
          visible: _destination == destination,
          maintainState: true,
          child: FocusScope(
            node: page,
            child: _pageContents[destination] ??= widget.buildPage(destination),
          ),
        ),
    ],
  );
}
