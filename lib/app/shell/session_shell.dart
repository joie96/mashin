import 'package:flutter/material.dart' hide RepeatMode;
import 'package:go_router/go_router.dart';

import '../../features/core/core_bridge.dart';
import '../../features/core/core_events.dart';
import '../../features/core/core_models.dart';
import '../../features/core/core_userdata.dart';
import '../../features/shared/context_menu/context_menu_controller.dart';
import '../../features/shared/selection/selection_controller.dart';
import '../../features/shared/widgets/tv_action_button_style.dart';
import '../navigation/app_router.dart';
import '../session/app_session_controller.dart';
import '../theme/app_theme.dart';
import 'dart:async';

abstract class SessionShell extends StatefulWidget {
  const SessionShell({
    super.key,
    required this.session,
    required this.navigatorKey,
    required this.navigationObserver,
    required this.child,
  });

  final AppSessionController session;
  final GlobalKey<NavigatorState> navigatorKey;
  final ShellNavigationObserver navigationObserver;
  final Widget child;
}

abstract class SessionShellState<Shell extends SessionShell>
    extends State<Shell> {
  final SelectionController selectionSessionController =
      SelectionController.instance;
  bool isQueueOverlayOpen = false;
  bool _isNavigationRefreshScheduled = false;
  UserData? _observedUserData;

  MashinCoreBridgeEvents get coreEvents => widget.session.coreEvents;
  MashinCoreBridgeApi get coreBridge => widget.session.coreBridge;
  UserData? get userDataController => widget.session.userDataController;
  String get audioProfile => widget.session.audioProfile;
  bool get canGoBack => widget.navigatorKey.currentState?.canPop() ?? false;

  /// Current playback and queue state
  QueueItem? get currentQueueItem {
    final items = coreEvents.mediaSessionState.queue.items;
    final index = coreEvents.mediaSessionState.queue.currentIndex;
    if (index == null || index < 0 || index >= items.length) {
      return null;
    }
    return items[index];
  }

  String get currentTrackTitle {
    final mediaItem = coreEvents.mediaSessionState.displayedMedia;
    if (mediaItem == null) {
      return 'Kein Track aktiv';
    }

    final mediaName = mediaItem.name.trim();
    final queueName =
        coreEvents.mediaSessionState.playerState.requestedMedia == null
        ? currentQueueItem?.name.trim() ?? ''
        : '';
    if (mediaName.isNotEmpty) {
      return mediaName;
    }
    if (queueName.isNotEmpty) {
      return queueName;
    }
    return 'Unbekannter Titel';
  }

  String get currentTrackSubtitle {
    final mediaItem = coreEvents.mediaSessionState.displayedMedia;
    if (mediaItem == null) {
      return 'Wähle einen Titel zum Starten';
    }

    final Track? track = mediaItem is Track ? mediaItem : null;
    final artists =
        track?.artists
            .map((artist) => artist.name.trim())
            .where((name) => name.isNotEmpty)
            .toList() ??
        const <String>[];
    if (artists.isNotEmpty) {
      return artists.join(', ');
    }
    return 'Unbekannte:r Interpret:in';
  }

  Track? get currentTrack {
    final MediaItem? mediaItem = coreEvents.mediaSessionState.displayedMedia;
    return mediaItem is Track ? mediaItem : null;
  }

  double get currentTrackMaxSeconds {
    final durationFromStateSeconds =
        ((coreEvents.mediaSessionState.playerState.durationMillis ?? 0) / 1000)
            .toDouble();
    if (durationFromStateSeconds > 0) {
      return durationFromStateSeconds;
    }

    if (coreEvents.mediaSessionState.playerState.requestedMedia != null) {
      return 0;
    }

    final queueDuration = currentQueueItem?.duration;
    if (queueDuration != null && queueDuration > 0) {
      return queueDuration.toDouble();
    }

    return 0;
  }

  String? get currentTrackCoverUrl {
    final requested = coreEvents.mediaSessionState.playerState.requestedMedia;
    final url =
        (requested != null
                ? requested.imageUriForSize(80)
                : currentQueueItem?.imageUriForSize(80))
            ?.trim() ??
        '';
    return url.isEmpty ? null : url;
  }

  String? get currentQueueCoverUrl {
    final requested = coreEvents.mediaSessionState.playerState.requestedMedia;
    final url =
        (requested != null
                ? requested.imageUriForSize(512)
                : currentQueueItem?.imageUriForSize(512))
            ?.trim() ??
        '';
    return url.isEmpty ? null : url;
  }

  int get _queueTrackCount => coreEvents.mediaSessionState.queue.items.length;

  String get queueTrackCountText => '$_queueTrackCount Tracks';

  String get queueTotalDurationText {
    int totalSeconds = 0;
    for (final item in coreEvents.mediaSessionState.queue.items) {
      final int duration = item.duration ?? 0;
      if (duration > 0) {
        totalSeconds += duration;
      }
    }

    final int hours = totalSeconds ~/ 3600;
    final int minutes = (totalSeconds % 3600) ~/ 60;
    final int seconds = totalSeconds % 60;

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  /// Initialization and lifecycle
  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
    widget.navigationObserver.addListener(_onNavigationChanged);
    _observeUserData();
  }

  @override
  void didUpdateWidget(covariant Shell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_onSessionChanged);
      widget.session.addListener(_onSessionChanged);
    }
    _observeUserData();
  }

  @override
  void dispose() {
    _observedUserData?.playlistsChanges.removeListener(_onUserDataChanged);
    widget.session.removeListener(_onSessionChanged);
    widget.navigationObserver.removeListener(_onNavigationChanged);
    super.dispose();
  }

  void openArtist(Artist artist) {
    context.push(AppRoutes.artist(artist));
  }

  void openAlbum(Album album) {
    context.push(AppRoutes.album(album));
  }

  void select(AppSection section) {
    final String destination = AppRoutes.locationFor(section);
    if (GoRouterState.of(context).uri.path == destination) {
      return;
    }

    context.push(destination);
  }

  void popNavigationRoute() {
    unawaited(widget.navigatorKey.currentState?.maybePop() ?? Future.value());
  }

  /// Playback command handlers

  Future<void> togglePlayPause() async {
    try {
      if (coreEvents.mediaSessionState.playerState.playbackState ==
          PlayState.playing) {
        await coreBridge.transportPause();
      } else {
        await coreBridge.transportPlay();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Wiedergabe fehlgeschlagen: $error')),
        );
      }
    }
  }

  Future<void> playPrevious() async {
    try {
      await coreBridge.transportPrevious();
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  Future<void> playNext() async {
    try {
      await coreBridge.transportNext();
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  Future<void> toggleShuffle() async {
    try {
      await coreBridge.transportShuffle(
        !coreEvents.mediaSessionState.queue.shuffleEnabled,
      );
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  Future<void> toggleRepeatMode() async {
    try {
      final current = coreEvents.mediaSessionState.queue.repeatMode;
      final next = switch (current) {
        RepeatMode.off => RepeatMode.all,
        RepeatMode.all => RepeatMode.one,
        RepeatMode.one => RepeatMode.off,
      };
      await coreBridge.transportRepeatMode(next);
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  Future<void> toggleDontStopTheMusic() async {
    try {
      final enabled = coreEvents.mediaSessionState.queue.autoplayEnabled;
      await coreBridge.setAutoplay(!enabled);
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  Future<void> toggleMute() async {
    try {
      await coreBridge.setMuted(
        !coreEvents.mediaSessionState.playerState.muted,
      );
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  void onAudioOptionsVisibilityChanged(bool isOpen) {}

  ContextMenuPresenter get contextMenuPresenter;

  Future<void> showAudioOptions(BuildContext anchorContext) async {
    onAudioOptionsVisibilityChanged(true);
    try {
      await contextMenuPresenter.showCustomContextMenu(
        context: context,
        anchorContext: anchorContext,
        width: 280,
        child: AudioOptionsMenu(
          selectedAudioProfile: audioProfile,
          onSelected: _setAudioProfile,
        ),
      );
    } finally {
      if (mounted) onAudioOptionsVisibilityChanged(false);
    }
  }

  Future<void> _setAudioProfile(String audioProfile) async {
    Navigator.of(context, rootNavigator: true).pop();
    if (audioProfile == audioProfile) {
      return;
    }

    try {
      await widget.session.setAudioProfile(audioProfile);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Profilwechsel fehlgeschlagen: $error')),
        );
      }
    }
  }

  Future<void> seek(double seconds) async {
    if (coreEvents.mediaSessionState.playerState.requestedMedia != null) {
      return;
    }
    try {
      await coreBridge.transportSeek(seconds);
    } catch (_) {
      // Ignore playback command failures in shell-level controls.
    }
  }

  void _onSessionChanged() {
    if (!mounted) {
      return;
    }
    _observeUserData();
    setState(() {});
  }

  void _observeUserData() {
    final UserData? controller = userDataController;
    if (identical(controller, _observedUserData)) return;
    _observedUserData?.playlistsChanges.removeListener(_onUserDataChanged);
    _observedUserData = controller;
    controller?.playlistsChanges.addListener(_onUserDataChanged);
  }

  void _onUserDataChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onNavigationChanged() {
    if (!mounted) {
      return;
    }

    if (selectionSessionController.isVisible) {
      selectionSessionController.onClose();
    }

    if (_isNavigationRefreshScheduled) {
      return;
    }

    _isNavigationRefreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isNavigationRefreshScheduled = false;
      if (mounted) {
        setState(() {});
      }
    });
  }
}

/// Media-session render-state scopes.
class MediaSessionScope extends StatelessWidget {
  const MediaSessionScope({
    super.key,
    required this.mediaSessionChanges,
    required this.builder,
    this.child,
  });

  final Listenable mediaSessionChanges;
  final TransitionBuilder builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: mediaSessionChanges,
      builder: builder,
      child: child,
    );
  }
}

class QueueUiScope extends StatelessWidget {
  const QueueUiScope({
    super.key,
    required this.mediaSessionChanges,
    required this.builder,
  });

  final Listenable mediaSessionChanges;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: mediaSessionChanges,
      builder: (BuildContext context, Widget? child) => builder(context),
    );
  }
}

/// Desktop UI components
class AudioOptionsMenu extends StatelessWidget {
  static const _profiles = [
    (value: 'opus_128k', title: 'Low (Opus 128 kbit/s)'),
    (value: 'opus_192k', title: 'Medium (Opus 192 kbit/s)'),
    (value: 'opus_256k', title: 'High (Opus 256 kbit/s)'),
    (value: 'flac', title: 'Studio (Flac)'),
  ];

  const AudioOptionsMenu({
    super.key,
    required this.selectedAudioProfile,
    required this.onSelected,
    this.usesTvNavigation = false,
  });

  final String selectedAudioProfile;
  final ValueChanged<String> onSelected;
  final bool usesTvNavigation;

  @override
  Widget build(BuildContext context) {
    if (usesTvNavigation) return _buildTvOptions(context);
    final colors = context.mashinColors;

    return Material(
      color: colors.bgSecondary,
      elevation: 12,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: RadioGroup<String>(
          groupValue: selectedAudioProfile,
          onChanged: (String? value) {
            if (value != null) {
              onSelected(value);
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Text(
                  'Klangqualität',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final profile in _profiles)
                _AudioProfileOption(value: profile.value, title: profile.title),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTvOptions(BuildContext context) {
    final initialProfile = _profiles.any(
          (profile) => profile.value == selectedAudioProfile,
        )
        ? selectedAudioProfile
        : _profiles.first.value;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text('Klangqualität'),
          for (final profile in _profiles)
            OutlinedButton.icon(
              autofocus: profile.value == initialProfile,
              style: tvOverlayButtonStyle(
                context,
                isSelected: profile.value == selectedAudioProfile,
              ),
              onPressed: () => onSelected(profile.value),
              icon: Icon(
                profile.value == selectedAudioProfile
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              label: Text(profile.title),
            ),
        ],
      ),
    );
  }
}

class _AudioProfileOption extends StatelessWidget {
  const _AudioProfileOption({required this.value, required this.title});

  final String value;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return RadioListTile<String>(
      value: value,
      dense: true,
      title: Text(title, style: TextStyle(color: colors.textPrimary)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    );
  }
}
