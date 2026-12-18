import 'package:flutter/material.dart';

import '../shared/widgets/media_item_provider_icon.dart';
import '../shared/widgets/page_load_status.dart';

import '../../app/session/app_session_controller.dart';
import '../core/core_models.dart';
import '../shared/widgets/media_list_section_tv.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/media_slide_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import 'explore_controller.dart';

typedef _ExploreShelf = ({Widget section, TvShelfTiles tiles});
typedef _ExploreContent = (
  String folderId,
  String title,
  List<MediaItem> items,
);

class ExploreScreenTv extends StatefulWidget {
  const ExploreScreenTv({super.key, required this.session});
  final AppSessionController session;

  @override
  State<ExploreScreenTv> createState() => _ExploreScreenTvState();
}

class _ExploreScreenTvState extends State<ExploreScreenTv> {
  var _shelves = <_ExploreContent, _ExploreShelf>{};
  late final _controller = ExploreController(
    coreBridge: widget.session.coreBridge,
    userDataController: widget.session.userDataController,
  )..load(refresh: false);

  // A new session can change the actions attached to otherwise identical items.
  @override
  void didUpdateWidget(ExploreScreenTv oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session != oldWidget.session) _shelves.clear();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RecommendationProviderBadgeScope(child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final tile = sessionMediaTileBuilder(
        context,
        widget.session.coreBridge,
        userDataController: widget.session.userDataController,
      );
      // A folder update leaves other immutable controller lists unchanged.
      final next = <_ExploreContent, _ExploreShelf>{};
      _ExploreShelf shelf<T extends MediaItem>(String folderId, String title) {
        final media = _controller.itemsForFolder<T>(folderId);
        final key = (folderId, title, media);
        final existing = _shelves[key];
        if (existing != null) return next[key] = existing;
        final items = TvShelfTiles(media, tile);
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
        return next[key] = (section: section, tiles: items);
      }

      final shelves = [
        shelf<Track>('global_top_tracks', 'Track-Charts weltweit'),
        shelf<Artist>('global_top_artists', 'Künstler-Charts weltweit'),
        shelf<Playlist>('global_artist_radio_playlists', 'Das hören andere'),
        shelf<Playlist>('global_seasonal_playlists', 'Was jetzt passt'),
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
      _shelves = next;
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
            : !_controller.isLoading &&
                  _controller.foldersWithPrefix('').isEmpty
            ? 'Keine Empfehlungen verfügbar'
            : null,
        sections: [
          for (final shelf in shelves.skip(openingIndex + 1)) shelf.section,
        ],
      );
    },
  );
}
