import 'package:go_router/go_router.dart';

import 'app/mashin_app.dart';
import 'app/navigation/app_router.dart';
import 'app/session/app_session_controller.dart';
import 'app/shell/mobile_shell.dart';
import 'features/album/album_detail_page_mobile.dart';
import 'features/artist/artist_detail_page_mobile.dart';
import 'features/explore/explore_screen_mobile.dart';
import 'features/favorites/favorites_screen_mobile.dart';
import 'features/home/home_screen_mobile.dart';
import 'features/playlist/playlist_detail_page_mobile.dart';
import 'features/playlist/playlists_page_mobile.dart';
import 'features/search/search_screen_mobile.dart';
import 'features/settings/settings_screen.dart';
import 'features/settings/settings_screen_mobile.dart';

Future<void> main() => runMashinApp(createMobileRouter);

GoRouter createMobileRouter(AppSessionController session) => createAppRouter(
  session,
  buildShell: MobileShell.new,
  wrapPage: MobileShell.guardRouteBack,
  buildHome: HomeScreenMobile.new,
  buildExplore: ExploreScreenMobile.new,
  buildFavorites: FavoritesScreenMobile.new,
  buildPlaylists: PlaylistsPageMobile.new,
  buildSearch:
      ({
        required coreBridge,
        required coreEvents,
        required userDataController,
        required query,
        required onOpenArtist,
        required onOpenAlbum,
        required onOpenPlaylist,
      }) => SearchScreenMobile(
        coreBridge: coreBridge,
        coreEvents: coreEvents,
        userDataController: userDataController,
        onOpenArtist: onOpenArtist,
        onOpenAlbum: onOpenAlbum,
        onOpenPlaylist: onOpenPlaylist,
      ),
  buildSettings: (session) => SettingsScreen(
    session: session,
    buildPresentation: SettingsScreenMobile.fromPresentation,
  ),
  buildArtist: ArtistDetailPageMobile.new,
  buildAlbum: AlbumDetailPageMobile.new,
  buildPlaylist: PlaylistDetailPageMobile.new,
);
