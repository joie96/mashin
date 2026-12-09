import 'dart:async';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../features/shared/selection/selection_controller.dart';
import '../../features/shared/context_menu/context_menu_controller.dart';
import '../../features/shared/context_menu/context_menu_desktop.dart';
import '../../features/shared/widgets/media_link_text.dart';
import '../../features/core/core_events.dart';
import '../../features/shared/widgets/overlay_lifecycle.dart';
import '../../features/core/core_models.dart';
import '../../features/playerbar/playback_seek_slider.dart';
import '../../features/queue/queue_overlay.dart';
import '../../features/queue/queue_overlay_desktop.dart';
import '../../features/playlist/playlist_name_dialog.dart';
import '../../features/core/core_userdata.dart';
import '../../features/shared/widgets/media_image.dart';
import 'package:go_router/go_router.dart';

import '../navigation/app_router.dart';
import '../theme/app_theme.dart';

import 'session_shell.dart';

class DesktopShell extends SessionShell {
  const DesktopShell({
    super.key,
    required super.session,
    required super.navigatorKey,
    required super.navigationObserver,
    required super.child,
  });

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends SessionShellState<DesktopShell> {
  static const double _sidebarWidth = 250;
  static const double _fixedSidebarMinWidth = 900;
  final _desktopSearchController = TextEditingController();

  @override
  DesktopContextMenuPresenter get contextMenuPresenter =>
      const DesktopContextMenuPresenter();

  @override
  void dispose() {
    _desktopSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasFixedSidebar =
        MediaQuery.sizeOf(context).width >= _fixedSidebarMinWidth;
    return Scaffold(
      backgroundColor: context.mashinColors.bgPrimary,
      drawer: hasFixedSidebar
          ? null
          : Drawer(
              width: _sidebarWidth,
              child: Builder(
                builder: (context) =>
                    _buildDesktopSidebar(context, isDrawer: true),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: Builder(
          builder: (context) =>
              _buildDesktopLayout(context, hasFixedSidebar: hasFixedSidebar),
        ),
      ),
    );
  }

  void _openQueueOverlay() =>
      setState(() => isQueueOverlayOpen = !isQueueOverlayOpen);

  void _closeQueueOverlay() {
    if (isQueueOverlayOpen) setState(() => isQueueOverlayOpen = false);
  }

  List<Playlist> get _sidebarPlaylists =>
      userDataController?.playlists ?? const <Playlist>[];

  bool get _isLoadingSidebarPlaylists =>
      userDataController?.isLoadingPlaylists ?? false;

  Widget _buildDesktopSidebar(BuildContext context, {required bool isDrawer}) {
    final colors = context.mashinColors;
    final currentSection = AppRoutes.sectionForLocation(
      GoRouterState.of(context).uri.path,
    );
    void navigate(VoidCallback action) {
      if (isDrawer) Scaffold.of(context).closeDrawer();
      action();
    }

    return Container(
      width: _sidebarWidth,
      color: colors.bgSecondary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 44),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              'Mashin',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 22),
          _DesktopNavItem(
            label: 'Home',
            icon: Icons.home_outlined,
            selected: currentSection == AppSection.home,
            onTap: () => navigate(() => select(AppSection.home)),
          ),
          _DesktopNavItem(
            label: 'Entdecken',
            icon: Icons.explore_outlined,
            selected: currentSection == AppSection.explore,
            onTap: () => navigate(() => select(AppSection.explore)),
          ),
          _DesktopNavItem(
            label: 'Favoriten',
            icon: Icons.favorite_outlined,
            selected: currentSection == AppSection.favorites,
            onTap: () => navigate(() => select(AppSection.favorites)),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 8, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Playlists',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_isLoadingSidebarPlaylists)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.textSecondary,
                    ),
                  ),
                if (_isLoadingSidebarPlaylists) const SizedBox(width: 4),
                Transform.translate(
                  offset: const Offset(0, 0),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: IconButton(
                      tooltip: 'Wiedergabeliste erstellen',
                      onPressed: _createPlaylist,
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.add, size: 15),
                      constraints: const BoxConstraints.tightFor(
                        width: 24,
                        height: 24,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              prototypeItem: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: DesktopSidebarPlaylistContent(
                  title: 'Playlist',
                  metadata: '0 Titel',
                  cover: SizedBox.shrink(),
                ),
              ),
              scrollCacheExtent: const ScrollCacheExtent.viewport(1),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              itemCount: _sidebarPlaylists.length,
              itemBuilder: (BuildContext context, int index) {
                final Playlist playlist = _sidebarPlaylists[index];

                return _DesktopSidebarPlaylistItem(
                  key: ValueKey((playlist.provider, playlist.itemId)),
                  playlist: playlist,
                  userDataController: userDataController,
                  onTap: () => navigate(() => _openPlaylist(playlist)),
                  onPlay: () => _playSidebarPlaylist(playlist),
                  onContextMenu: (Offset position) =>
                      _showSidebarPlaylistMenu(playlist, position),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context, {
    required bool hasFixedSidebar,
  }) {
    final colors = context.mashinColors;
    return Stack(
      children: <Widget>[
        Column(
          children: <Widget>[
            Expanded(
              child: Row(
                children: <Widget>[
                  if (hasFixedSidebar) ...[
                    _buildDesktopSidebar(context, isDrawer: false),
                    VerticalDivider(width: 1, color: colors.border),
                  ],
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        _DesktopTopBar(
                          canGoBack: canGoBack,
                          onBack: _onBack,
                          onOpenSidebar: hasFixedSidebar
                              ? null
                              : Scaffold.of(context).openDrawer,
                          onThemeChanged: _setThemePreference,
                          onLogout: _logout,
                          themePreference: widget.session.themePreference,
                          searchController: _desktopSearchController,
                          onSearchChanged: _onDesktopSearchChanged,
                          onSearchSubmitted: _submitDesktopSearch,
                          onClearSearch: _clearDesktopSearch,
                        ),
                        Expanded(
                          child: Container(
                            color: colors.bgPrimary,
                            child: widget.child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            MediaSessionScope(
              mediaSessionChanges: coreEvents,
              child: QueueUiScope(
                mediaSessionChanges: coreEvents,
                builder: (BuildContext context) => DesktopCurrentTrackInfo(
                  trackTitle: currentTrackTitle,
                  trackSubtitle: currentTrackSubtitle,
                  currentTrackArtist: currentTrack?.artists.firstOrNull,
                  trackCoverUrl: currentTrackCoverUrl,
                  currentTrack: currentTrack,
                  userDataController: userDataController,
                  onOpenArtist: openArtist,
                ),
              ),
              builder: (BuildContext context, Widget? currentTrackInfo) =>
                  _DesktopPlayerBar(
                    coreEvents: coreEvents,
                    onOpenPlaybackDevices:
                      widget.session.selectedRemotePlayerIds.isEmpty
                      ? null
                      : showPlaybackDevices,
                    currentTrackInfo:
                        currentTrackInfo ?? const SizedBox.shrink(),
                    playStateType:
                        coreEvents.mediaSessionState.playerState.playbackState,
                    playbackState: coreEvents.mediaSessionState.playerState,
                    playbackQueue: coreEvents.mediaSessionState.queue,
                    dontStopTheMusicEnabled:
                        coreEvents.mediaSessionState.queue.autoplayEnabled,
                    maxSeconds: currentTrackMaxSeconds,
                    isQueueOpen: isQueueOverlayOpen,
                    onTogglePlayPause: togglePlayPause,
                    onPrevious: playPrevious,
                    onNext: playNext,
                    onToggleShuffle: toggleShuffle,
                    onToggleRepeatMode: toggleRepeatMode,
                    onToggleDontStopTheMusic: toggleDontStopTheMusic,
                    onToggleMute: toggleMute,
                    onSeek: seek,
                    onVolumeChanged: _setVolume,
                    onOpenQueue: _openQueueOverlay,
                    onOpenAudioOptions: showAudioOptions,
                  ),
            ),
          ],
        ),
        OverlayLifecycle(
          isActive: isQueueOverlayOpen,
          builder: (context, hasEntered, onAnimationEnd) => QueueUiScope(
            mediaSessionChanges: coreEvents.queueChanges,
            builder: (BuildContext context) => QueueOverlay(
              isOpen: hasEntered && isQueueOverlayOpen,
              bottomInset: _DesktopPlayerBar.barHeight,
              maxWidth: 1400,
              hasTopBorder: true,
              onClose: _closeQueueOverlay,
              onAnimationEnd: onAnimationEnd,
              buildContent: (_, _) => QueueOverlayDesktop(
                trackTitle: currentTrackTitle,
                trackSubtitle: currentTrackSubtitle,
                trackCoverUrl: currentQueueCoverUrl,
                queueTrackCountText: queueTrackCountText,
                queueTotalDurationText: queueTotalDurationText,
                dontStopTheMusicEnabled:
                    coreEvents.mediaSessionState.queue.autoplayEnabled,
                queueItems: coreEvents.mediaSessionState.queue.items,
                currentQueueIndex:
                    coreEvents.mediaSessionState.queue.currentIndex,
                coreBridge: coreBridge,
                coreEvents: coreEvents,
                userDataController: userDataController,
                onClose: _closeQueueOverlay,
                onToggleDontStopTheMusic: toggleDontStopTheMusic,
                onOpenArtist: _openArtistFromQueue,
                onOpenAlbum: _openAlbumFromQueue,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openArtistFromQueue(Artist artist) async {
    _closeQueueOverlay();
    await Future<void>.delayed(QueueOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openArtist(artist);
  }

  Future<void> _openAlbumFromQueue(Album album) async {
    _closeQueueOverlay();
    await Future<void>.delayed(QueueOverlay.animationDuration);
    if (!mounted) {
      return;
    }
    openAlbum(album);
  }

  void _openPlaylist(Playlist playlist) {
    context.push(AppRoutes.playlist(playlist));
  }

  /// Desktop search and playlist actions

  void _onDesktopSearchChanged(String value) {
    // Rebuild keeps clear button visibility in sync while typing.
    setState(() {});
  }

  void _submitDesktopSearch(String value) {
    final trimmed = value.trim();
    context.go(
      Uri(
        path: AppRoutes.search,
        queryParameters: <String, String>{if (trimmed.isNotEmpty) 'q': trimmed},
      ).toString(),
    );
  }

  void _clearDesktopSearch() {
    _desktopSearchController.clear();
    context.go(AppRoutes.search);
  }

  Future<void> _createPlaylist() async {
    final UserData? controller = userDataController;
    if (controller == null || !mounted) {
      return;
    }

    final String? name = await showPlaylistNameDialog(context: context);
    if (name != null) {
      await controller.createPrivatePlaylist(name);
    }
  }

  Future<void> _renamePlaylist(Playlist playlist) async {
    final UserData? controller = userDataController;
    if (controller == null || !mounted || !playlist.isEditable) {
      return;
    }

    final String? name = await showPlaylistNameDialog(
      context: context,
      playlist: playlist,
    );
    if (name != null) {
      await controller.renamePlaylist(playlist, name);
    }
  }

  Future<void> _showSidebarPlaylistMenu(
    Playlist playlist,
    Offset position,
  ) async {
    if (!playlist.isEditable) {
      return;
    }
    await const DesktopContextMenuPresenter().showContextMenu(
      context: context,
      globalPosition: position,
      actions: <ContextMenuAction>[
        ContextMenuAction(
          label: 'Abspielen',
          icon: Icons.play_arrow,
          onSelected: () => _playSidebarPlaylist(playlist),
          isEnabled: _playlistTracks(playlist).isNotEmpty,
        ),
        ContextMenuAction(
          label: 'Zufällig abspielen',
          icon: Icons.shuffle_outlined,
          onSelected: () => _shuffleSidebarPlaylist(playlist),
          isEnabled: _playlistTracks(playlist).isNotEmpty,
        ),
        ContextMenuAction(
          label: 'Als Nächstes spielen',
          icon: Icons.keyboard_return,
          iconQuarterTurns: 2,
          onSelected: () => _playSidebarPlaylistNext(playlist),
          isEnabled: _playlistTracks(playlist).isNotEmpty,
        ),
        ContextMenuAction(
          label: 'Als Letztes spielen',
          icon: Icons.last_page,
          onSelected: () => _playSidebarPlaylistLast(playlist),
          isEnabled: _playlistTracks(playlist).isNotEmpty,
        ),
        const ContextMenuAction.separator(),
        ContextMenuAction(
          label: 'Umbenennen',
          icon: Icons.edit_outlined,
          onSelected: () => _renamePlaylist(playlist),
          isEnabled: playlist.isEditable,
        ),
        ContextMenuAction(
          label: 'Cover aktualisieren',
          icon: Icons.image_outlined,
          onSelected: () =>
              userDataController!.refreshPrivatePlaylistCover(playlist),
          isEnabled: playlist.isEditable,
        ),
        ContextMenuAction(
          label: 'Löschen',
          icon: Icons.delete_outline,
          onSelected: () => _deleteSidebarPlaylist(playlist),
          isEnabled: playlist.isEditable,
          isDestructive: true,
        ),
      ],
    );
  }

  List<Track> _playlistTracks(Playlist playlist) {
    return userDataController?.tracksForPlaylist(playlist.itemId) ??
        const <Track>[];
  }

  Future<void> _playSidebarPlaylist(Playlist playlist) async {
    final List<Track> tracks = _playlistTracks(playlist);
    if (tracks.isNotEmpty) await coreBridge.queuePlayMedia(tracks);
  }

  Future<void> _shuffleSidebarPlaylist(Playlist playlist) async {
    final List<Track> tracks = _playlistTracks(playlist);
    if (tracks.isNotEmpty) {
      await coreBridge.queuePlayMedia(tracks, shuffle: true);
    }
  }

  Future<void> _playSidebarPlaylistNext(Playlist playlist) async {
    final List<Track> tracks = _playlistTracks(playlist);
    if (tracks.isNotEmpty) {
      await coreBridge.queuePlayMedia(tracks, option: QueueOption.next);
    }
  }

  Future<void> _playSidebarPlaylistLast(Playlist playlist) async {
    final List<Track> tracks = _playlistTracks(playlist);
    if (tracks.isNotEmpty) {
      await coreBridge.queuePlayMedia(tracks, option: QueueOption.add);
    }
  }

  Future<void> _deleteSidebarPlaylist(Playlist playlist) async {
    final UserData? controller = userDataController;
    if (controller == null || !playlist.isEditable || !mounted) return;

    final bool confirmed = await showDeletePlaylistDialog(
      context: context,
      playlistName: playlist.name,
    );
    if (confirmed) {
      await SelectionController.instance.runAndClearSelection(
        () => controller.removePlaylist(playlist),
      );
    }
  }

  void _setThemePreference(ThemePreference preference) {
    unawaited(widget.session.setThemePreference(preference));
  }

  Future<void> _logout() async {
    try {
      await widget.session.logout();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Abmelden fehlgeschlagen. Bitte erneut versuchen.'),
        ),
      );
    }
  }

  void _onBack() {
    popNavigationRoute();
  }

  Future<void> _setVolume(double next) async {
    final int safeVolume = next.round().clamp(0, 100);
    try {
      await coreBridge.setVolume(safeVolume);
    } catch (error, stackTrace) {
      coreBridge.log(
        LogLevelPreference.error,
        'AppShell',
        'Set volume failed: $error | $stackTrace',
      );
    }
  }
}

class _DesktopTopBar extends StatelessWidget {
  final bool canGoBack;
  final VoidCallback onBack;
  final VoidCallback? onOpenSidebar;
  final ValueChanged<ThemePreference> onThemeChanged;
  final Future<void> Function() onLogout;
  final ThemePreference themePreference;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onClearSearch;

  const _DesktopTopBar({
    required this.canGoBack,
    required this.onBack,
    required this.onOpenSidebar,
    required this.onThemeChanged,
    required this.onLogout,
    required this.themePreference,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onClearSearch,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Container(
      height: 62,
      decoration: BoxDecoration(
        color: colors.bgPrimary,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: <Widget>[
          const SizedBox(width: 22),
          if (onOpenSidebar != null)
            IconButton(
              tooltip: 'Navigation öffnen',
              onPressed: onOpenSidebar,
              icon: const Icon(Icons.menu_outlined),
            ),
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              hoverColor: colors.hover,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              onTap: canGoBack ? onBack : null,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  Icons.chevron_left_outlined,
                  color: canGoBack ? colors.textSecondary : colors.textTertiary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: SizedBox(
              height: 36,
              child: TextField(
                controller: searchController,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Künstler:innen, Songs, Alben ...',
                  hintStyle: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 14,
                  ),
                  prefixIcon: const Icon(Icons.search_outlined, size: 18),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 38,
                    minHeight: 36,
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (searchController.text.trim().isNotEmpty)
                        IconButton(
                          tooltip: 'Leeren',
                          onPressed: onClearSearch,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          icon: const Icon(Icons.close_outlined, size: 16),
                        ),
                      IconButton(
                        tooltip: 'Suchen',
                        onPressed: () =>
                            onSearchSubmitted(searchController.text),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        icon: const Icon(Icons.search_outlined, size: 16),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                  filled: true,
                  fillColor: colors.bgSecondary,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 0,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: onSearchChanged,
                onSubmitted: onSearchSubmitted,
              ),
            ),
          ),
          const SizedBox(width: 14),
          IconButton(
            tooltip: 'Theme wechseln',
            onPressed: () => onThemeChanged(switch (themePreference) {
              ThemePreference.light => ThemePreference.dark,
              ThemePreference.dark => ThemePreference.system,
              ThemePreference.system => ThemePreference.light,
            }),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            visualDensity: VisualDensity.standard,
            icon: Icon(switch (themePreference) {
              ThemePreference.light => Icons.light_mode_outlined,
              ThemePreference.dark => Icons.dark_mode_outlined,
              ThemePreference.system => Icons.brightness_auto_outlined,
            }, size: 18),
          ),
          const SizedBox(width: 12),
          Builder(
            builder: (BuildContext buttonContext) => IconButton(
              tooltip: 'Benutzermenü',
              onPressed: () =>
                  const DesktopContextMenuPresenter().showContextMenu(
                    context: context,
                    anchorContext: buttonContext,
                    actions: <ContextMenuAction>[
                      ContextMenuAction(
                        label: 'Einstellungen',
                        icon: Icons.settings_outlined,
                        onSelected: () => context.push(AppRoutes.settings),
                      ),
                      ContextMenuAction(
                        label: 'Abmelden',
                        icon: Icons.logout_outlined,
                        onSelected: onLogout,
                      ),
                    ],
                  ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              visualDensity: VisualDensity.standard,
              icon: const Icon(Icons.person_outlined, size: 18),
            ),
          ),
          const SizedBox(width: 24),
        ],
      ),
    );
  }
}

class _DesktopNavItem extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _DesktopNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_DesktopNavItem> createState() => _DesktopNavItemState();
}

class _DesktopNavItemState extends State<_DesktopNavItem> {
  bool _isHovered = false;

  void _setHovered(bool value) {
    if (_isHovered == value) {
      return;
    }
    setState(() {
      _isHovered = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final shouldHighlightSelectionBackground =
        Theme.of(context).platform != TargetPlatform.windows;
    final selectedForeground = shouldHighlightSelectionBackground
        ? colors.onSelection
        : colors.accent;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              color: widget.selected && shouldHighlightSelectionBackground
                  ? colors.selection
                  : _isHovered
                  ? colors.hover
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(
                  widget.icon,
                  size: 20,
                  color: widget.selected
                      ? selectedForeground
                      : colors.textSecondary,
                ),
                const SizedBox(width: 10),
                Text(
                  widget.label,
                  style: TextStyle(
                    color: widget.selected
                        ? selectedForeground
                        : colors.textSecondary,
                    fontWeight: widget.selected
                        ? shouldHighlightSelectionBackground
                              ? FontWeight.w600
                              : FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DesktopSidebarPlaylistContent extends StatelessWidget {
  const DesktopSidebarPlaylistContent({
    super.key,
    required this.title,
    required this.metadata,
    required this.cover,
  });

  final String title;
  final String metadata;
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(width: 40, height: 40, child: cover),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textPrimary, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  metadata,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textTertiary, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopSidebarPlaylistItem extends StatefulWidget {
  const _DesktopSidebarPlaylistItem({
    super.key,
    required this.playlist,
    required this.userDataController,
    required this.onTap,
    required this.onPlay,
    required this.onContextMenu,
  });

  final Playlist playlist;
  final UserData? userDataController;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final ValueChanged<Offset> onContextMenu;

  @override
  State<_DesktopSidebarPlaylistItem> createState() =>
      _DesktopSidebarPlaylistItemState();
}

class _DesktopSidebarPlaylistItemState
    extends State<_DesktopSidebarPlaylistItem> {
  bool _isHovered = false;
  bool _isCoverHovered = false;
  bool _isPlayHovered = false;
  List<Track>? _durationTracks;
  int _totalSeconds = 0;

  void _setHovered(bool value) {
    if (_isHovered == value) {
      return;
    }
    setState(() {
      _isHovered = value;
    });
  }

  void _setPlayHovered(bool value) {
    if (_isPlayHovered == value) {
      return;
    }
    setState(() {
      _isPlayHovered = value;
    });
  }

  void _setCoverHovered(bool value) {
    if (_isCoverHovered == value && (value || !_isPlayHovered)) {
      return;
    }
    setState(() {
      _isCoverHovered = value;
      if (!value) {
        _isPlayHovered = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.userDataController;
    if (controller == null) return _buildItem(context);
    return ListenableBuilder(
      listenable: controller.playlistChanges(widget.playlist.itemId),
      builder: (context, _) => _buildItem(context),
    );
  }

  Widget _buildItem(BuildContext context) {
    final colors = context.mashinColors;
    final Playlist playlist = widget.playlist;
    final tracks =
        widget.userDataController?.tracksForPlaylist(playlist.itemId) ??
        const <Track>[];
    final String title = playlist.name.trim().isEmpty
        ? 'Unknown Playlist'
        : playlist.name.trim();
    final String? coverUrl = playlist.imageUriForSize(40)?.trim();
    if (!identical(_durationTracks, tracks)) {
      _durationTracks = tracks;
      _totalSeconds = tracks.fold<int>(0, (sum, track) => sum + track.duration);
    }
    final int hours = _totalSeconds ~/ 3600;
    final int minutes = (_totalSeconds % 3600) ~/ 60;
    final String totalDurationText = hours > 0
        ? '$hours Std. $minutes Min.'
        : '$minutes Min.';
    final String tracksCountText = tracks.length == 1
        ? '1 Titel'
        : '${tracks.length} Titel';
    final String metadataText = '$tracksCountText • $totalDurationText';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onSecondaryTapUp: (TapUpDetails details) =>
              widget.onContextMenu(details.globalPosition),
          child: Container(
            decoration: BoxDecoration(
              color: _isHovered ? colors.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: DesktopSidebarPlaylistContent(
              title: title,
              metadata: metadataText,
              cover: MouseRegion(
                onEnter: (_) => _setCoverHovered(true),
                onExit: (_) => _setCoverHovered(false),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        coverUrl == null || coverUrl.isEmpty
                            ? ColoredBox(color: colors.bgTertiary)
                            : MediaImage(
                                source: coverUrl,
                                fit: BoxFit.cover,
                                cacheWidth:
                                    (40 *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .ceil(),
                                fallback: ColoredBox(color: colors.bgTertiary),
                              ),
                        if (tracks.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              ignoring: !_isCoverHovered,
                              child: AnimatedOpacity(
                                opacity: _isCoverHovered ? 1 : 0,
                                duration: const Duration(milliseconds: 140),
                                child: ColoredBox(
                                  color: Colors.black.withValues(
                                    alpha: colors.coverHoverOverlayOpacity,
                                  ),
                                  child: Center(
                                    child: MouseRegion(
                                      onEnter: (_) => _setPlayHovered(true),
                                      onExit: (_) => _setPlayHovered(false),
                                      child: AnimatedScale(
                                        scale: _isPlayHovered ? 1.08 : 1,
                                        duration: const Duration(
                                          milliseconds: 140,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        child: GestureDetector(
                                          onTap: widget.onPlay,
                                          child: Container(
                                            width: 28,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              color: colors
                                                  .overlayPlayButtonBackground,
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                            child: Icon(
                                              Icons.play_arrow_sharp,
                                              size: 18,
                                              color: colors
                                                  .overlayPlayButtonForeground,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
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
        ),
      ),
    );
  }
}

class _DesktopPlayerBar extends StatelessWidget {
  static const double barHeight = 90;

  final MashinCoreBridgeEvents coreEvents;
  final Widget currentTrackInfo;
  final ValueChanged<BuildContext>? onOpenPlaybackDevices;
  final PlayState playStateType;
  final PlayerState playbackState;
  final Queue playbackQueue;
  final bool dontStopTheMusicEnabled;
  final double maxSeconds;
  final bool isQueueOpen;
  final Future<void> Function() onTogglePlayPause;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;
  final Future<void> Function() onToggleShuffle;
  final Future<void> Function() onToggleRepeatMode;
  final Future<void> Function() onToggleDontStopTheMusic;
  final Future<void> Function() onToggleMute;
  final Future<void> Function(double) onSeek;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onOpenQueue;
  final ValueChanged<BuildContext> onOpenAudioOptions;

  const _DesktopPlayerBar({
    required this.coreEvents,
    required this.onOpenPlaybackDevices,
    required this.currentTrackInfo,
    required this.playStateType,
    required this.playbackState,
    required this.playbackQueue,
    required this.dontStopTheMusicEnabled,
    required this.maxSeconds,
    required this.isQueueOpen,
    required this.onTogglePlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleShuffle,
    required this.onToggleRepeatMode,
    required this.onToggleDontStopTheMusic,
    required this.onToggleMute,
    required this.onSeek,
    required this.onVolumeChanged,
    required this.onOpenQueue,
    required this.onOpenAudioOptions,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final bool hasPlaybackSession = playStateType != PlayState.uninitialized;
    final bool isPlaying = playStateType == PlayState.playing;
    final bool isBusy =
        playStateType == PlayState.buffering ||
        playStateType == PlayState.seeking;
    final bool isShuffleActive = playbackQueue.shuffleEnabled;
    final RepeatMode repeatMode = playbackQueue.repeatMode;
    final bool isRepeatOne = repeatMode == RepeatMode.one;
    final IconData repeatIcon = isRepeatOne
        ? Icons.repeat_one_outlined
        : Icons.repeat_outlined;
    final Color repeatColor = repeatMode == RepeatMode.off
        ? colors.textSecondary
        : colors.accent;
    final double clampedMaxSeconds = maxSeconds.clamp(0, 36000).toDouble();
    final width = MediaQuery.sizeOf(context).width;
    final usesCompactControls = width < 900;
    final transportGap = SizedBox(width: usesCompactControls ? 6 : 12);

    return Container(
      height: barHeight,
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: <Widget>[
            if (width >= 700)
              SizedBox(
                width: usesCompactControls ? 200 : 300,
                child: currentTrackInfo,
              ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                children: <Widget>[
                  const SizedBox(height: 12),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      _TransportControlButton(
                        icon: Icons.shuffle_outlined,
                        size: 32,
                        iconSize: 18,
                        onTap: hasPlaybackSession ? onToggleShuffle : null,
                        color: isShuffleActive
                            ? colors.accent
                            : colors.textSecondary,
                      ),
                      transportGap,
                      _TransportControlButton(
                        icon: Icons.skip_previous_sharp,
                        size: 32,
                        iconSize: 26,
                        onTap: hasPlaybackSession ? onPrevious : null,
                        color: colors.textPrimary,
                      ),
                      transportGap,
                      _HoverScaleControlButton(
                        width: 40,
                        height: 40,
                        onPressed: isBusy
                            ? null
                            : () {
                                onTogglePlayPause();
                              },
                        style: ElevatedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          shape: const CircleBorder(),
                          backgroundColor: colors.accent,
                          foregroundColor: colors.onAccent,
                          disabledBackgroundColor: colors.accent.withValues(
                            alpha: 0.45,
                          ),
                          disabledForegroundColor: colors.onAccent,
                          elevation: 0,
                        ),
                        child: isBusy
                            ? SizedBox(
                                width: 16,
                                height: 16,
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
                                size: 30,
                              ),
                      ),
                      transportGap,
                      _TransportControlButton(
                        icon: Icons.skip_next_sharp,
                        size: 32,
                        iconSize: 26,
                        onTap: hasPlaybackSession ? onNext : null,
                        color: colors.textPrimary,
                      ),
                      transportGap,
                      _TransportControlButton(
                        icon: repeatIcon,
                        size: 32,
                        iconSize: 18,
                        onTap: hasPlaybackSession ? onToggleRepeatMode : null,
                        color: repeatColor,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: PlaybackProgressBuilder(
                      coreEvents: coreEvents,
                      builder: (context, state) {
                        final clampedCurrentSeconds =
                            ((state.positionMillis ?? 0) / 1000)
                                .clamp(
                                  0,
                                  clampedMaxSeconds > 0 ? clampedMaxSeconds : 1,
                                )
                                .toDouble();
                        return Row(
                          children: <Widget>[
                            Text(
                              _formatSeconds(clampedCurrentSeconds),
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 7,
                                    disabledThumbRadius: 7,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 10,
                                  ),
                                  thumbColor: colors.accent,
                                  activeTrackColor: colors.accent,
                                  secondaryActiveTrackColor: colors.accent
                                      .withValues(alpha: 0.35),
                                  inactiveTrackColor: colors.bgTertiary,
                                ),
                                child: PlaybackSeekSlider(
                                  value: clampedCurrentSeconds,
                                  bufferedValue:
                                      clampedMaxSeconds > 0 &&
                                          state.bufferedPositionMillis != null
                                      ? state.bufferedPositionMillis! / 1000
                                      : null,
                                  min: 0,
                                  max: clampedMaxSeconds > 0
                                      ? clampedMaxSeconds
                                      : 1,
                                  enabled:
                                      hasPlaybackSession &&
                                      playbackState.requestedMedia == null,
                                  onSeek: onSeek,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _formatSeconds(clampedMaxSeconds),
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: usesCompactControls ? 260 : 300,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  _PlayerBarIconButton(
                    icon: Icons.queue_music_outlined,
                    onTap: onOpenQueue,
                    color: isQueueOpen ? colors.accent : colors.textSecondary,
                  ),
                  _PlayerBarIconButton(
                    icon: Icons.cell_tower_outlined,
                    onTap: hasPlaybackSession ? onToggleDontStopTheMusic : null,
                    color: dontStopTheMusicEnabled
                        ? colors.accent
                        : colors.textSecondary,
                  ),
                  if (onOpenPlaybackDevices != null)
                    Builder(
                      builder: (buttonContext) => Tooltip(
                        message: 'Wiedergabegerät wechseln',
                        child: _PlayerBarIconButton(
                          icon: Icons.devices_outlined,
                          onTap: () => onOpenPlaybackDevices!(buttonContext),
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  _PlayerBarIconButton(
                    icon: playbackState.muted
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                    onTap: onToggleMute,
                    color: playbackState.muted
                        ? colors.accent
                        : colors.textSecondary,
                  ),
                  SizedBox(
                    width: usesCompactControls ? 60 : 100,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                          disabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 10,
                        ),
                      ),
                      child: Slider(
                        value: playbackState.volume.toDouble().clamp(0, 100),
                        min: 0,
                        max: 100,
                        activeColor: colors.accent,
                        inactiveColor: colors.bgTertiary,
                        onChanged: onVolumeChanged,
                      ),
                    ),
                  ),
                  Builder(
                    builder: (BuildContext buttonContext) =>
                        _PlayerBarIconButton(
                          icon: Icons.tune_outlined,
                          onTap: () => onOpenAudioOptions(buttonContext),
                          color: colors.textSecondary,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DesktopCurrentTrackInfo extends StatelessWidget {
  const DesktopCurrentTrackInfo({
    super.key,
    required this.trackTitle,
    required this.trackSubtitle,
    required this.currentTrackArtist,
    required this.trackCoverUrl,
    required this.currentTrack,
    required this.userDataController,
    required this.onOpenArtist,
  });

  final String trackTitle;
  final String trackSubtitle;
  final Artist? currentTrackArtist;
  final String? trackCoverUrl;
  final Track? currentTrack;
  final UserData? userDataController;
  final ValueChanged<Artist>? onOpenArtist;

  Future<void> _showAddToPlaylistMenu(BuildContext context, Track track) {
    final UserData? controller = userDataController;
    if (controller == null) {
      return Future<void>.value();
    }
    return const DesktopContextMenuPresenter().showContextMenu(
      context: context,
      actions: controller.playlists
          .map(
            (Playlist playlist) => ContextMenuAction(
              label: playlist.name,
              icon: Icons.playlist_play_outlined,
              onSelected: () =>
                  controller.addPlaylistTracks(playlist.itemId, <Track>[track]),
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return SizedBox(
      width: 300,
      child: Row(
        children: <Widget>[
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: colors.bgTertiary,
              borderRadius: BorderRadius.circular(4),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: trackCoverUrl != null
                  ? MediaImage(
                      source: trackCoverUrl!,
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
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  trackTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                MediaLinkText(
                  items: currentTrackArtist == null
                      ? const <MediaItem>[]
                      : <MediaItem>[currentTrackArtist!],
                  fallbackText: trackSubtitle,
                  onItemTap: onOpenArtist == null
                      ? null
                      : (MediaItem item) => onOpenArtist!(item as Artist),
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          ListenableBuilder(
            listenable: Listenable.merge([
              userDataController?.favoritesChanges,
            ]),
            builder: (BuildContext buttonContext, Widget? child) {
              final Track? track = currentTrack;
              final bool isFavorite =
                  track != null &&
                  (userDataController?.isFavorite(track) ?? track.favorite);
              return _PlayerBarIconButton(
                icon: isFavorite
                    ? Icons.favorite_outlined
                    : Icons.favorite_border_outlined,
                onTap: track == null || userDataController == null
                    ? null
                    : () => userDataController!.setFavorite(<Track>[
                        track,
                      ], !isFavorite),
                color: colors.textSecondary,
              );
            },
          ),
          Builder(
            builder: (BuildContext buttonContext) {
              final Track? track = currentTrack;
              final bool hasPlaylists =
                  userDataController?.playlists.isNotEmpty ?? false;
              return _PlayerBarIconButton(
                icon: Icons.add_outlined,
                onTap: track == null || !hasPlaylists
                    ? null
                    : () => _showAddToPlaylistMenu(buttonContext, track),
                color: colors.textSecondary,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TransportControlButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  final double iconSize;

  const _TransportControlButton({
    required this.icon,
    required this.onTap,
    required this.color,
    required this.size,
    required this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: IconButton(
        onPressed: onTap,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        splashRadius: size / 2,
        icon: Icon(
          icon,
          size: iconSize,
          color: onTap == null ? color.withValues(alpha: 0.45) : color,
        ),
      ),
    );
  }
}

class _HoverScaleControlButton extends StatefulWidget {
  final double width;
  final double height;
  final VoidCallback? onPressed;
  final ButtonStyle style;
  final Widget child;

  const _HoverScaleControlButton({
    required this.width,
    required this.height,
    required this.onPressed,
    required this.style,
    required this.child,
  });

  @override
  State<_HoverScaleControlButton> createState() =>
      _HoverScaleControlButtonState();
}

class _HoverScaleControlButtonState extends State<_HoverScaleControlButton> {
  bool _isHovered = false;

  void _setHovered(bool value) {
    if (_isHovered == value || widget.onPressed == null) {
      return;
    }

    setState(() {
      _isHovered = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: AnimatedScale(
        scale: _isHovered ? 1.08 : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: ElevatedButton(
            onPressed: widget.onPressed,
            style: widget.style,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _PlayerBarIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color color;

  const _PlayerBarIconButton({
    required this.icon,
    required this.onTap,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return IconButton(
      onPressed: onTap,
      splashRadius: 16,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        icon,
        size: 20,
        color: onTap == null ? color.withValues(alpha: 0.45) : color,
      ),
      style: IconButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: colors.textSecondary,
      ),
    );
  }
}

String _formatSeconds(double seconds) {
  if (!seconds.isFinite || seconds <= 0) {
    return '0:00';
  }

  final int totalSeconds = seconds.round();
  final int minutes = totalSeconds ~/ 60;
  final int remainingSeconds = totalSeconds % 60;
  return '$minutes:${remainingSeconds.toString().padLeft(2, '0')}';
}

/// Mobile UI components
