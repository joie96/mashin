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
import 'home_controller.dart';

typedef _HomeShelf = ({
  Widget section,
  Widget? openingSlide,
  TvShelfTiles tiles,
});
typedef _HomeContent = (String title, List<MediaItem> items);

class HomeScreenTv extends StatefulWidget {
  const HomeScreenTv({super.key, required this.session});

  final AppSessionController session;

  @override
  State<HomeScreenTv> createState() => _HomeScreenTvState();
}

class _HomeScreenTvState extends State<HomeScreenTv> {
  var _shelves = <_HomeContent, _HomeShelf>{};
  late final _controller = HomeController(
    coreBridge: widget.session.coreBridge,
    userDataController: widget.session.userDataController,
  )..load();

  // A new session can change the actions attached to otherwise identical items.
  @override
  void didUpdateWidget(HomeScreenTv oldWidget) {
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
      final controller = _controller;
      final loadStatus = ListenableBuilder(
        listenable: controller.readStatusListenable,
        builder: (context, child) => PageLoadStatus(
          isTv: true,
          hasBackdrop: true,
          isLoading: controller.isPageLoading,
          hasLoadError: controller.hasPageLoadError,
        ),
      );
      if (controller.isLoadingRecommendations &&
          controller.recommendationItems.isEmpty) {
        return TvPage(
          title: 'Mashin TV',
          loadStatus: loadStatus,
          isContentReadOnly: true,
          sections: const [],
        );
      }
      final tile = sessionMediaTileBuilder(
        context,
        widget.session.coreBridge,
        userDataController: widget.session.userDataController,
      );
      // Retain only shelves still backed by the same controller snapshot.
      final next = <_HomeContent, _HomeShelf>{};
      _HomeShelf shelf(
        String title,
        List<MediaItem> items,
        Widget Function({
          required String title,
          required List<TvMediaTile> items,
        })
        buildShelf,
      ) {
        final key = (title, items);
        final existing = _shelves[key];
        if (existing != null) return next[key] = existing;
        final tiles = TvShelfTiles(items, tile);
        return next[key] = (
          section: KeyedSubtree(
            key: ValueKey(title),
            child: buildShelf(title: title, items: tiles),
          ),
          openingSlide: items.firstOrNull is Track
              ? MediaSlideSectionTv(title: title, items: tiles)
              : null,
          tiles: tiles,
        );
      }

      final shelves = [
        shelf(
          'Unsere Empfehlungen für dich',
          controller.recommendationItems,
          MediaSlideSectionTv.new,
        ),
        shelf(
          'Genres, die du liebst',
          controller.genrePlaylists,
          ({required title, required items}) =>
              MediaListSectionTv(title: title, items: items, isGenreList: true),
        ),
        shelf(
          'Playlists, die du lieben wirst',
          controller.artistPlaylists,
          ({required title, required items}) =>
              MediaRowSectionTv(title: title, items: items, maxDetailLines: 0),
        ),
        shelf(
          'Deine meistgehörten Tracks',
          controller.topTracks,
          MediaListSectionTv.new,
        ),
        shelf(
          'Deine meistgehörten Künstler:innen',
          controller.topArtists,
          ({required title, required items}) =>
              MediaRowSectionTv(title: title, items: items, maxDetailLines: 0),
        ),
        shelf(
          'Künstler-Empfehlungen',
          controller.artistRecommendations,
          MediaRowSectionTv.new,
        ),
        shelf(
          'Deine meistgehörten Alben',
          controller.topAlbums,
          MediaRowSectionTv.new,
        ),
        shelf(
          'Album-Empfehlungen',
          controller.albumRecommendations,
          MediaRowSectionTv.new,
        ),
        shelf(
          'Lange nicht gehört',
          controller.rediscoveryTracks,
          MediaListSectionTv.new,
        ),
        for (final section in controller.artistSections)
          shelf(section.title, section.artists, MediaRowSectionTv.new),
        shelf(
          'Kürzlich gespielt',
          controller.recentListens,
          MediaListSectionTv.new,
        ),
      ];
      _shelves = next;
      final openingIndex = shelves.indexWhere(
        (shelf) => shelf.tiles.isNotEmpty,
      );
      return TvPage(
        title: 'Mashin TV',
        loadStatus: loadStatus,
        preloadShelves: true,
        openingShelf: openingIndex < 0
            ? null
            : (
                section:
                    shelves[openingIndex].openingSlide ??
                    shelves[openingIndex].section,
                firstTile: shelves[openingIndex].tiles.first,
              ),
        status: controller.hasLoadError
            ? 'Empfehlungen konnten nicht geladen werden'
            : null,
        isContentReadOnly: openingIndex < 0,
        sections: [
          for (final shelf in shelves.skip(openingIndex + 1)) shelf.section,
        ],
      );
    },
  );
}
