import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/core/core_models.dart';
import '../../features/shared/item_provider_selection.dart';
import '../../features/shared/detail_page_lifecycle.dart';
import '../../features/auth/login_screen.dart';
import '../../features/core/core_bridge.dart';
import '../../features/core/core_events.dart';
import '../../features/core/core_userdata.dart';
import '../session/app_session_controller.dart';

enum AppSection { home, explore, favorites, playlists, search, settings }

class ShellNavigationObserver extends NavigatorObserver with ChangeNotifier {
  void Function(LogLevelPreference, String, String)? log;

  // Navigation records routes only, never arguments or query parameters.
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _logNavigation('push', previousRoute, route);
    notifyListeners();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _logNavigation('pop', route, previousRoute);
    notifyListeners();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _logNavigation(
      'remove',
      route,
      previousRoute,
      level: LogLevelPreference.debug,
    );
    notifyListeners();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _logNavigation('replace', oldRoute, newRoute);
    notifyListeners();
  }

  void _logNavigation(
    String action,
    Route<dynamic>? from,
    Route<dynamic>? to, {
    LogLevelPreference level = LogLevelPreference.info,
  }) {
    String routeName(Route<dynamic>? route) {
      final name = route?.settings.name;
      return name == null
          ? (route == null ? 'none' : 'unnamed')
          : name.split('?').first;
    }

    log?.call(
      level,
      'navigation',
      'action=$action from=${routeName(from)} to=${routeName(to)}',
    );
  }
}

abstract final class AppRoutes {
  static const String home = '/home';
  static const String explore = '/explore';
  static const String favorites = '/favorites';
  static const String playlists = '/playlists';
  static const String search = '/search';
  static const String settings = '/settings';

  static String locationFor(AppSection section) {
    return switch (section) {
      AppSection.home => home,
      AppSection.explore => explore,
      AppSection.favorites => favorites,
      AppSection.playlists => playlists,
      AppSection.search => search,
      AppSection.settings => settings,
    };
  }

  static AppSection? sectionForLocation(String location) {
    return switch (location) {
      home => AppSection.home,
      explore => AppSection.explore,
      favorites => AppSection.favorites,
      playlists => AppSection.playlists,
      search => AppSection.search,
      settings => AppSection.settings,
      _ => null,
    };
  }

  static String artist(Artist artist) => _detailForItem('artist', artist);

  static String album(Album album) => _detailForItem('album', album);

  static String playlist(Playlist playlist) =>
      _detailForItem('playlist', playlist);

  static String _detailForItem(String type, MediaItem item) {
    final identity = ItemProviderSelection.forItem(item).selectedIdentity;
    return _detail(type, identity.provider, identity.itemId);
  }

  static String _detail(String type, String provider, String itemId) {
    return '/$type/${Uri.encodeComponent(provider)}/${Uri.encodeComponent(itemId)}';
  }
}

typedef ShellBuilder =
    Widget Function({
      required AppSessionController session,
      required GlobalKey<NavigatorState> navigatorKey,
      required ShellNavigationObserver navigationObserver,
      required Widget child,
    });

typedef LibraryPageBuilder =
    Widget Function({
      required MashinCoreBridgeApi coreBridge,
      required MashinCoreBridgeEvents coreEvents,
      required UserData userDataController,
      required ValueChanged<Artist> onOpenArtist,
      required ValueChanged<Album> onOpenAlbum,
      required ValueChanged<Playlist> onOpenPlaylist,
    });

typedef SearchPageBuilder =
    Widget Function({
      required MashinCoreBridgeApi coreBridge,
      required MashinCoreBridgeEvents coreEvents,
      required UserData userDataController,
      required String query,
      required ValueChanged<Artist> onOpenArtist,
      required ValueChanged<Album> onOpenAlbum,
      required ValueChanged<Playlist> onOpenPlaylist,
    });

typedef PlaylistsPageBuilder =
    Widget Function({
      required MashinCoreBridgeApi coreBridge,
      required MashinCoreBridgeEvents coreEvents,
      required UserData userDataController,
      required ValueChanged<Playlist> onOpenPlaylist,
    });

typedef DetailPageBuilder =
    Widget Function({
      required MashinCoreBridgeApi coreBridge,
      required MashinCoreBridgeEvents coreEvents,
      required String itemId,
      required String providerInstanceIdOrDomain,
      required UserData userDataController,
      required ValueChanged<Artist> onOpenArtist,
      required ValueChanged<Album> onOpenAlbum,
    });

typedef PlaylistDetailPageBuilder =
    Widget Function({
      required MashinCoreBridgeApi coreBridge,
      required MashinCoreBridgeEvents coreEvents,
      required String itemId,
      required String providerInstanceIdOrDomain,
      required UserData userDataController,
      required ValueChanged<Artist> onOpenArtist,
      required ValueChanged<Album> onOpenAlbum,
      required VoidCallback onPlaylistDeleted,
    });

