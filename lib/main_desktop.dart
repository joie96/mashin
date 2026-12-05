import 'package:go_router/go_router.dart';

import 'app/mashin_app.dart';
import 'app/navigation/app_router.dart';
import 'app/session/app_session_controller.dart';
import 'app/shell/desktop_shell.dart';
import 'features/album/album_detail_page_desktop.dart';
import 'features/artist/artist_detail_page_desktop.dart';
import 'features/explore/explore_screen_desktop.dart';
import 'features/favorites/favorites_screen_desktop.dart';
import 'features/home/home_screen_desktop.dart';
import 'features/playlist/playlist_detail_page_desktop.dart';
import 'features/playlist/playlists_page_desktop.dart';
import 'features/search/search_screen_desktop.dart';
import 'features/settings/settings_screen.dart';
import 'features/settings/settings_screen_desktop.dart';

Future<void> main() => runMashinApp(createDesktopRouter);

GoRouter createDesktopRouter(AppSessionController session) => createAppRouter(
  session,
  buildShell: DesktopShell.new,
  buildHome: HomeScreenDesktop.new,
  buildExplore: ExploreScreenDesktop.new,
  buildFavorites: FavoritesScreenDesktop.new,
  buildPlaylists: PlaylistsPageDesktop.new,
  buildSearch:
      ({
        required coreBridge,
        required coreEvents,
        required userDataController,
        required query,
        required onOpenArtist,
        required onOpenAlbum,
        required onOpenPlaylist,
      }) => SearchScreenDesktop(
        coreBridge: coreBridge,
        coreEvents: coreEvents,
        userDataController: userDataController,
        desktopSearchDriven: true,
        desktopSearchQuery: query,
        onOpenArtist: onOpenArtist,
        onOpenAlbum: onOpenAlbum,
        onOpenPlaylist: onOpenPlaylist,
      ),
  buildSettings: (session) => SettingsScreen(
    session: session,
    buildPresentation: SettingsScreenDesktop.fromPresentation,
  ),
  buildArtist: ArtistDetailPageDesktop.new,
  buildAlbum: AlbumDetailPageDesktop.new,
  buildPlaylist: PlaylistDetailPageDesktop.new,
);
