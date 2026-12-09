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

  // Both flyouts participate in the shell's modal navigation lifecycle.
  void onPlaybackOptionsVisibilityChanged(bool isOpen) {}

  ContextMenuPresenter get contextMenuPresenter;

  Future<void> showAudioOptions(BuildContext anchorContext) =>
      _showPlaybackOptions(
        anchorContext,
        AudioOptionsMenu(
          selectedAudioProfile: audioProfile,
          onSelected: _setAudioProfile,
        ),
      );

  Future<void> showPlaybackDevices(BuildContext anchorContext) =>
      _showPlaybackOptions(
        anchorContext,
        PlaybackDevicePicker(
          bridge: coreBridge,
          selectedIds: widget.session.selectedRemotePlayerIds,
        ),
      );

  Future<void> _showPlaybackOptions(
    BuildContext anchorContext,
    Widget options,
  ) async {
    onPlaybackOptionsVisibilityChanged(true);
    try {
      await contextMenuPresenter.showCustomContextMenu(
        context: context,
        anchorContext: anchorContext,
        width: 280,
        child: options,
      );
    } finally {
      if (mounted) onPlaybackOptionsVisibilityChanged(false);
    }
  }

  Future<void> _setAudioProfile(String audioProfile) async {
    Navigator.of(context, rootNavigator: true).pop();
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

// Desktop and mobile playback menus share the same surface and heading.
class PlaybackOptionsMenu extends StatelessWidget {
  const PlaybackOptionsMenu({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return Material(
      color: colors.bgSecondary,
      elevation: 12,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Text(
                title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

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
    return PlaybackOptionsMenu(
      title: 'Klangqualität',
      child: RadioGroup<String>(
        groupValue: selectedAudioProfile,
        onChanged: (value) {
          if (value != null) onSelected(value);
        },
        child: ListView(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          children: [
            for (final profile in _profiles)
              RadioListTile<String>(
                value: profile.value,
                dense: true,
                title: Text(
                  profile.title,
                  style: TextStyle(color: colors.textPrimary),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTvOptions(BuildContext context) {
    final initialProfile =
        _profiles.any((profile) => profile.value == selectedAudioProfile)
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

class PlaybackDevicePicker extends StatefulWidget {
  const PlaybackDevicePicker({
    super.key,
    required this.bridge,
    required this.selectedIds,
    this.onSaveRoster,
  });

  final MashinCoreBridgeApi bridge;
  final List<String> selectedIds;
  final ValueChanged<List<String>>? onSaveRoster;

  @override
  State<PlaybackDevicePicker> createState() => _PlaybackDevicePickerState();
}

class _PlaybackDevicePickerState extends State<PlaybackDevicePicker> {
  static const _localOutput = '';

  late Future<PlaybackDevices> _devices;
  late final Set<String> _selectedIds;
  bool _isSwitching = false;
  bool _hasSwitchError = false;

  bool get _isEditingRoster => widget.onSaveRoster != null;

  @override
  void initState() {
    super.initState();
    _selectedIds = widget.selectedIds.toSet();
    _devices = widget.bridge.getPlaybackDevices();
  }

  // Switching targets changes the native projection, not the saved roster.
  Future<void> _selectOutput(String? playerId) async {
    if (_isSwitching) return;
    setState(() {
      _isSwitching = true;
      _hasSwitchError = false;
    });
    try {
      if (playerId == null) {
        await widget.bridge.selectLocalOutput();
      } else {
        await widget.bridge.selectRemotePlayer(playerId);
      }
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSwitching = false;
          _hasSwitchError = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PlaybackDevices>(
    future: _devices,
    builder: (context, snapshot) {
      final devices = snapshot.data;
      final availablePlayers = devices?.players ?? const <PlaybackDevice>[];
      final knownIds = availablePlayers
          .map((player) => player.playerId)
          .toSet();
      final players = [
        ...availablePlayers.where(
          (player) =>
              _isEditingRoster || _selectedIds.contains(player.playerId),
        ),
        if (devices != null)
          for (final playerId in _selectedIds.difference(knownIds))
            PlaybackDevice(
              playerId: playerId,
              name: playerId,
              isAvailable: false,
            ),
      ];
      final colors = context.mashinColors;
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isSwitching ||
              snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator(),
          Flexible(
            child: RadioGroup<String>(
              groupValue: devices == null
                  ? null
                  : devices.activeRemotePlayerId ?? _localOutput,
              onChanged: (output) {
                if (output != null) {
                  unawaited(
                    _selectOutput(output == _localOutput ? null : output),
                  );
                }
              },
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  if (!_isEditingRoster)
                    _outputOption(
                      colors,
                      value: _localOutput,
                      title: devices?.localName ?? 'Mashin',
                      subtitle: 'Dieses Gerät',
                      isEnabled: !_isSwitching,
                    ),
                  for (final player in players)
                    if (_isEditingRoster)
                      _rosterOption(
                        colors,
                        key: ValueKey(player.playerId),
                        title: player.name,
                        subtitle: player.isAvailable ? null : 'Offline',
                        isSelected: _selectedIds.contains(player.playerId),
                        onChanged: (isSelected) => setState(() {
                          if (isSelected == true) {
                            _selectedIds.add(player.playerId);
                          } else {
                            _selectedIds.remove(player.playerId);
                          }
                        }),
                      )
                    else
                      _outputOption(
                        colors,
                        value: player.playerId,
                        title: player.name,
                        subtitle: player.isAvailable ? null : 'Offline',
                        isEnabled: !_isSwitching && player.isAvailable,
                      ),
                  if (snapshot.hasError)
                    ListTile(
                      title: const Text('Geräte konnten nicht geladen werden.'),
                      trailing: IconButton(
                        tooltip: 'Erneut versuchen',
                        onPressed: () => setState(() {
                          _devices = widget.bridge.getPlaybackDevices();
                        }),
                        icon: const Icon(Icons.refresh),
                      ),
                    )
                  else if (devices != null &&
                      players.isEmpty &&
                      _isEditingRoster)
                    const ListTile(
                      title: Text('Keine weiteren Geräte gefunden.'),
                    ),
                  if (_hasSwitchError)
                    const ListTile(
                      title: Text('Gerät konnte nicht gewechselt werden.'),
                    ),
                ],
              ),
            ),
          ),
          if (_isEditingRoster)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: devices == null
                    ? null
                    : () {
                        widget.onSaveRoster!(_selectedIds.toList());
                      },
                child: const Text('Speichern'),
              ),
            ),
        ],
      );
      return _isEditingRoster
          ? content
          : PlaybackOptionsMenu(title: 'Wiedergabegerät', child: content);
    },
  );

  Widget _outputOption(
    MashinColors colors, {
    required String value,
    required String title,
    required String? subtitle,
    required bool isEnabled,
  }) => RadioListTile<String>(
    value: value,
    enabled: isEnabled,
    dense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    title: Text(
      title,
      style: isEnabled ? TextStyle(color: colors.textPrimary) : null,
    ),
    subtitle: subtitle == null ? null : Text(subtitle),
  );

  Widget _rosterOption(
    MashinColors colors, {
    Key? key,
    required String title,
    required String? subtitle,
    required bool isSelected,
    required ValueChanged<bool?>? onChanged,
  }) => CheckboxListTile(
    key: key,
    controlAffinity: ListTileControlAffinity.leading,
    dense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
    title: Text(
      title,
      style: onChanged == null ? null : TextStyle(color: colors.textPrimary),
    ),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: isSelected,
    onChanged: onChanged,
  );
}
