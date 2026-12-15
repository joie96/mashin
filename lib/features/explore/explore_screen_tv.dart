import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';

import '../../app/session/app_session_controller.dart';
import '../core/core_models.dart';
import '../shared/widgets/media_list_section_tv.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/media_slide_section_tv.dart';
import '../shared/widgets/mood_playlist_cover.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import 'explore_controller.dart';

class ExploreScreenTv extends StatefulWidget {
  const ExploreScreenTv({super.key, required this.session});
  final AppSessionController session;

  @override
  State<ExploreScreenTv> createState() => _ExploreScreenTvState();
}

class _ExploreScreenTvState extends State<ExploreScreenTv> {
  late final _controller = ExploreController(
    coreBridge: widget.session.coreBridge,
    userDataController: widget.session.userDataController,
  )..load(refresh: false);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final tile = sessionMediaTileBuilder(
        context,
        widget.session.coreBridge,
        userDataController: widget.session.userDataController,
      );
      final moodTile = sessionMediaTileBuilder(
        context,
        widget.session.coreBridge,
        userDataController: widget.session.userDataController,
        playlistCoverBuilder: buildMoodPlaylistCover,
      );
      ({Widget section, TvShelfTiles tiles}) shelf<T extends MediaItem>(
        String folderId,
        String title,
      ) {
        final items = TvShelfTiles(
          _controller.itemsForFolder<T>(folderId),
          folderId == 'global_mood_playlists' ? moodTile : tile,
        );
        final section = switch (folderId) {
          'global_top_tracks' ||
          'de_top_tracks' => MediaSlideSectionTv(title: title, items: items),
          'global_genre_playlists' => MediaListSectionTv(
            title: title,
            items: items,
            isGenreList: true,
          ),
          _ => MediaRowSectionTv(
            title: title,
            items: items,
            maxDetailLines: T == Album ? 2 : 0,
          ),
        };
        return (section: section, tiles: items);
      }

      final shelves = [
        shelf<Track>('global_top_tracks', 'Track-Charts weltweit'),
        shelf<Artist>('global_top_artists', 'Künstler-Charts weltweit'),
        shelf<Playlist>('global_artist_radio_playlists', 'Das hören andere'),
        shelf<Track>('de_top_tracks', 'Track-Charts Deutschland'),
        shelf<Artist>('de_top_artists', 'Künstler-Charts Deutschland'),
        shelf<Playlist>('global_mood_playlists', 'Musik für deine Stimmung'),
        shelf<Playlist>('global_genre_playlists', 'Genres entdecken'),
        for (final folder in _controller.foldersWithPrefix(
          'global_genre_artists_',
        ))
          shelf<Artist>(folder.itemId, folder.title),
        shelf<Playlist>('global_decade_playlists', 'Jahrzehnt-Playlists'),
        shelf<Album>(
          'global_popular_artist_albums',
          'Alben weltweit beliebter Künstler:innen',
        ),
        shelf<Album>(
          'de_popular_artist_albums',
          'Alben in Deutschland beliebter Künstler:innen',
        ),
        for (final folder in _controller.foldersWithPrefix(
          'global_genre_albums_',
        ))
          shelf<Album>(folder.itemId, folder.title),
      ];
      final openingIndex = shelves.indexWhere(
        (shelf) => shelf.tiles.isNotEmpty,
      );
      return TvPage(
        title: 'Entdecken',
        preloadShelves: true,
        loadStatus: ListenableBuilder(
          listenable: _controller.readStatusListenable,
          builder: (context, child) => PageLoadStatus(
            isTv: true,
            hasBackdrop: true,
            isLoading: _controller.isPageLoading,
            hasLoadError: _controller.hasPageLoadError,
          ),
        ),
        isContentReadOnly: openingIndex < 0,
        openingShelf: openingIndex < 0
            ? null
            : (
                section: shelves[openingIndex].section,
                firstTile: shelves[openingIndex].tiles.first,
              ),
        status: _controller.hasLoadError
            ? 'Entdecken konnte nicht geladen werden'
            : !_controller.isLoading && _controller.foldersWithPrefix('').isEmpty
            ? 'Keine Empfehlungen verfügbar'
            : null,
        sections: [
          for (final shelf in shelves.skip(openingIndex + 1)) shelf.section,
        ],
      );
    },
  );
}
