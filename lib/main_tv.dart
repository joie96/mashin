import 'dart:async';

import 'package:flutter/material.dart';

import 'app/session/app_session_controller.dart';
import 'app/shell/tv_shell.dart';
import 'app/theme/app_theme.dart';
import 'features/auth/login_screen.dart';
import 'features/core/core_models.dart';
import 'features/explore/explore_screen_tv.dart';
import 'features/favorites/favorites_screen_tv.dart';
import 'features/home/home_screen_tv.dart';
import 'features/playlist/playlists_page_tv.dart';
import 'features/search/search_screen_tv.dart';
import 'features/settings/settings_screen_tv.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final session = AppSessionController();
  runApp(MashinTvApp(session: session));
  unawaited(session.initialize());
}

class MashinTvApp extends StatefulWidget {
  const MashinTvApp({super.key, required this.session});

  final AppSessionController session;

  @override
  State<MashinTvApp> createState() => _MashinTvAppState();
}

class _MashinTvAppState extends State<MashinTvApp> {
  @override
  void dispose() {
    widget.session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) => _buildApp(),
  );

  Widget _buildApp() => MaterialApp(
    title: 'Mashin TV',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: AppTheme.modeFor(widget.session.themePreference),
    home: _buildHome(),
  );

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
          serverUrl: session.baseUrl,
          onLogout: session.logout,
        ),
      },
    );
  }
}
