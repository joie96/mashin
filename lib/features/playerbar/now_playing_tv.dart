import 'dart:math' as math;

import 'package:flutter/material.dart' hide RepeatMode;

import '../../app/session/app_session_controller.dart';
import '../../app/shell/session_shell.dart' show AudioOptionsMenu;
import '../../app/theme/app_theme.dart';
import '../core/core_models.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_tv.dart';
import '../shared/selection/tv_section_selection.dart';
import '../shared/widgets/media_formatting.dart';
import '../shared/widgets/media_image.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import '../shared/widgets/tv_action_button_style.dart';
import 'playback_seek_slider.dart';
import 'player_page_tv.dart';

class _TvProgressAnimation extends StatefulWidget {
  const _TvProgressAnimation({
    required this.position,
    required this.timelineIdentity,
    required this.shouldAnimate,
    required this.builder,
  });

  final double position;
  final Object timelineIdentity;
  final bool shouldAnimate;
  final Widget Function(double position) builder;

  @override
  State<_TvProgressAnimation> createState() => _TvProgressAnimationState();
}

class _TvProgressAnimationState extends State<_TvProgressAnimation>
    with SingleTickerProviderStateMixin {
  static const _presentationInterval = Duration(milliseconds: 250);
  static const _maxContinuousStepSeconds = 0.5;
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.position,
  );

  @override
  void didUpdateWidget(covariant _TvProgressAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.shouldAnimate ||
      !oldWidget.shouldAnimate ||
      widget.timelineIdentity != oldWidget.timelineIdentity) {
      _position.value = widget.position;
      return;
    }
    final step = widget.position - oldWidget.position;
    if (step == 0) return;
    if (step > 0 && step <= _maxContinuousStepSeconds) {
      _position.animateTo(widget.position, duration: _presentationInterval);
    } else {
      _position.value = widget.position;
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _position,
    builder: (context, child) => widget.builder(_position.value),
  );
}

class NowPlayingEntryTv extends StatefulWidget {
  const NowPlayingEntryTv({
    super.key,
    required this.session,
    required this.isExpanded,
    required this.coverSlotWidth,
  });

  final AppSessionController session;
  final bool isExpanded;
  final double coverSlotWidth;

  @override
  State<NowPlayingEntryTv> createState() => _NowPlayingEntryTvState();
}

class _NowPlayingEntryTvState extends State<NowPlayingEntryTv> {
  bool _isPlayerOpen = false;

  AppSessionController get session => widget.session;

