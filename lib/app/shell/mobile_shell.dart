import 'dart:async';
import 'package:flutter/material.dart' hide RepeatMode;

import '../../features/shared/selection/selection_overlay.dart';
import '../../features/shared/context_menu/context_menu_mobile.dart';
import '../../features/core/core_events.dart';
import '../../features/shared/widgets/overlay_lifecycle.dart';
import '../../features/core/core_models.dart';
import '../../features/shared/widgets/sliding_overlay.dart';
import '../../features/queue/queue_overlay_mobile.dart';
import '../../features/shared/widgets/media_image.dart';
import 'package:go_router/go_router.dart';

import '../navigation/app_router.dart';
import '../theme/app_theme.dart';

import '../../features/playerbar/mobile_track_swipe.dart';
import '../../features/playerbar/playerbar_overlay_mobile.dart';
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
  static Widget guardRouteBack(Widget page) =>
      _MobileRouteBackGuard(child: page);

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
  final _mobilePlayerOverlayOpenProgress = ValueNotifier<double>(0);
  final _mobileQueueOverlayOpenProgress = ValueNotifier<double>(0);

  // The shell observes overlay visibility. The panels consume drag positions.
  @override
  void dispose() {
    _mobilePlayerOverlayOpenProgress.dispose();
    _mobileQueueOverlayOpenProgress.dispose();
    super.dispose();
  }

  @override
  void onPlaybackOptionsVisibilityChanged(bool isOpen) =>
      setState(() => _isPlaybackOptionsOpen = isOpen);

  // Keep both Back handlers in sync with selection without rebuilding the
  // navigator, player bar or panels when the selected count changes.
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: selectionSessionController,
      child: Scaffold(
        backgroundColor: context.mashinColors.bgPrimary,
        body: SafeArea(
          top: true,
          bottom: false,
          child: _buildMobileLayout(context),
        ),
      ),
      builder: (context, child) {
        final bool hasMobileOverlayBackAction =
            isQueueOverlayOpen ||
            _mobileQueueOverlayOpenProgress.value > 0 ||
            _isMobilePlayerOverlayOpen ||
            _mobilePlayerOverlayOpenProgress.value > 0 ||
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
            child: child!,
          ),
        );
      },
    );
  }

  // A requested selection has no confirmed neighbours until its queue arrives.
  Widget _buildPlayerBar() {
    final session = coreEvents.mediaSessionState;
    final entry = session.playerState.requestedMedia == null
        ? currentQueueItem
        : null;
    return _MobilePlayerBar(
      trackSwipe: MobileTrackSwipe(
        key: const ValueKey('mobile-player-track-swipe'),
        queue: session.playerState.requestedMedia == null
            ? session.queue
            : const Queue(),
        currentTrack: _MobileTrackInfo(
          trackTitle: currentTrackTitle,
          trackSubtitle: currentTrackSubtitle,
          trackCoverUrl: currentTrackCoverUrl,
          progress: entry == null
              ? null
              : _MobileTrackProgress(coreEvents: coreEvents, entry: entry),
        ),
        previewBuilder: _buildTrackPreview,
        onPrevious: coreBridge.transportPrevious,
        onNext: coreBridge.transportNext,
      ),
      playbackState: session.playerState.playbackState,
      onTogglePlayPause: togglePlayPause,
      onOpenPlayerOverlay: _openMobilePlayerOverlay,
      onPlayerOverlayDragUpdate: _updateMobilePlayerOverlayDrag,
      onPlayerOverlayDragEnd: _endMobilePlayerOverlayDrag,
    );
  }

  // Resolve preview artwork at the same size as the current cover.
  Widget _buildTrackPreview(QueueItem entry) {
    final coverUrl = entry.imageUriForSize(80)?.trim() ?? '';
    return _MobileTrackInfo(
      trackTitle: trackTitleFor(entry.mediaItem, queueName: entry.name),
      trackSubtitle: trackSubtitleFor(entry.mediaItem),
      trackCoverUrl: coverUrl.isEmpty ? null : coverUrl,
      isPreview: true,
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
              builder: (context, _) => _buildPlayerBar(),
            ),
            RepaintBoundary(
              child: _MobileBottomNav(
                location: GoRouterState.of(context).uri,
                onSelected: select,
              ),
            ),
          ],
        ),
        OverlayLifecycle(
          isActive:
              _isMobilePlayerOverlayOpen ||
              _mobilePlayerOverlayOpenProgress.value > 0,
          builder: (context, hasEntered, onAnimationEnd) => MediaSessionScope(
            mediaSessionChanges: coreEvents,
            builder: (BuildContext context, Widget? child) =>
                PlayerBarOverlayMobile(
                  coreEvents: coreEvents,
                  onOpenPlaybackDevices:
                      widget.session.selectedRemotePlayerIds.isEmpty
                      ? null
                      : showPlaybackDevices,
                  isOpen: hasEntered && _isMobilePlayerOverlayOpen,
                  openProgress: hasEntered
                      ? _mobilePlayerOverlayOpenProgress
                      : null,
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
          isActive:
              isQueueOverlayOpen || _mobileQueueOverlayOpenProgress.value > 0,
          builder: (context, hasEntered, onAnimationEnd) => QueueUiScope(
            mediaSessionChanges: coreEvents.queueChanges,
            builder: (BuildContext context) => SlidingOverlay(
              isOpen: hasEntered && isQueueOverlayOpen,
              dismissThreshold: 120,
              openProgress: hasEntered ? _mobileQueueOverlayOpenProgress : null,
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

  // Only mounting or releasing a panel changes the shell and its Back handler.
  void _updateOpenProgress(
    ValueNotifier<double> progress,
    double upwardDelta,
    double viewportHeight,
  ) {
    final wasActive = progress.value > 0;
    progress.value = (progress.value + upwardDelta / viewportHeight).clamp(
      0.0,
      1.0,
    );
    if (wasActive != (progress.value > 0)) setState(() {});
  }

  // Player opening, closing and navigation.
  void _openMobilePlayerOverlay() {
    if (_isMobilePlayerOverlayOpen) {
      return;
    }
    setState(() {
      isQueueOverlayOpen = false;
      _mobilePlayerOverlayOpenProgress.value = 0;
      _mobileQueueOverlayOpenProgress.value = 0;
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

    _updateOpenProgress(
      _mobilePlayerOverlayOpenProgress,
      upwardDelta,
      viewportHeight,
    );
  }

  void _endMobilePlayerOverlayDrag(double primaryVelocity) {
    if (_isMobilePlayerOverlayOpen ||
        (_mobilePlayerOverlayOpenProgress.value == 0 &&
            primaryVelocity >= -450)) {
      return;
    }

    final bool shouldOpen =
        _mobilePlayerOverlayOpenProgress.value >= 0.22 ||
        primaryVelocity < -450;
    setState(() {
      _mobilePlayerOverlayOpenProgress.value = 0;
      if (shouldOpen) {
        isQueueOverlayOpen = false;
        _isMobilePlayerOverlayOpen = true;
      }
    });
  }

  void _closeMobilePlayerOverlay() {
    if (!_isMobilePlayerOverlayOpen &&
        _mobilePlayerOverlayOpenProgress.value == 0 &&
        _mobileQueueOverlayOpenProgress.value == 0) {
      return;
    }
    setState(() {
      _isMobilePlayerOverlayOpen = false;
      _mobilePlayerOverlayOpenProgress.value = 0;
      _mobileQueueOverlayOpenProgress.value = 0;
    });
  }

  Future<void> _openArtistFromMobilePlayerOverlay(Artist artist) async {
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(SlidingOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openArtist(artist);
  }

  Future<void> _openAlbumFromMobilePlayerOverlay(Album album) async {
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(SlidingOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openAlbum(album);
  }

  // Queue opening, closing and navigation.
  void _openQueueFromMobilePlayerOverlay() {
    setState(() {
      _isMobilePlayerOverlayOpen = true;
      _mobilePlayerOverlayOpenProgress.value = 0;
      _mobileQueueOverlayOpenProgress.value = 0;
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

    _updateOpenProgress(
      _mobileQueueOverlayOpenProgress,
      upwardDelta,
      viewportHeight,
    );
  }

  void _endMobileQueueOverlayDrag(double primaryVelocity) {
    if (isQueueOverlayOpen ||
        !_isMobilePlayerOverlayOpen ||
        (_mobileQueueOverlayOpenProgress.value == 0 &&
            primaryVelocity >= -450)) {
      return;
    }

    final bool shouldOpen =
        _mobileQueueOverlayOpenProgress.value >= 0.22 || primaryVelocity < -450;
    setState(() {
      _mobileQueueOverlayOpenProgress.value = 0;
      if (shouldOpen) {
        _isMobilePlayerOverlayOpen = true;
        isQueueOverlayOpen = true;
      }
    });
  }

  void _closeQueueOverlay() {
    if (!isQueueOverlayOpen && _mobileQueueOverlayOpenProgress.value == 0) {
      return;
    }
    setState(() {
      isQueueOverlayOpen = false;
      _mobileQueueOverlayOpenProgress.value = 0;
    });
  }

  Future<void> _openArtistFromQueue(Artist artist) async {
    _closeQueueOverlay();
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(SlidingOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openArtist(artist);
  }

  Future<void> _openAlbumFromQueue(Album album) async {
    _closeQueueOverlay();
    _closeMobilePlayerOverlay();
    await Future<void>.delayed(SlidingOverlay.animationDuration);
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

    if (isQueueOverlayOpen || _mobileQueueOverlayOpenProgress.value > 0) {
      _closeQueueOverlay();
      return;
    }

    if (_isMobilePlayerOverlayOpen ||
        _mobilePlayerOverlayOpenProgress.value > 0) {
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

class _MobilePlayerBar extends StatelessWidget {
  const _MobilePlayerBar({
    required this.trackSwipe,
    required this.playbackState,
    required this.onTogglePlayPause,
    required this.onOpenPlayerOverlay,
    required this.onPlayerOverlayDragUpdate,
    required this.onPlayerOverlayDragEnd,
  });

  final Widget trackSwipe;
  final PlayState playbackState;
  final Future<void> Function() onTogglePlayPause;
  final VoidCallback onOpenPlayerOverlay;
  final void Function(double upwardDelta, double viewportHeight)
  onPlayerOverlayDragUpdate;
  final ValueChanged<double> onPlayerOverlayDragEnd;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final bool isPlaying = playbackState == PlayState.playing;
    final bool isBusy =
        playbackState == PlayState.buffering ||
        playbackState == PlayState.seeking;

    return GestureDetector(
      onTap: onOpenPlayerOverlay,
      onVerticalDragUpdate: (DragUpdateDetails details) {
        if (details.delta.dy < 0) {
          onPlayerOverlayDragUpdate(
            -details.delta.dy * 0.92,
            MediaQuery.sizeOf(context).height,
          );
        }
      },
      onVerticalDragCancel: () => onPlayerOverlayDragEnd(0),
      onVerticalDragEnd: (DragEndDetails details) {
        onPlayerOverlayDragEnd(details.primaryVelocity ?? 0);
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
        child: Row(
          children: <Widget>[
            Expanded(child: trackSwipe),
            IconButton(
              onPressed: isBusy ? null : () => unawaited(onTogglePlayPause()),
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
                      isPlaying ? Icons.pause_sharp : Icons.play_arrow_sharp,
                    ),
              style: IconButton.styleFrom(
                shape: const CircleBorder(),
                backgroundColor: colors.accent,
                foregroundColor: colors.onAccent,
                disabledBackgroundColor: colors.accent.withValues(alpha: 0.45),
                disabledForegroundColor: colors.onAccent,
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

class _MobileTrackInfo extends StatelessWidget {
  const _MobileTrackInfo({
    required this.trackTitle,
    required this.trackSubtitle,
    required this.trackCoverUrl,
    this.progress,
    this.isPreview = false,
  });

  static const double _coverSize = 64;
  final String trackTitle;
  final String trackSubtitle;
  final String? trackCoverUrl;
  final Widget? progress;
  final bool isPreview;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (progress != null)
          Positioned.fill(left: _coverSize, child: progress!),
        Row(
          children: <Widget>[
            Container(
              width: _coverSize,
              height: _coverSize,
              color: colors.bgTertiary,
              child: ClipRRect(
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(11),
                ),
                child: trackCoverUrl != null
                    ? MediaImage(
                        source: trackCoverUrl!,
                        isBackground: isPreview,
                        fit: BoxFit.cover,
                        fallback: Icon(
                          Icons.music_note_outlined,
                          color: colors.textSecondary,
                        ),
                      )
                    : Icon(
                        Icons.music_note_outlined,
                        color: colors.textSecondary,
                      ),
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
        ),
      ],
    );
  }
}

class _MobileTrackProgress extends StatefulWidget {
  const _MobileTrackProgress({required this.coreEvents, required this.entry});

  final MashinCoreBridgeEvents coreEvents;
  final QueueItem entry;

  @override
  State<_MobileTrackProgress> createState() => _MobileTrackProgressState();
}

class _MobileTrackProgressState extends State<_MobileTrackProgress> {
  double _fraction = 0;

  // Queue and player updates can arrive separately during a slide. Keep the
  // outgoing progress until it leaves, without using it for the incoming track.
  @override
  Widget build(BuildContext context) => PlaybackProgressBuilder(
    coreEvents: widget.coreEvents,
    builder: (context, state) {
      if (state.requestedMedia == null &&
          state.currentQueueItemId == widget.entry.queueItemId) {
        final durationMillis = state.durationMillis ?? 0;
        final duration = durationMillis > 0
            ? durationMillis
            : (widget.entry.duration ?? 0) * 1000;
        _fraction = duration > 0
            ? ((state.positionMillis ?? 0) / duration).clamp(0.0, 1.0)
            : 0;
      }
      return Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: _fraction,
          heightFactor: 1,
          child: ColoredBox(color: context.mashinColors.playbackProgress),
        ),
      );
    },
  );
}

class _MobileBottomNav extends StatefulWidget {
  final Uri location;
  final ValueChanged<AppSection> onSelected;

  const _MobileBottomNav({required this.location, required this.onSelected});

  @override
  State<_MobileBottomNav> createState() => _MobileBottomNavState();
}

class _MobileBottomNavState extends State<_MobileBottomNav> {
  int? _selectionFrame;

  @override
  void dispose() {
    _cancelSelection();
    super.dispose();
  }

  // Commit the last tap at the start of the next frame, before layout.
  // The route and the selection animation then share their first frame.
  void _select(AppSection section) {
    _cancelSelection();
    if (AppRoutes.locationFor(section) == widget.location.path) return;

    final delegate = GoRouter.of(context).routerDelegate;
    final origin = delegate.currentConfiguration;
    _selectionFrame = WidgetsBinding.instance.scheduleFrameCallback((_) {
      _selectionFrame = null;
      if (delegate.currentConfiguration != origin) return;
      widget.onSelected(section);
    });
  }

  void _cancelSelection() {
    final frame = _selectionFrame;
    if (frame == null) return;
    WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    _selectionFrame = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final selectedSection = AppRoutes.sectionForLocation(widget.location.path);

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

class _MobileNavButton extends StatefulWidget {
  const _MobileNavButton({
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_MobileNavButton> createState() => _MobileNavButtonState();
}

class _MobileNavButtonState extends State<_MobileNavButton>
    with SingleTickerProviderStateMixin {
  static const _selectionDuration = Duration(milliseconds: 125);
  late final _selection = AnimationController(
    vsync: this,
    value: widget.selected ? 1 : 0,
    duration: _selectionDuration,
  );
  late final _unselected = ReverseAnimation(_selection);

  // Show feedback in the route's first frame. Start the remaining motion
  // after layout so a heavy first frame cannot skip the whole transition.
  @override
  void didUpdateWidget(_MobileNavButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected) return;
    final isSelected = widget.selected;
    final target = isSelected ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _selection.value = target;
      return;
    }
    _selection.value += (target - _selection.value) * 0.25;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.selected != isSelected) return;
      _selection.animateTo(target, curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  // The indicator and both icon layers share the same progress on reversals.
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
          onTap: widget.onTap,
          child: Center(
            child: AnimatedBuilder(
              animation: _selection,
              builder: (context, _) {
                final progress = _selection.value;
                return Container(
                  width: 42 + 14 * progress,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Color.lerp(null, colors.selection, progress),
                    borderRadius: BorderRadius.circular(17),
                  ),
                  alignment: Alignment.center,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (progress < 1)
                        _buildIcon(
                          widget.icon,
                          colors.textSecondary,
                          _unselected,
                        ),
                      if (progress > 0)
                        _buildIcon(
                          widget.selectedIcon,
                          colors.onSelection,
                          _selection,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIcon(IconData icon, Color color, Animation<double> visibility) =>
      FadeTransition(
        opacity: visibility,
        child: ScaleTransition(
          scale: visibility,
          child: Icon(icon, color: color),
        ),
      );
}