GoRouter createAppRouter(
  AppSessionController session, {
  required ShellBuilder buildShell,
  required LibraryPageBuilder buildHome,
  required LibraryPageBuilder buildExplore,
  required LibraryPageBuilder buildFavorites,
  required PlaylistsPageBuilder buildPlaylists,
  required SearchPageBuilder buildSearch,
  required Widget Function(AppSessionController) buildSettings,
  required DetailPageBuilder buildArtist,
  required DetailPageBuilder buildAlbum,
  required PlaylistDetailPageBuilder buildPlaylist,
  Widget Function(Widget) wrapPage = _identityPage,
}) {
  final shellNavigatorKey = GlobalKey<NavigatorState>();
  final shellNavigationObserver = ShellNavigationObserver()
    ..log = session.coreBridge.log;
  // The navigator recreates its page descriptors on every push and pop.
  // Keep the content owned by its mounted route and its signed-in library.
  GoRouterWidgetBuilder mediaPage(GoRouterWidgetBuilder buildPage) =>
      (_, state) => _MediaRouteContent(
        key: ValueKey((session.userDataController, state.matchedLocation)),
        query: state.uri.query,
        buildPage: (context) => wrapPage(buildPage(context, state)),
      );

  return GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: session,
    redirect: (BuildContext context, GoRouterState state) {
      final String location = state.uri.path;
      if (session.isLoading) {
        return location == '/loading' ? null : '/loading';
      }
      if (!session.isAuthenticated || session.userDataController == null) {
        return location == '/login' ? null : '/login';
      }
      if (location == '/loading' || location == '/login') {
        return AppRoutes.home;
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: '/loading',
        builder: (BuildContext context, GoRouterState state) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(
        path: '/login',
        builder: (BuildContext context, GoRouterState state) => Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: LoginScreen(
                    initialBaseUrl: session.baseUrl,
                    initialUsername: session.username,
                    onSubmit: session.login,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        observers: <NavigatorObserver>[
          shellNavigationObserver,
          detailPageRouteObserver,
        ],
        builder: (BuildContext context, GoRouterState state, Widget child) =>
            buildShell(
              session: session,
              navigatorKey: shellNavigatorKey,
              navigationObserver: shellNavigationObserver,
              child: child,
            ),
        routes: <RouteBase>[
          GoRoute(
            path: AppRoutes.home,
            builder: mediaPage(
              (context, state) => buildHome(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                userDataController: session.userDataController!,
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
                onOpenPlaylist: (Playlist playlist) =>
                    context.push(AppRoutes.playlist(playlist)),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.explore,
            builder: mediaPage(
              (context, state) => buildExplore(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                userDataController: session.userDataController!,
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
                onOpenPlaylist: (Playlist playlist) =>
                    context.push(AppRoutes.playlist(playlist)),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.favorites,
            builder: mediaPage(
              (context, state) => buildFavorites(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                userDataController: session.userDataController!,
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
                onOpenPlaylist: (Playlist playlist) =>
                    context.push(AppRoutes.playlist(playlist)),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.playlists,
            builder: mediaPage(
              (context, state) => buildPlaylists(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                userDataController: session.userDataController!,
                onOpenPlaylist: (Playlist playlist) =>
                    context.push(AppRoutes.playlist(playlist)),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.search,
            builder: mediaPage(
              (context, state) => buildSearch(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                userDataController: session.userDataController!,
                query: state.uri.queryParameters['q'] ?? '',
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
                onOpenPlaylist: (Playlist playlist) =>
                    context.push(AppRoutes.playlist(playlist)),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (BuildContext context, GoRouterState state) =>
                wrapPage(buildSettings(session)),
          ),
          GoRoute(
            path: '/artist/:provider/:itemId',
            parentNavigatorKey: shellNavigatorKey,
            builder: mediaPage(
              (context, state) => buildArtist(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                itemId: state.pathParameters['itemId']!,
                providerInstanceIdOrDomain: state.pathParameters['provider']!,
                userDataController: session.userDataController!,
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
              ),
            ),
          ),
          GoRoute(
            path: '/album/:provider/:itemId',
            parentNavigatorKey: shellNavigatorKey,
            builder: mediaPage(
              (context, state) => buildAlbum(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                itemId: state.pathParameters['itemId']!,
                providerInstanceIdOrDomain: state.pathParameters['provider']!,
                userDataController: session.userDataController!,
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
              ),
            ),
          ),
          GoRoute(
            path: '/playlist/:provider/:itemId',
            parentNavigatorKey: shellNavigatorKey,
            builder: mediaPage(
              (context, state) => buildPlaylist(
                coreBridge: session.coreBridge,
                coreEvents: session.coreEvents,
                itemId: state.pathParameters['itemId']!,
                providerInstanceIdOrDomain: state.pathParameters['provider']!,
                userDataController: session.userDataController!,
                onOpenArtist: (Artist artist) =>
                    context.push(AppRoutes.artist(artist)),
                onOpenAlbum: (Album album) =>
                    context.push(AppRoutes.album(album)),
                onPlaylistDeleted: context.pop,
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

Widget _identityPage(Widget page) => page;

/// Only the route configuration is stable. Descendants still receive their
/// normal theme, visibility and data notifications, including while covered.
class _MediaRouteContent extends StatefulWidget {
  const _MediaRouteContent({
    required super.key,
    required this.query,
    required this.buildPage,
  });

  final String query;
  final WidgetBuilder buildPage;

  @override
  State<_MediaRouteContent> createState() => _MediaRouteContentState();
}

class _MediaRouteContentState extends State<_MediaRouteContent> {
  late Widget _page = widget.buildPage(context);

  // A changed query updates the existing search screen and its controller.
  @override
  void didUpdateWidget(_MediaRouteContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) _page = widget.buildPage(context);
  }

  @override
  Widget build(BuildContext context) => _page;
}