  Future<void> _openPlayer() async {
    if (_isPlayerOpen || ModalRoute.isCurrentOf(context) != true) return;
    final playbackSession = session;
    _isPlayerOpen = true;
    try {
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          builder: (_) => NowPlayingTv(session: playbackSession),
        ),
      );
    } finally {
      _isPlayerOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session.coreEvents,
    builder: (context, _) {
      final state = session.coreEvents.mediaSessionState;
      final item = state.displayedMedia;
      if (item == null) return const SizedBox.shrink();
      final index = state.queue.currentIndex;
      final queueItem =
          state.playerState.requestedMedia == null &&
              index != null &&
              index >= 0 &&
              index < state.queue.items.length
          ? state.queue.items[index]
          : null;
      final playbackState = state.playerState.playbackState;
      final showsPlaybackBadge =
          queueItem?.mediaItem is Track &&
          (playbackState == PlayState.playing ||
              playbackState == PlayState.paused);
      final source =
          queueItem?.imageUriForSize(128) ?? item.imageUriForSize(128);
      final colors = context.mashinColors;
      final fallback = ColoredBox(
        color: colors.bgTertiary,
        child: const Icon(Icons.music_note_outlined, size: 18),
      );
      return SizedBox(
        height: widget.coverSlotWidth,
        child: TextButton(
          key: const ValueKey('tv-now-playing'),
          style: tvActionButtonStyle(context).copyWith(
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            minimumSize: const WidgetStatePropertyAll(Size.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: _openPlayer,
          child: Semantics(
            label: item.name,
            excludeSemantics: true,
            child: Row(
              children: [
                SizedBox(
                  key: const ValueKey('tv-now-playing-cover'),
                  width: widget.coverSlotWidth,
                  child: Center(
                    child: SizedBox.square(
                      dimension: 28,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (source == null)
                              fallback
                            else
                              MediaImage(
                                source: source,
                                fit: BoxFit.cover,
                                fallback: fallback,
                              ),
                            if (showsPlaybackBadge)
                              Center(
                                child: _PlaybackBadgeTv(
                                  isPlaying: playbackState == PlayState.playing,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.isExpanded)
                  Expanded(
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _PlaybackBadgeTv extends StatefulWidget {
  const _PlaybackBadgeTv({required this.isPlaying});

  final bool isPlaying;

  @override
  State<_PlaybackBadgeTv> createState() => _PlaybackBadgeTvState();
}

class _PlaybackBadgeTvState extends State<_PlaybackBadgeTv>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  // Animation lifecycle follows playback and accessibility settings.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAnimation();
  }

  @override
  void didUpdateWidget(_PlaybackBadgeTv oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateAnimation();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _updateAnimation() {
    final shouldAnimate = widget.isPlaying &&
        TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context);
    if (shouldAnimate && !_animation.isAnimating) {
      _animation.repeat();
    } else if (!shouldAnimate) {
      _animation.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isPlaying) {
      return const Icon(Icons.pause_sharp, size: 14, color: Colors.white);
    }
    return RepaintBoundary(
      child: SizedBox(
        height: 8,
        child: AnimatedBuilder(
          animation: _animation,
          builder: (context, child) {
            final phase = _animation.value * 2 * math.pi;
            return Row(
              key: const ValueKey('tv-playing-equalizer'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 1,
              children: [
                for (final offset in [0, 2 * math.pi / 3, 4 * math.pi / 3])
                  SizedBox(
                    width: 2,
                    height: 5 + 3 * math.sin(2 * phase + offset),
                    child: const ColoredBox(color: Colors.white),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class NowPlayingTv extends StatefulWidget {
  const NowPlayingTv({super.key, required this.session});

  final AppSessionController session;

  @override
  State<NowPlayingTv> createState() => _NowPlayingTvState();
}

class _NowPlayingTvState extends State<NowPlayingTv> {
  static const double _queueTileWidth = 172;
  static const double _otherQueueTileWidth = 152;
  static const double _currentQueueArtworkSize = 156;
  static const double _otherQueueArtworkSize = 136;
  final _transportFocus = FocusNode(debugLabel: 'TV transport');
  final _queueFocus = FocusScopeNode(debugLabel: 'TV queue');
  final _queueScroll = ScrollController();
  final _queueSelection = TvSelectionController();
  (int, String)? _queueAnchor;
  (String, String)? _backdropIdentity;
  Future<String?>? _backdrop;

  @override
  void dispose() {
    _transportFocus.dispose();
    _queueFocus.dispose();
    _queueScroll.dispose();
    _queueSelection.dispose();
    super.dispose();
  }

  // Route actions use the session's existing playback and library commands.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Aktion konnte nicht ausgeführt werden.'),
          ),
        );
      }
    }
  }

  Future<void> _addToPlaylist(Track track) async {
    final userData = widget.session.userDataController;
    if (userData == null) return;
    final action = await showTvContextMenu(
      context: context,
      title: 'Zu Wiedergabeliste hinzufügen',
      actions: [
        for (final playlist in userData.playlists.where(
          (item) => item.isEditable,
        ))
          ContextMenuAction(
            label: playlist.name,
            icon: Icons.playlist_play_outlined,
            onSelected: () =>
                userData.addPlaylistTracks(playlist.itemId, [track]),
          ),
      ],
    );
    if (mounted && action != null) await _run(() async => action.onSelected());
  }

  Future<void> _showOptions() async {
    final session = widget.session;
    final profile = await showDialog<String>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: context.mashinColors.bgSecondary,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: SizedBox(
          width: 320,
          child: AudioOptionsMenu(
            selectedAudioProfile: session.audioProfile,
            onSelected: (profile) => Navigator.of(context).pop(profile),
            usesTvNavigation: true,
          ),
        ),
      ),
    );
    if (mounted && profile != null && profile != session.audioProfile) {
      await _run(() => session.setAudioProfile(profile));
    }
  }

  // Position changes rebuild only the seek control, not the artwork and queue.
  @override
  Widget build(BuildContext context) {
    final events = widget.session.coreEvents;
    final userData = widget.session.userDataController;
    return ListenableBuilder(
      listenable: Listenable.merge([
        events,
        events.queueChanges,
        userData?.favoritesChanges,
        userData?.playlistsChanges,
      ]),
      builder: (context, _) {
        final state = events.mediaSessionState;
        final queue = state.queue;
        final index = queue.currentIndex;
        final current =
            index != null && index >= 0 && index < queue.items.length
            ? queue.items[index]
            : null;
        final item = state.displayedMedia;
        final track = item is Track ? item : null;
        final cover = state.playerState.requestedMedia == null
            ? current?.imageUriForSize(512) ?? item?.imageUriForSize(512)
            : item?.imageUriForSize(512);
        final backdrop = tvArtistBackdrop(
          track?.artists.firstOrNull,
          widget.session.coreBridge,
        );
        if (_backdropIdentity != backdrop?.identity) {
          _backdropIdentity = backdrop?.identity;
          _backdrop = backdrop?.load();
        }
        return PlayerPageTv(
          transportFocus: _transportFocus,
          onQueueExpanded: () => _revealQueueAnchor(shouldFocus: true),
          onQueueCollapsed: _queueSelection.clear,
          backdrop: FutureBuilder<String?>(
            key: ValueKey(_backdropIdentity),
            future: _backdrop,
            builder: (context, snapshot) => _image(snapshot.data ?? cover),
          ),
          heading: _buildHeading(context, item, cover),
          progress: PlaybackProgressBuilder(
            coreEvents: events,
            builder: (context, player) =>
                _buildProgress(context, player, current),
          ),
          compactSummary: _buildCompactSummary(context, item, cover, current),
          controls: _buildControls(context, state, track),
          queue: TvSectionSelection(
            controller: _queueSelection,
            child: _buildQueue(queue, index),
          ),
        );
      },
    );
  }

  Widget _buildHeading(BuildContext context, MediaItem? item, String? cover) {
    final theme = Theme.of(context).textTheme;
    final artists = _artists(item);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: 12,
      children: [
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                item?.name ?? 'Keine Wiedergabe',
                style: theme.headlineLarge,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (artists != null)
                Text(
                  artists,
                  style: theme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        SizedBox.square(
          dimension: 64,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: _image(cover, showFallback: true),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactSummary(
    BuildContext context,
    MediaItem? item,
    String? cover,
    QueueItem? current,
  ) {
    final theme = Theme.of(context).textTheme;
    final artists = _artists(item);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          spacing: 12,
          children: [
            SizedBox.square(
              dimension: 48,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: _image(cover, showFallback: true),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    item?.name ?? 'Keine Wiedergabe',
                    style: theme.titleLarge?.copyWith(color: Colors.white),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (artists != null)
                    Text(
                      artists,
                      style: theme.bodyMedium?.copyWith(color: Colors.white70),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
        PlaybackProgressBuilder(
          coreEvents: widget.session.coreEvents,
          builder: (context, player) =>
              _buildProgress(context, player, current, isCompact: true),
        ),
      ],
    );
  }

  Widget _buildProgress(
    BuildContext context,
    PlayerState player,
    QueueItem? current, {
    bool isCompact = false,
  }) {
    final duration =
        (player.durationMillis ?? (current?.duration ?? 0) * 1000) / 1000;
    final position = ((player.positionMillis ?? 0) / 1000).clamp(0.0, duration);
    final accent = context.mashinColors.accent;
    final track = _TvProgressAnimation(
      timelineIdentity: (
        current?.queueItemId,
        player.currentQueueItemId,
        player.activeMode,
        duration,
      ),
      position: position,
      shouldAnimate:
          player.playbackState == PlayState.playing &&
          player.requestedMedia == null &&
          player.positionMillis != null &&
          !MediaQuery.disableAnimationsOf(context),
      builder: (displayPosition) => isCompact
          ? LinearProgressIndicator(
              value: duration > 0 ? displayPosition / duration : 0,
              color: Colors.white70,
              backgroundColor: Colors.white24,
              minHeight: 3,
              borderRadius: BorderRadius.circular(2),
              stopIndicatorRadius: 0,
              trackGap: 0,
              semanticsLabel: 'Wiedergabefortschritt',
            )
          : PlaybackSeekSlider(
              key: ValueKey(current?.queueItemId),
              value: position,
              displayValue: displayPosition,
              max: duration > 0 ? duration : 1,
              enabled: duration > 0 && player.requestedMedia == null,
              bufferedValue: (player.bufferedPositionMillis ?? 0) / 1000,
              keyboardSeekDelay: const Duration(milliseconds: 250),
              onSeek: (seconds) =>
                  _run(() => widget.session.coreBridge.transportSeek(seconds)),
            ),
    );
    if (isCompact) return track;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(formatDuration(position.toInt())),
            Text('-${formatDuration((duration - position).toInt())}'),
          ],
        ),
        SizedBox(
          height: 40,
          child: SliderTheme(
            data: SliderTheme.of(
              context,
            ).copyWith(activeTrackColor: accent, thumbColor: accent),
            child: track,
          ),
        ),
      ],
    );
  }

  Widget _buildControls(
    BuildContext context,
    MediaSessionState state,
    Track? track,
  ) {
    final bridge = widget.session.coreBridge;
    final userData = widget.session.userDataController;
    final colors = context.mashinColors;
    final queue = state.queue;
    final isPlaying = state.playerState.playbackState == PlayState.playing;
    final isFavorite =
        track != null && (userData?.isFavorite(track) ?? track.favorite);
    final nextRepeat = switch (queue.repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };

    Widget button(
      IconData icon,
      String label,
      VoidCallback? action, {
      bool isSelected = false,
      bool isPrimary = false,
    }) {
      final foreground = WidgetStateProperty.resolveWith<Color>((states) {
        if (states.contains(WidgetState.disabled)) return colors.textTertiary;
        if (isPrimary) return colors.onAccent;
        if (states.contains(WidgetState.focused)) return colors.bgPrimary;
        return isSelected ? colors.accent : colors.textPrimary;
      });
      final control = IconButton(
        tooltip: label,
        focusNode: isPrimary ? _transportFocus : null,
        autofocus: isPrimary,
        isSelected: isSelected,
        style: ButtonStyle(
          foregroundColor: foreground,
          iconColor: foreground,
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (isPrimary) return colors.accent;
            if (states.contains(WidgetState.focused)) return colors.textPrimary;
            return Colors.transparent;
          }),
          side: WidgetStateProperty.resolveWith(
            (states) => isPrimary && states.contains(WidgetState.focused)
                ? BorderSide(color: colors.onAccent, width: 2)
                : BorderSide.none,
          ),
          shape: const WidgetStatePropertyAll(CircleBorder()),
          fixedSize: WidgetStatePropertyAll(Size.square(isPrimary ? 52 : 44)),
        ),
        onPressed: action,
        icon: Icon(icon, size: isPrimary ? 32 : 24),
      );
      if (!isPrimary) return control;
      return ListenableBuilder(
        listenable: _transportFocus,
        builder: (context, child) => AnimatedScale(
          scale: _transportFocus.hasFocus ? 1 : 0.88,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: child,
        ),
        child: control,
      );
    }

    Widget group(List<Widget> children, Alignment alignment) => FittedBox(
      alignment: alignment,
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: children,
      ),
    );

    return Row(
      children: [
        Expanded(
          child: group([
            button(
              isFavorite ? Icons.favorite : Icons.favorite_border,
              'Favorit',
              track == null || userData == null
                  ? null
                  : () => _run(() async {
                      await userData.setFavorite([track], !isFavorite);
                    }),
              isSelected: isFavorite,
            ),
            button(
              Icons.add,
              'Zu Wiedergabeliste hinzufügen',
              track != null &&
                      (userData?.playlists.any((item) => item.isEditable) ??
                          false)
                  ? () => _addToPlaylist(track)
                  : null,
            ),
          ], Alignment.centerLeft),
        ),
        Expanded(
          flex: 2,
          child: group([
            button(
              Icons.shuffle_outlined,
              'Zufällig',
              () => _run(() => bridge.transportShuffle(!queue.shuffleEnabled)),
              isSelected: queue.shuffleEnabled,
            ),
            button(
              Icons.skip_previous_sharp,
              'Vorheriger Titel',
              () => _run(bridge.transportPrevious),
            ),
            button(
              isPlaying ? Icons.pause_sharp : Icons.play_arrow_sharp,
              isPlaying ? 'Pause' : 'Abspielen',
              () => _run(
                isPlaying ? bridge.transportPause : bridge.transportPlay,
              ),
              isPrimary: true,
            ),
            button(
              Icons.skip_next_sharp,
              'Nächster Titel',
              () => _run(bridge.transportNext),
            ),
            button(
              queue.repeatMode == RepeatMode.one
                  ? Icons.repeat_one_outlined
                  : Icons.repeat_outlined,
              'Wiederholen',
              () => _run(() => bridge.transportRepeatMode(nextRepeat)),
              isSelected: queue.repeatMode != RepeatMode.off,
            ),
          ], Alignment.center),
        ),
        Expanded(
          child: group([
            button(Icons.mic_none_outlined, 'Songtext', () {}),
            button(
              Icons.cell_tower_outlined,
              'Autoplay',
              () => _run(() => bridge.setAutoplay(!queue.autoplayEnabled)),
              isSelected: queue.autoplayEnabled,
            ),
            button(Icons.tune_outlined, 'Audiooptionen', _showOptions),
          ], Alignment.centerRight),
        ),
      ],
    );
  }

  Widget _buildQueue(Queue queue, int? currentIndex) {
    final start =
        currentIndex != null &&
            currentIndex >= 0 &&
            currentIndex < queue.items.length
        ? currentIndex
        : 0;
    final anchor = queue.items.isEmpty
        ? null
        : (start, queue.items[start].queueItemId);
    if (_queueAnchor != anchor) {
      _queueAnchor = anchor;
      final shouldFocus = _queueFocus.hasFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _queueAnchor == anchor) {
          _revealQueueAnchor(shouldFocus: shouldFocus && _queueFocus.hasFocus);
        }
      });
    }
    return FocusScope(
      node: _queueFocus,
      child: LayoutBuilder(
        builder: (context, constraints) {
          double tileHeight(double artworkSize) => TvMediaCard.heightFor(
            context,
            artworkSize: artworkSize,
            isHorizontal: false,
            maxDetailLines: 1,
          );
          final shelfHeight = tileHeight(_currentQueueArtworkSize);
          final otherTileHeight = tileHeight(_otherQueueArtworkSize);
          return TvMediaSection.builder(
            title: null,
            tileWidth: _queueTileWidth,
            scrollController: _queueScroll,
            scrollPadding: EdgeInsets.symmetric(
              horizontal: ((constraints.maxWidth - _queueTileWidth) / 2).clamp(
                0.0,
                double.infinity,
              ),
            ),
            shelfHeight: shelfHeight,
            itemCount: queue.items.length,
            emptyText: 'Warteschlange ist leer',
            itemBuilder: (context, index) {
              final entry = queue.items[index];
              final isCurrent = index == currentIndex;
              final artwork = _image(
                entry.imageUriForSize(256),
                showFallback: true,
              );
              final card = TvMediaCard(
                key: ValueKey(entry.queueItemId),
                artworkSize: isCurrent
                    ? _currentQueueArtworkSize
                    : _otherQueueArtworkSize,
                maxDetailLines: 1,
                hasIdleBackground: false,
                isCurrentQueueItem: isCurrent,
                item: TvMediaTile(
                  mediaItem: entry.mediaItem,
                  selectionKey: entry.queueItemId,
                  buildSelectionActions: (_) => _buildQueueActions(queue),
                  title: entry.mediaItem.name.isEmpty
                      ? entry.name
                      : entry.mediaItem.name,
                  subtitle: _artists(entry.mediaItem),
                  artwork: isCurrent
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            artwork,
                            const ColoredBox(
                              color: Colors.black45,
                              child: Icon(
                                Icons.graphic_eq,
                                color: Colors.white,
                                size: 32,
                              ),
                            ),
                          ],
                        )
                      : artwork,
                  onOpen: () => _run(
                    () => widget.session.coreBridge.selectQueueItem(
                      entry.queueItemId,
                    ),
                  ),
                ),
              );
              return SizedBox(
                height: shelfHeight,
                child: Center(
                  child: SizedBox(
                    width: isCurrent ? _queueTileWidth : _otherQueueTileWidth,
                    height: isCurrent ? shelfHeight : otherTileHeight,
                    child: card,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  List<ContextMenuAction> _buildQueueActions(Queue queue) {
    final selected = _queueSelection.selectedKeys;
    final entries = queue.items
        .where((entry) => selected.contains(entry.queueItemId))
        .toList();
    if (entries.isEmpty) return [];
    final ids = entries.map((entry) => entry.queueItemId).toList();
    final bridge = widget.session.coreBridge;
    final userData = widget.session.userDataController;
    final detailTile = sessionMediaTileBuilder(
      context,
      bridge,
      userDataController: userData,
    );
    return [
      ContextMenuAction(
        label: 'Abspielen',
        icon: Icons.play_arrow,
        onSelected: () => bridge.selectQueueItem(ids.first),
      ),
      ContextMenuAction(
        label: 'Als Nächstes spielen',
        icon: Icons.keyboard_return,
        iconQuarterTurns: 2,
        onSelected: () async {
          for (final id in ids.reversed) {
            await bridge.moveQueueItem(id, 0);
          }
        },
      ),
      ContextMenuAction(
        label: 'Als Letztes spielen',
        icon: Icons.last_page,
        onSelected: () async {
          for (final id in ids) {
            await bridge.moveQueueItemToEnd(id);
          }
        },
      ),
      ContextMenuAction(
        label: 'Aus Queue entfernen',
        icon: Icons.remove_circle_outline,
        isDestructive: true,
        onSelected: () => bridge.deleteQueueItems(ids),
      ),
      ...tvMediaContextActions(
        entries.map((entry) => entry.mediaItem).toList(),
        (media) => detailTile(media).onOpen?.call(),
        userData,
      ),
    ];
  }

  // Position the confirmed queue cursor before requesting focus on its lazy tile.
  void _revealQueueAnchor({required bool shouldFocus}) {
    final anchor = _queueAnchor;
    if (anchor == null) {
      if (shouldFocus) _queueFocus.requestFocus();
      return;
    }
    if (!_queueScroll.hasClients) return;
    final position = _queueScroll.position;
    final offset =
        (anchor.$1 * (_queueTileWidth + TvMediaSection.columnSpacing)).clamp(
          0.0,
          position.maxScrollExtent,
        );
    if (position.pixels != offset) _queueScroll.jumpTo(offset);
    if (!shouldFocus) return;

    final key = ValueKey(anchor.$2);
    FocusNode? findAnchorFocus() => _queueFocus.traversalDescendants
        .where(
          (node) =>
              node.context?.findAncestorWidgetOfExactType<TvMediaCard>()?.key ==
              key,
        )
        .firstOrNull;
    if (findAnchorFocus() case final target?) {
      target.requestFocus();
    } else {
      _queueFocus.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _queueFocus.hasFocus && _queueAnchor == anchor) {
          findAnchorFocus()?.requestFocus();
        }
      });
    }
  }

  String? _artists(MediaItem? item) => item is Track && item.artists.isNotEmpty
      ? item.artists.map((artist) => artist.name).join(', ')
      : null;

  Widget _image(String? source, {bool showFallback = false}) {
    final fallback = showFallback
        ? const ColoredBox(
            color: Colors.black26,
            child: Icon(Icons.music_note_outlined),
          )
        : const SizedBox.expand();
    return source == null
        ? fallback
        : MediaImage(source: source, fit: BoxFit.cover, fallback: fallback);
  }
}
