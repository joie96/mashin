import 'dart:async';
import 'package:flutter/material.dart' hide RepeatMode;

import '../../features/shared/selection/selection_overlay.dart';
import '../../features/shared/context_menu/context_menu_mobile.dart';
import '../../features/core/core_events.dart';
import '../../features/shared/widgets/overlay_lifecycle.dart';
import '../../features/core/core_models.dart';
import '../../features/queue/queue_overlay.dart';
import '../../features/queue/queue_overlay_mobile.dart';
import '../../features/shared/widgets/media_image.dart';
import 'package:go_router/go_router.dart';

import '../navigation/app_router.dart';
import '../theme/app_theme.dart';

import '../../features/playerbar/playerbar_overlay.dart';
import '../../features/playerbar/playback_seek_slider.dart';
import 'session_shell.dart';

class MobileShell extends SessionShell {
  const MobileShell({
    super.key,
    required super.session,
    required super.navigatorKey,
    required super.navigationObserver,
    required super.child,
  });

  // Nested navigator routes need their own guard before the shell can handle Back.
  static Widget guardRouteBack(Widget page) => _MobileRouteBackGuard(child: page);

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends SessionShellState<MobileShell> {
  @override
  MobileContextMenuPresenter get contextMenuPresenter =>
      const MobileContextMenuPresenter();

  static const double _mobileSelectionOverlayBottomInset = 84;
  bool _isMobilePlayerOverlayOpen = false;
  bool _isPlaybackOptionsOpen = false;
  double _mobilePlayerOverlayOpenProgress = 0;
  double _mobileQueueOverlayOpenProgress = 0;

  @override
    void onPlaybackOptionsVisibilityChanged(bool isOpen) =>
      setState(() => _isPlaybackOptionsOpen = isOpen);

  /// Shell layout
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool hasMobileOverlayBackAction =
            isQueueOverlayOpen ||
            _mobileQueueOverlayOpenProgress > 0 ||
            _isMobilePlayerOverlayOpen ||
            _mobilePlayerOverlayOpenProgress > 0 ||
            _isPlaybackOptionsOpen ||
            selectionSessionController.isVisible;
        return _MobileBackState(
          hasOverlayBackAction: hasMobileOverlayBackAction,
          onBack: _handleMobileBack,
          child: PopScope<void>(
            canPop: !(hasMobileOverlayBackAction || canGoBack),
            onPopInvokedWithResult: (bool didPop, void _) {
              if (!didPop) {
                _handleMobileBack();
              }
            },
            child: Scaffold(
              backgroundColor: context.mashinColors.bgPrimary,
              body: SafeArea(
                top: true,
                bottom: false,
                child: _buildMobileLayout(context),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    final colors = context.mashinColors;

    return Stack(
      children: <Widget>[
        Column(
          children: <Widget>[
            Expanded(
              child: Container(color: colors.bgPrimary, child: widget.child),
            ),
            MediaSessionScope(
              mediaSessionChanges: coreEvents,
              child: QueueUiScope(
                mediaSessionChanges: coreEvents,
                builder: (BuildContext context) => _MobileCurrentTrackInfo(
                  trackTitle: currentTrackTitle,
                  trackSubtitle: currentTrackSubtitle,
                  trackCoverUrl: currentTrackCoverUrl,
                ),
              ),
              builder: (BuildContext context, Widget? currentTrackInfo) =>
                  _MobilePlayerBar(
                    coreEvents: coreEvents,
                    currentTrackInfo:
                        currentTrackInfo ?? const SizedBox.shrink(),
                    playbackState:
                        coreEvents.mediaSessionState.playerState.playbackState,
                    maxSeconds: currentTrackMaxSeconds,
                    trackTransitionKey: currentQueueItem?.queueItemId ?? '',
                    onTogglePlayPause: togglePlayPause,
                    onPrevious: playPrevious,
                    onNext: playNext,
                    onOpenPlayerOverlay: _openMobilePlayerOverlay,
                    onPlayerOverlayDragUpdate: _updateMobilePlayerOverlayDrag,
                    onPlayerOverlayDragEnd: _endMobilePlayerOverlayDrag,
                  ),
            ),
            _MobileBottomNav(
              location: GoRouterState.of(context).uri,
              onSelected: select,
            ),
          ],
        ),
        OverlayLifecycle(
          isActive:
              _isMobilePlayerOverlayOpen ||
              _mobilePlayerOverlayOpenProgress > 0,
          builder: (context, hasEntered, onAnimationEnd) => MediaSessionScope(
            mediaSessionChanges: coreEvents,
            builder: (BuildContext context, Widget? child) => PlayerBarOverlay(
              coreEvents: coreEvents,
                onOpenPlaybackDevices: widget.session.selectedRemotePlayerIds.isEmpty
                  ? null
                  : showPlaybackDevices,
              isOpen: hasEntered && _isMobilePlayerOverlayOpen,
              openProgress: hasEntered ? _mobilePlayerOverlayOpenProgress : 0,
              trackTitle: currentTrackTitle,
              trackSubtitle: currentTrackSubtitle,
              trackCoverUrl: currentQueueCoverUrl,
              currentTrack: currentTrack,
              playbackStateType:
                  coreEvents.mediaSessionState.playerState.playbackState,
              playbackQueue: coreEvents.mediaSessionState.queue,
              maxSeconds: currentTrackMaxSeconds,
              dontStopTheMusicEnabled:
                  coreEvents.mediaSessionState.queue.autoplayEnabled,
              userDataController: userDataController,
              onClose: _closeMobilePlayerOverlay,
              onAnimationEnd: onAnimationEnd,
              onOpenQueue: _openQueueFromMobilePlayerOverlay,
              onQueueDragUpdate: _updateMobileQueueOverlayDrag,
              onQueueDragEnd: _endMobileQueueOverlayDrag,
              onTogglePlayPause: togglePlayPause,
              onPrevious: playPrevious,
              onNext: playNext,
              onToggleShuffle: toggleShuffle,
              onToggleRepeatMode: toggleRepeatMode,
              onToggleDontStopTheMusic: toggleDontStopTheMusic,
              onToggleMute: toggleMute,
              onSeek: seek,
              onOpenAudioOptions: showAudioOptions,
              onOpenArtist: _openArtistFromMobilePlayerOverlay,
              onOpenAlbum: _openAlbumFromMobilePlayerOverlay,
            ),
          ),
        ),
        OverlayLifecycle(
          isActive: isQueueOverlayOpen || _mobileQueueOverlayOpenProgress > 0,
          builder: (context, hasEntered, onAnimationEnd) => QueueUiScope(
            mediaSessionChanges: coreEvents.queueChanges,
            builder: (BuildContext context) => QueueOverlay(
              isOpen: hasEntered && isQueueOverlayOpen,
              allowsDragDismiss: true,
              openProgress: hasEntered ? _mobileQueueOverlayOpenProgress : 0,
              onClose: _closeQueueOverlay,
              onAnimationEnd: onAnimationEnd,
              buildContent: (onDismissDragUpdate, onDismissDragEnd) => SafeArea(
                bottom: false,
                child: QueueOverlayMobile(
                  queueTrackCountText: queueTrackCountText,
                  queueTotalDurationText: queueTotalDurationText,
                  queueItems: coreEvents.mediaSessionState.queue.items,
                  currentQueueIndex:
                      coreEvents.mediaSessionState.queue.currentIndex,
                  coreBridge: coreBridge,
                  coreEvents: coreEvents,
                  userDataController: userDataController,
                  onOpenArtist: _openArtistFromQueue,
                  onOpenAlbum: _openAlbumFromQueue,
                  onDismissDragUpdate: onDismissDragUpdate,
                  onDismissDragEnd: onDismissDragEnd,
                ),
              ),
            ),
          ),
        ),
        AnimatedBuilder(
          animation: selectionSessionController,
          builder: (BuildContext context, Widget? child) {
            if (!selectionSessionController.isVisible) {
              return const SizedBox.shrink();
            }

            return Positioned(
              right: 8,
              bottom: _mobileSelectionOverlayBottomInset,
              child: SelectionActionsOverlay(
                allSelected: selectionSessionController.allSelected,
                selectedCount: selectionSessionController.selectedCount,
                itemTypeLabel: selectionSessionController.itemTypeLabel,
                onToggleAll: selectionSessionController.onToggleAll,
                onMenuTap: selectionSessionController.onMenuTap,
                onClose: selectionSessionController.onClose,
              ),
            );
          },
        ),
      ],
    );
  }

  void _openMobilePlayerOverlay() {
    if (_isMobilePlayerOverlayOpen) {
      return;
    }
    setState(() {
      isQueueOverlayOpen = false;
      _mobilePlayerOverlayOpenProgress = 0;
      _mobileQueueOverlayOpenProgress = 0;
      _isMobilePlayerOverlayOpen = true;
    });
  }

  void _updateMobilePlayerOverlayDrag(
    double upwardDelta,
    double viewportHeight,
  ) {
    if (_isMobilePlayerOverlayOpen || viewportHeight <= 0) {
      return;
    }

    setState(() {
      isQueueOverlayOpen = false;
      _mobileQueueOverlayOpenProgress = 0;
      _mobilePlayerOverlayOpenProgress =
          (_mobilePlayerOverlayOpenProgress + (upwardDelta / viewportHeight))
              .clamp(0, 1)
              .toDouble();
    });
  }

  void _endMobilePlayerOverlayDrag(double primaryVelocity) {
    if (_isMobilePlayerOverlayOpen && _mobilePlayerOverlayOpenProgress == 0) {
      return;
    }

    final bool shouldOpen =
        _mobilePlayerOverlayOpenProgress >= 0.22 || primaryVelocity < -450;
    setState(() {
      _mobilePlayerOverlayOpenProgress = 0;
      if (shouldOpen) {
        isQueueOverlayOpen = false;
        _isMobilePlayerOverlayOpen = true;
      }
    });
  }

  void _closeMobilePlayerOverlay() {
    if (!_isMobilePlayerOverlayOpen &&
        _mobilePlayerOverlayOpenProgress == 0 &&
        _mobileQueueOverlayOpenProgress == 0) {
      return;
    }
    setState(() {
      _isMobilePlayerOverlayOpen = false;
      _mobilePlayerOverlayOpenProgress = 0;
      _mobileQueueOverlayOpenProgress = 0;
    });
  }

  Future<void> _openArtistFromMobilePlayerOverlay(Artist artist) async {
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(QueueOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openArtist(artist);
  }

  Future<void> _openAlbumFromMobilePlayerOverlay(Album album) async {
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(QueueOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openAlbum(album);
  }

  void _openQueueFromMobilePlayerOverlay() {
    setState(() {
      _isMobilePlayerOverlayOpen = true;
      _mobilePlayerOverlayOpenProgress = 0;
      _mobileQueueOverlayOpenProgress = 0;
      isQueueOverlayOpen = true;
    });
  }

  void _updateMobileQueueOverlayDrag(
    double upwardDelta,
    double viewportHeight,
  ) {
    if (!_isMobilePlayerOverlayOpen ||
        isQueueOverlayOpen ||
        viewportHeight <= 0) {
      return;
    }

    setState(() {
      _mobileQueueOverlayOpenProgress =
          (_mobileQueueOverlayOpenProgress + (upwardDelta / viewportHeight))
              .clamp(0, 1)
              .toDouble();
    });
  }

  void _endMobileQueueOverlayDrag(double primaryVelocity) {
    if (isQueueOverlayOpen && _mobileQueueOverlayOpenProgress == 0) {
      return;
    }

    final bool shouldOpen =
        _mobileQueueOverlayOpenProgress >= 0.22 || primaryVelocity < -450;
    setState(() {
      _mobileQueueOverlayOpenProgress = 0;
      if (shouldOpen) {
        _isMobilePlayerOverlayOpen = true;
        isQueueOverlayOpen = true;
      }
    });
  }

  void _closeQueueOverlay() {
    if (!isQueueOverlayOpen && _mobileQueueOverlayOpenProgress == 0) {
      return;
    }
    setState(() {
      isQueueOverlayOpen = false;
      _mobileQueueOverlayOpenProgress = 0;
    });
  }

  Future<void> _openArtistFromQueue(Artist artist) async {
    _closeQueueOverlay();
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(QueueOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openArtist(artist);
  }

  Future<void> _openAlbumFromQueue(Album album) async {
    _closeQueueOverlay();
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(QueueOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openAlbum(album);
  }

  void _handleMobileBack() {
    if (_isPlaybackOptionsOpen) {
      Navigator.of(context, rootNavigator: true).maybePop();
      return;
    }

    if (selectionSessionController.isVisible) {
      selectionSessionController.onClose();
      return;
    }

    if (isQueueOverlayOpen || _mobileQueueOverlayOpenProgress > 0) {
      _closeQueueOverlay();
      return;
    }

    if (_isMobilePlayerOverlayOpen || _mobilePlayerOverlayOpenProgress > 0) {
      _closeMobilePlayerOverlay();
      return;
    }

    popNavigationRoute();
  }
}

class _MobileRouteBackGuard extends StatelessWidget {
  const _MobileRouteBackGuard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final backState = context
        .dependOnInheritedWidgetOfExactType<_MobileBackState>();
    return PopScope<void>(
      canPop: !(backState?.hasOverlayBackAction ?? false),
      onPopInvokedWithResult: (bool didPop, void _) {
        if (!didPop) {
          backState?.onBack();
        }
      },
      child: child,
    );
  }
}

class _MobileBackState extends InheritedWidget {
  const _MobileBackState({
    required this.hasOverlayBackAction,
    required this.onBack,
    required super.child,
  });

  final bool hasOverlayBackAction;
  final VoidCallback onBack;

  @override
  bool updateShouldNotify(_MobileBackState oldWidget) =>
      hasOverlayBackAction != oldWidget.hasOverlayBackAction;
}

class _MobilePlayerBar extends StatefulWidget {
  final MashinCoreBridgeEvents coreEvents;
  final Widget currentTrackInfo;
  final PlayState playbackState;
  final double maxSeconds;
  final String trackTransitionKey;
  final Future<void> Function() onTogglePlayPause;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;
  final VoidCallback onOpenPlayerOverlay;
  final void Function(double upwardDelta, double viewportHeight)
  onPlayerOverlayDragUpdate;
  final ValueChanged<double> onPlayerOverlayDragEnd;

  const _MobilePlayerBar({
    required this.coreEvents,
    required this.currentTrackInfo,
    required this.playbackState,
    this.maxSeconds = 0,
    required this.trackTransitionKey,
    required this.onTogglePlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onOpenPlayerOverlay,
    required this.onPlayerOverlayDragUpdate,
    required this.onPlayerOverlayDragEnd,
  });

  @override
  State<_MobilePlayerBar> createState() => _MobilePlayerBarState();
}

class _MobilePlayerBarState extends State<_MobilePlayerBar> {
  bool _isChangingTrack = false;
  bool _isNextTrack = true;
  bool _hasPendingSwipeTransition = false;
  bool _usesSlideTransition = false;

  @override
  void didUpdateWidget(covariant _MobilePlayerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackTransitionKey == widget.trackTransitionKey) {
      return;
    }

    // Only a locally initiated swipe should move the incoming track sideways.
    _usesSlideTransition = _hasPendingSwipeTransition;
    _hasPendingSwipeTransition = false;
  }

  // Serializes swipe commands until the transport command completes.
  Future<void> _changeTrack({
    required bool isNextTrack,
    required Future<void> Function() change,
  }) async {
    if (_isChangingTrack) {
      return;
    }

    setState(() {
      _isChangingTrack = true;
      _isNextTrack = isNextTrack;
      _hasPendingSwipeTransition = true;
    });
    try {
      await change();
    } finally {
      if (mounted) {
        setState(() => _isChangingTrack = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final bool isPlaying = widget.playbackState == PlayState.playing;
    final bool isBusy =
        widget.playbackState == PlayState.buffering ||
        widget.playbackState == PlayState.seeking;

    return GestureDetector(
      onTap: widget.onOpenPlayerOverlay,
      onVerticalDragUpdate: (DragUpdateDetails details) {
        if (details.delta.dy < 0) {
          widget.onPlayerOverlayDragUpdate(
            -details.delta.dy * 0.92,
            MediaQuery.sizeOf(context).height,
          );
        }
      },
      onVerticalDragEnd: (DragEndDetails details) {
        widget.onPlayerOverlayDragEnd(details.primaryVelocity ?? 0);
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 64,
        margin: const EdgeInsets.fromLTRB(10, 6, 10, 4),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.bgSecondary,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.border),
        ),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              left: 64,
              child: PlaybackProgressBuilder(
                coreEvents: widget.coreEvents,
                builder: (context, state) => Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: widget.maxSeconds > 0
                        ? ((state.positionMillis ?? 0) /
                                  1000 /
                                  widget.maxSeconds)
                              .clamp(0.0, 1.0)
                        : 0.0,
                    heightFactor: 1,
                    child: ColoredBox(color: colors.playbackProgress),
                  ),
                ),
              ),
            ),
            Row(
              children: <Widget>[
                Expanded(
                  child: Dismissible(
                    key: const ValueKey<String>('mobile-player-track-swipe'),
                    direction: _isChangingTrack
                        ? DismissDirection.none
                        : DismissDirection.horizontal,
                    resizeDuration: null,
                    movementDuration: const Duration(milliseconds: 220),
                    confirmDismiss: (DismissDirection direction) async {
                      final bool isNextTrack =
                          direction == DismissDirection.endToStart;
                      await _changeTrack(
                        isNextTrack: isNextTrack,
                        change: isNextTrack ? widget.onNext : widget.onPrevious,
                      );
                      return false;
                    },
                    child: Stack(
                      children: <Widget>[
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          // The incoming track travels opposite to the swipe direction.
                          transitionBuilder:
                              (Widget child, Animation<double> animation) {
                                if (!_usesSlideTransition) {
                                  return FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  );
                                }
                                final bool isIncoming =
                                    child.key ==
                                    ValueKey<String>(widget.trackTransitionKey);
                                final double direction = _isNextTrack ? 1 : -1;
                                return SlideTransition(
                                  position: Tween<Offset>(
                                    begin: Offset(
                                      isIncoming ? direction : -direction,
                                      0,
                                    ),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                );
                              },
                          child: KeyedSubtree(
                            key: ValueKey<String>(widget.trackTransitionKey),
                            child: widget.currentTrackInfo,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  onPressed: isBusy
                      ? null
                      : () {
                          widget.onTogglePlayPause();
                        },
                  icon: isBusy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              colors.onAccent,
                            ),
                          ),
                        )
                      : Icon(
                          isPlaying
                              ? Icons.pause_sharp
                              : Icons.play_arrow_sharp,
                        ),
                  style: IconButton.styleFrom(
                    shape: const CircleBorder(),
                    backgroundColor: colors.accent,
                    foregroundColor: colors.onAccent,
                    disabledBackgroundColor: colors.accent.withValues(
                      alpha: 0.45,
                    ),
                    disabledForegroundColor: colors.onAccent,
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileCurrentTrackInfo extends StatelessWidget {
  const _MobileCurrentTrackInfo({
    required this.trackTitle,
    required this.trackSubtitle,
    required this.trackCoverUrl,
  });

  final String trackTitle;
  final String trackSubtitle;
  final String? trackCoverUrl;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Row(
      children: <Widget>[
        Container(
          width: 64,
          height: 64,
          color: colors.bgTertiary,
          child: ClipRRect(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(11),
            ),
            child: trackCoverUrl != null
                ? MediaImage(
                    source: trackCoverUrl!,
                    fit: BoxFit.cover,
                    fallback: Icon(
                      Icons.music_note_outlined,
                      color: colors.textSecondary,
                    ),
                  )
                : Icon(Icons.music_note_outlined, color: colors.textSecondary),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                trackTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textPrimary, fontSize: 13),
              ),
              Text(
                trackSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileBottomNav extends StatefulWidget {
  final Uri location;
  final ValueChanged<AppSection> onSelected;

  const _MobileBottomNav({
    required this.location,
    required this.onSelected,
  });

  @override
  State<_MobileBottomNav> createState() => _MobileBottomNavState();
}

class _MobileBottomNavState extends State<_MobileBottomNav> {
  AppSection? _pendingSection;
  int _request = 0;

  @override
  void didUpdateWidget(_MobileBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _request++;
      _pendingSection = null;
    }
  }

  // The first build starts the implicit animations; the next frame paints progress.
  void _select(AppSection section) {
    if (_pendingSection == section) return;
    final request = ++_request;
    if (AppRoutes.locationFor(section) == widget.location.path) {
      if (_pendingSection != null) setState(() => _pendingSection = null);
      return;
    }
    setState(() => _pendingSection = section);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _request) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || request != _request) return;
        widget.onSelected(section);
        setState(() => _pendingSection = null);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final selectedSection =
        _pendingSection ?? AppRoutes.sectionForLocation(widget.location.path);

    return Container(
      height: 72,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: <Widget>[
          _MobileNavButton(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
            selected: selectedSection == AppSection.home,
            onTap: () => _select(AppSection.home),
          ),
          _MobileNavButton(
            icon: Icons.explore_outlined,
            selectedIcon: Icons.explore,
            selected: selectedSection == AppSection.explore,
            onTap: () => _select(AppSection.explore),
          ),
          _MobileNavButton(
            icon: Icons.favorite_border_outlined,
            selectedIcon: Icons.favorite,
            selected: selectedSection == AppSection.favorites,
            onTap: () => _select(AppSection.favorites),
          ),
          _MobileNavButton(
            icon: Icons.queue_music_outlined,
            selectedIcon: Icons.queue_music,
            selected: selectedSection == AppSection.playlists,
            onTap: () => _select(AppSection.playlists),
          ),
          _MobileNavButton(
            icon: Icons.search_outlined,
            selectedIcon: Icons.search,
            selected: selectedSection == AppSection.search,
            onTap: () => _select(AppSection.search),
          ),
          _MobileNavButton(
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            selected: selectedSection == AppSection.settings,
            onTap: () => _select(AppSection.settings),
          ),
        ],
      ),
    );
  }
}

class _MobileNavButton extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  const _MobileNavButton({
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return SizedBox(
      width: 48,
      height: 42,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(21),
          hoverColor: Colors.transparent,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          onTap: onTap,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: selected ? 56 : 42,
              height: 34,
              decoration: BoxDecoration(
                color: selected ? colors.selection : Colors.transparent,
                borderRadius: BorderRadius.circular(17),
              ),
              alignment: Alignment.center,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (Widget child, Animation<double> animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  );
                },
                child: Icon(
                  selected ? selectedIcon : icon,
                  key: ValueKey<bool>(selected),
                  color: selected ? colors.onSelection : colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// App root
