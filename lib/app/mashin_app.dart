import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/core/core_models.dart';
import 'session/app_session_controller.dart';
import 'theme/app_theme.dart';
import 'theme/platform_color_theme_builder.dart';
import 'updates/app_update_dialog.dart';

Future<void> runMashinApp(
  GoRouter Function(AppSessionController) createRouter,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = AppSessionController();
  await session.initializeSettings();
  runApp(MashinApp(session: session, createRouter: createRouter));
  unawaited(session.initialize());
}

class MashinApp extends StatefulWidget {
  const MashinApp({
    super.key,
    required this.session,
    required this.createRouter,
  });

  final AppSessionController session;
  final GoRouter Function(AppSessionController) createRouter;

  @override
  State<MashinApp> createState() => _MashinAppState();
}

class _MashinAppState extends State<MashinApp> {
  late ThemeMode _themeMode;
  late final AppSessionController _session;
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    _themeMode = AppTheme.modeFor(_session.themePreference);
    _router = widget.createRouter(_session);
    _session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    _router.dispose();
    _session.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    setState(() {
      _themeMode = AppTheme.modeFor(_session.themePreference);
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = _session.accentColor;
    final isAutomatic = accent.mode == AccentColorMode.auto;
    return PlatformColorThemeBuilder(
      builder: (light, dark) => MaterialApp.router(
        routerConfig: _router,
        title: 'Mashin',
        debugShowCheckedModeBanner: false,
        themeMode: _themeMode,
        theme: AppTheme.light(
          colorScheme: isAutomatic ? light : null,
          seedColor: isAutomatic ? null : Color(accent.manualColor),
        ),
        darkTheme: AppTheme.dark(
          colorScheme: isAutomatic ? dark : null,
          seedColor: isAutomatic ? null : Color(accent.manualColor),
        ),
        builder: (BuildContext context, Widget? child) {
          return AppUpdateHost(
            navigatorKey: _router.routerDelegate.navigatorKey,
            isReady: !_session.isLoading,
            child: ExcludeSemantics(child: child ?? const SizedBox.shrink()),
          );
        },
      ),
    );
  }
}
