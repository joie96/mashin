import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mashin/app/navigation/app_router.dart';
import 'package:mashin/app/session/app_session_controller.dart';
import 'package:mashin/app/shell/mobile_shell.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_userdata.dart';

class _Bridge extends Fake implements MashinCoreBridge {
  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();
}

class _Session extends Fake implements AppSessionController {
  @override
  final coreBridge = _Bridge();
  @override
  late final coreEvents = MashinCoreBridgeEvents(coreBridge: coreBridge);
  @override
  UserData? get userDataController => null;
  @override
  List<String> get selectedRemotePlayerIds => const [];
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

void main() {
  testWidgets('mobile navigation paints selection before building the route', (
    tester,
  ) async {
    final session = _Session();
    final navigator = GlobalKey<NavigatorState>();
    final observer = ShellNavigationObserver();
    final built = <String>{};
    final router = GoRouter(
      initialLocation: AppRoutes.home,
      routes: [
        ShellRoute(
          navigatorKey: navigator,
          observers: [observer],
          builder: (context, state, child) => MobileShell(
            session: session,
            navigatorKey: navigator,
            navigationObserver: observer,
            child: child,
          ),
          routes: [
            for (final section in AppSection.values)
              GoRoute(
                path: AppRoutes.locationFor(section),
                builder: (context, state) {
                  built.add(section.name);
                  return MobileShell.guardRouteBack(Text(section.name));
                },
              ),
          ],
        ),
      ],
    );
    addTearDown(session.coreEvents.dispose);
    addTearDown(observer.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pump();
    final fade = tester.widget<FadeTransition>(
      find.ancestor(
        of: find.byIcon(Icons.explore),
        matching: find.byType(FadeTransition),
      ).first,
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    expect(built, {'home'});
    await tester.pumpAndSettle();
    expect(find.text('explore'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.home), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border_outlined));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(built, {'home', 'explore', 'settings'});
    expect(find.byIcon(Icons.settings), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(router.canPop(), isFalse);

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.tap(find.byIcon(Icons.home));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(router.canPop(), isFalse);

    await tester.tap(find.byIcon(Icons.favorite_border_outlined));
    await tester.pump();
    router.go(AppRoutes.playlists);
    await tester.pumpAndSettle();
    expect(find.text('playlists'), findsOneWidget);
    expect(find.byIcon(Icons.queue_music), findsOneWidget);
    expect(built, isNot(contains('favorites')));
  });
}