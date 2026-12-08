import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/session/app_session_controller.dart';
import 'app/shell/tv_shell.dart';
import 'app/theme/app_theme.dart';
import 'app/theme/platform_color_theme_builder.dart';
import 'features/auth/login_screen.dart';
import 'features/core/core_models.dart';
import 'features/explore/explore_screen_tv.dart';
import 'features/favorites/favorites_screen_tv.dart';
import 'features/home/home_screen_tv.dart';
import 'features/playerbar/now_playing_tv.dart';
import 'features/playlist/playlists_page_tv.dart';
import 'features/search/search_screen_tv.dart';
import 'features/settings/settings_screen_tv.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = AppSessionController(
    defaultThemePreference: ThemePreference.dark,
  );
  await session.initializeSettings();
  runApp(
    MashinTvApp(
      session: session,
      playerLaunches: const EventChannel(
        'mashin/tv_player_launch',
      ).receiveBroadcastStream().map<void>((_) {}),
    ),
  );
  unawaited(session.initialize());
}

class MashinTvApp extends StatefulWidget {
  const MashinTvApp({super.key, required this.session, this.playerLaunches});

  final AppSessionController session;
  final Stream<void>? playerLaunches;

  @override
  State<MashinTvApp> createState() => _MashinTvAppState();
}

class _MashinTvAppState extends State<MashinTvApp> {
  static const _seekStepMillis = 5000;
  final _hasPendingPlayerLaunch = ValueNotifier(false);
  StreamSubscription<void>? _playerLaunchSubscription;

  // The pending launch survives the loading screen before the TV shell mounts.
  @override
  void initState() {
    super.initState();
    _listenForPlayerLaunches();
    FocusManager.instance.addLateKeyEventHandler(_handleMediaKey);
  }

  @override
  void didUpdateWidget(MashinTvApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playerLaunches != widget.playerLaunches) {
      _listenForPlayerLaunches();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_handleMediaKey);
    unawaited(_playerLaunchSubscription?.cancel());
    _hasPendingPlayerLaunch.dispose();
    widget.session.dispose();
    super.dispose();
  }

  void _listenForPlayerLaunches() {
    unawaited(_playerLaunchSubscription?.cancel());
    _playerLaunchSubscription = widget.playerLaunches?.listen((_) {
      _hasPendingPlayerLaunch.value = true;
    });
  }

  // The player can consume a key to wake its backdrop before transport sees it.
  KeyEventResult _handleMediaKey(KeyEvent event) {
    final session = widget.session;
    if (session.isLoading || !session.isAuthenticated) {
      return KeyEventResult.ignored;
    }
    final bridge = session.coreBridge;
    final player = session.coreEvents.mediaSessionState.playerState;
    final command = switch (event.logicalKey) {
      LogicalKeyboardKey.mediaPlay => bridge.transportPlay,
      LogicalKeyboardKey.mediaPause => bridge.transportPause,
      LogicalKeyboardKey.mediaPlayPause =>
        player.playbackState == PlayState.playing
            ? bridge.transportPause
            : bridge.transportPlay,
      LogicalKeyboardKey.mediaTrackNext ||
      LogicalKeyboardKey.mediaFastForward ||
      LogicalKeyboardKey.mediaSkipForward ||
      LogicalKeyboardKey.mediaStepForward => () => _seekBy(_seekStepMillis),
      LogicalKeyboardKey.mediaTrackPrevious ||
      LogicalKeyboardKey.mediaRewind ||
      LogicalKeyboardKey.mediaSkipBackward ||
      LogicalKeyboardKey.mediaStepBackward => () => _seekBy(-_seekStepMillis),
      _ => null,
    };
    if (command == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) unawaited(_runMediaCommand(command));
    return KeyEventResult.handled;
  }

  Future<void> _seekBy(int offsetMillis) async {
    final session = widget.session;
    final state = session.coreEvents.mediaSessionState;
    final player = state.playerState;
    final position = player.positionMillis;
    if (position == null || player.requestedMedia != null) return;
    final index = state.queue.currentIndex;
    final duration =
        player.durationMillis ??
        (index != null && index >= 0 && index < state.queue.items.length
            ? (state.queue.items[index].duration ?? 0) * 1000
            : 0);
    if (duration <= 0) return;
    await session.coreBridge.transportSeek(
      (position + offsetMillis).clamp(0, duration) / 1000,
    );
  }

  Future<void> _runMediaCommand(Future<void> Function() command) async {
    try {
      await command();
    } catch (error) {
      widget.session.coreBridge.log(LogLevelPreference.warn, 'tv', '$error');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) => _buildApp(),
  );

  Widget _buildApp() {
    final accent = widget.session.accentColor;
    final isAutomatic = accent.mode == AccentColorMode.auto;
    final seedColor = isAutomatic ? null : Color(accent.manualColor);
    return PlatformColorThemeBuilder(
      builder: (light, dark) => MaterialApp(
        title: 'Mashin TV',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(
          colorScheme: isAutomatic ? light : null,
          seedColor: seedColor,
        ),
        darkTheme: AppTheme.dark(
          colorScheme: isAutomatic ? dark : null,
          seedColor: seedColor,
        ),
        themeMode: AppTheme.modeFor(widget.session.themePreference),
        home: _buildHome(),
      ),
    );
  }

  Widget _buildHome() {
    final session = widget.session;
    if (session.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!session.isAuthenticated) {
      return Scaffold(
        body: SafeArea(
          child: LoginScreen(
            initialBaseUrl: session.baseUrl,
            initialUsername: session.username,
            onSubmit: session.login,
            isTvLayout: true,
          ),
        ),
      );
    }
    return TvShell(
      buildNowPlaying: (isExpanded, coverSlotWidth) => NowPlayingEntryTv(
        session: session,
        hasPendingPlayerLaunch: _hasPendingPlayerLaunch,
        isExpanded: isExpanded,
        coverSlotWidth: coverSlotWidth,
      ),
      buildPage: (destination) => switch (destination) {
        TvDestination.home => HomeScreenTv(session: session),
        TvDestination.explore => ExploreScreenTv(session: session),
        TvDestination.search => SearchScreenTv(session: session),
        TvDestination.favorites => FavoritesScreenTv(session: session),
        TvDestination.playlists => PlaylistsPageTv(session: session),
        TvDestination.settings => SettingsScreenTv(
          themeMode: AppTheme.modeFor(session.themePreference),
          onThemeChanged: (mode) => session.setThemePreference(switch (mode) {
            ThemeMode.light => ThemePreference.light,
            ThemeMode.dark => ThemePreference.dark,
            ThemeMode.system => ThemePreference.system,
          }),
          coreBridge: session.coreBridge,
          accentColor: session.accentColor,
          onAccentColorChanged: session.setAccentColor,
          serverUrl: session.baseUrl,
          onLogout: session.logout,
        ),
      },
    );
  }
}
