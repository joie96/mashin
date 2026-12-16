import 'dart:async';

import 'package:flutter/material.dart';

import '../shared/widgets/media_item_provider_icon.dart';
import '../shared/widgets/page_load_status.dart';
import 'package:flutter/rendering.dart';

import '../core/core_models.dart';
import '../core/core_bridge.dart';
import '../core/core_events.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_mobile.dart';
import '../core/core_userdata.dart';
import '../shared/widgets/media_list_section_mobile.dart';
import '../shared/widgets/media_row_section_mobile.dart';
import '../shared/widgets/media_slide_section_mobile.dart';
import 'home_controller.dart';

class HomeScreenMobile extends StatefulWidget {
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final UserData? userDataController;
  final ValueChanged<Artist>? onOpenArtist;
  final ValueChanged<Album>? onOpenAlbum;
  final ValueChanged<Playlist>? onOpenPlaylist;

  const HomeScreenMobile({
    super.key,
    required this.coreBridge,
    required this.coreEvents,
    this.userDataController,
    this.onOpenArtist,
    this.onOpenAlbum,
    this.onOpenPlaylist,
  });

  @override
  State<HomeScreenMobile> createState() => _HomeScreenMobileState();
}

class _HomeScreenMobileState extends State<HomeScreenMobile> {
  static const double _sectionGap = 32;
  static const double _headingToFirstSectionGap = 20;

  late final HomeController _controller;
  bool _isPageVisible = true;

  // Session data keeps loading while the route is covered.
  @override
  void initState() {
    super.initState();
    _controller = HomeController(
      coreBridge: widget.coreBridge,
      userDataController: widget.userDataController,
    );
    widget.userDataController?.favoritesChanges.addListener(_onUserDataChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_controller.load());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isVisible = ModalRoute.isCurrentOf(context) ?? true;
    if (isVisible && !_isPageVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isPageVisible) unawaited(_controller.load());
      });
    }
    _isPageVisible = isVisible;
  }

  @override
  void dispose() {
    _controller.dispose();
    widget.userDataController?.favoritesChanges.removeListener(
      _onUserDataChanged,
    );
    super.dispose();
  }

  void _onUserDataChanged() {
    _controller.refreshFavoriteStatuses();
  }

  void _openTrackContext(MediaItem item) {
    switch (item) {
      case Track track:
        final Album? album = track.album;
        if (album != null) {
          widget.onOpenAlbum?.call(album);
        }
        break;
      case Album album:
        widget.onOpenAlbum?.call(album);
        break;
      case Artist artist:
        widget.onOpenArtist?.call(artist);
        break;
      case Playlist playlist:
        widget.onOpenPlaylist?.call(playlist);
        break;
      default:
        break;
    }
  }

  Artist? _primaryArtistOf(MediaItem item) {
    final List<Artist> artists = switch (item) {
      Track track => track.artists,
      Album album => album.artists,
      _ => const <Artist>[],
    };
    return artists.firstOrNull;
  }

  List<ContextMenuAction> _buildSelectionMenuActions<T extends MediaItem>(
    List<T> selectedItems,
  ) {
    final List<MediaItem> targets = selectedItems.cast<MediaItem>();
    final MediaItem item = targets.first;
    final List<Track> tracks = targets.whereType<Track>().toList(
      growable: false,
    );
    final bool isSingleTarget = targets.length == 1;
    final bool allFavorite = targets.every(_controller.isItemFavorite);
    final List<ContextMenuAction> actions = <ContextMenuAction>[
      ContextMenuAction(
        label: 'Abspielen',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.play_arrow,
        onSelected: () => widget.coreBridge.queuePlayMedia(targets),
      ),
      if (item is Album || item is Playlist || item is Artist)
        ContextMenuAction(
          label: 'Zufällig abspielen',
          isEnabled: targets.any((target) => target.canPlay),
          icon: Icons.shuffle_outlined,
          onSelected: () =>
              widget.coreBridge.queuePlayMedia(targets, shuffle: true),
        ),
      ContextMenuAction(
        label: 'Radio starten',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.radio_outlined,
        onSelected: () => widget.coreBridge.startRadio(targets),
      ),
      ContextMenuAction(
        label: 'Als Nächstes spielen',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.keyboard_return,
        iconQuarterTurns: 2,
        onSelected: () =>
            widget.coreBridge.queuePlayMedia(targets, option: QueueOption.next),
      ),
      ContextMenuAction(
        label: 'Als Letztes spielen',
        isEnabled: targets.any((target) => target.canPlay),
        icon: Icons.last_page,
        onSelected: () =>
            widget.coreBridge.queuePlayMedia(targets, option: QueueOption.add),
      ),
    ];

    if (isSingleTarget) {
      final Artist? primaryArtist = item is Artist
          ? item
          : _primaryArtistOf(item);
      final Album? primaryAlbum = item is Track ? item.album : null;
      if ((primaryArtist != null && widget.onOpenArtist != null) ||
          (primaryAlbum != null && widget.onOpenAlbum != null)) {
        actions.add(const ContextMenuAction.separator());
        if (primaryArtist != null && widget.onOpenArtist != null) {
          actions.add(
            ContextMenuAction(
              label: 'Künstler:in öffnen',
              icon: Icons.person_outline,
              onSelected: () => widget.onOpenArtist!(primaryArtist),
            ),
          );
        }
        if (primaryAlbum != null && widget.onOpenAlbum != null) {
          actions.add(
            ContextMenuAction(
              label: 'Album öffnen',
              icon: Icons.album_outlined,
              onSelected: () => widget.onOpenAlbum!(primaryAlbum),
            ),
          );
        }
      }
    }

    final UserData? userData = widget.userDataController;
    final editablePlaylists = userData?.playlists.where(
      (playlist) => playlist.isEditable,
    );
    if (tracks.isNotEmpty &&
        userData != null &&
        editablePlaylists!.isNotEmpty) {
      actions
        ..add(const ContextMenuAction.separator())
        ..add(
          ContextMenuAction.submenu(
            label: 'Zu Wiedergabeliste hinzufügen',
            icon: Icons.playlist_add_outlined,
            children: editablePlaylists
                .map(
                  (Playlist playlist) => ContextMenuAction(
                    label: playlist.name,
                    icon: Icons.playlist_play_outlined,
                    onSelected: () =>
                        userData.addPlaylistTracks(playlist.itemId, tracks),
                  ),
                )
                .toList(growable: false),
          ),
        );
    }

    actions
      ..add(const ContextMenuAction.separator())
      ..add(
        ContextMenuAction(
          label: allFavorite
              ? 'Aus Favoriten entfernen'
              : 'Zu Favoriten hinzufügen',
          clearsSelectionOnSuccess: allFavorite,
          icon: allFavorite
              ? Icons.favorite_outlined
              : Icons.favorite_border_outlined,
          isEnabled: widget.userDataController != null,
          onSelected: () async {
            for (final MediaItem target in targets) {
              await _controller.setFavorite(target, !allFavorite);
            }
          },
        ),
      );
    return actions;
  }

  Future<void> _showSelectionMenu<T extends MediaItem>(List<T> items) {
    return const MobileContextMenuPresenter().showContextMenu(
      context: context,
      actions: _buildSelectionMenuActions(items),
    );
  }

  @override
  Widget build(BuildContext context) =>
      RecommendationProviderBadgeScope(child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) {
    return CustomScrollView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(260),
      slivers: <Widget>[
        const SliverPadding(padding: EdgeInsets.only(top: 20)),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          sliver: SliverToBoxAdapter(
            child: PageHeadingMobile(
              title: 'Home',
              status: ListenableBuilder(
                listenable: Listenable.merge([
                  _controller,
                  _controller.readStatusListenable,
                ]),
                builder: (context, child) => PageLoadStatus(
                  isLoading: _controller.isPageLoading,
                  hasLoadError: _controller.hasPageLoadError,
                ),
              ),
            ),
          ),
        ),
        _sectionSliver(
          ListenableBuilder(
            listenable: _controller,
            builder: (context, child) => _controller.hasLoadError
                ? const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Empfehlungen konnten nicht geladen werden.'),
                  )
                : const SizedBox.shrink(),
          ),
        ),
        const SliverPadding(
          padding: EdgeInsets.only(top: _headingToFirstSectionGap),
        ),
        _sectionSliver(
          _RecommendationsSection(
            controller: _controller,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onItemTap: _openTrackContext,
            onSelectionMenuTap: (List<Track> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          _GenrePlaylistsSection(
            controller: _controller,
            coreBridge: widget.coreBridge,
            onItemTap: widget.onOpenPlaylist,
            onSelectionMenuTap: (List<Playlist> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          _ArtistPlaylistsSection(
            controller: _controller,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onItemTap: widget.onOpenPlaylist,
            onSelectionMenuTap: (List<Playlist> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          _TopTracksSection(
            controller: _controller,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onItemTap: _openTrackContext,
            onSelectionMenuTap: (List<Track> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          _TopArtistsSection(
            controller: _controller,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onItemTap: widget.onOpenArtist,
            onSelectionMenuTap: (List<Artist> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          ListenableBuilder(
            listenable: _controller.personalSectionsListenable,
            builder: (context, child) => Column(
              children: [
                _personalRow<Artist>(
                  'user_artist_recommendations',
                  'Künstler-Empfehlungen',
                  _controller.artistRecommendations,
                  widget.onOpenArtist,
                ),
                const SizedBox(height: _sectionGap),
                _personalRow<Album>(
                  'user_top_albums_monthly',
                  'Deine meistgehörten Alben',
                  _controller.topAlbums,
                  widget.onOpenAlbum,
                ),
                const SizedBox(height: _sectionGap),
                _personalRow<Album>(
                  'user_album_recommendations',
                  'Album-Empfehlungen',
                  _controller.albumRecommendations,
                  widget.onOpenAlbum,
                ),
              ],
            ),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        ListenableBuilder(
          listenable: _controller.personalSectionsListenable,
          builder: (context, child) => _sectionSliver(
            MediaListSectionMobile<Track>(
              title: 'Lange nicht gehört',
              items: _controller.rediscoveryTracks,
              isLoading: _controller.isFolderLoading('user_rediscovery_tracks'),
              emptyText: 'Keine Tracks verfügbar.',
              coreBridge: widget.coreBridge,
              coreEvents: widget.coreEvents,
              onItemTap: _openTrackContext,
              onSelectionMenuTap: (items) =>
                  unawaited(_showSelectionMenu(items)),
            ),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          _ArtistSections(
            controller: _controller,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onItemTap: widget.onOpenArtist,
            onSelectionMenuTap: (List<Artist> items) =>
                unawaited(_showSelectionMenu(items)),
            sectionGap: _sectionGap,
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(top: _sectionGap)),
        _sectionSliver(
          _RecentListensSection(
            controller: _controller,
            coreBridge: widget.coreBridge,
            coreEvents: widget.coreEvents,
            onItemTap: _openTrackContext,
            onSelectionMenuTap: (List<Track> items) =>
                unawaited(_showSelectionMenu(items)),
          ),
        ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }

  Widget _sectionSliver(Widget child) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      sliver: SliverToBoxAdapter(child: RepaintBoundary(child: child)),
    );
  }

  // Personal recommendation rows retain the mobile selection workflow.
  Widget _personalRow<T extends MediaItem>(
    String folderId,
    String title,
    List<T> items,
    ValueChanged<T>? onItemTap,
  ) => MediaRowSectionMobile<T>(
    title: title,
    items: items,
    isLoading: _controller.isFolderLoading(folderId),
    emptyText: 'Keine Empfehlungen verfügbar.',
    coreBridge: widget.coreBridge,
    coreEvents: widget.coreEvents,
    onItemTap: onItemTap,
    onSelectionMenuTap: (items) => unawaited(_showSelectionMenu(items)),
  );
}

class _RecommendationsSection extends StatelessWidget {
  const _RecommendationsSection({
    required this.controller,
    required this.coreBridge,
    required this.coreEvents,
    required this.onItemTap,
    required this.onSelectionMenuTap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final ValueChanged<Track> onItemTap;
  final ValueChanged<List<Track>> onSelectionMenuTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.recommendationsListenable,
      builder: (BuildContext context, Widget? child) =>
          MediaSlideSectionMobile<Track>(
            title: 'Unsere Empfehlungen für dich',
            startsTrackRadio: true,
            isLoading: controller.isLoadingRecommendations,
            items: controller.recommendationItems,
            emptyText: 'Keine Empfehlungen verfügbar.',
            coreBridge: coreBridge,
            coreEvents: coreEvents,
            onItemTap: onItemTap,
            onSelectionMenuTap: onSelectionMenuTap,
          ),
    );
  }
}

class _GenrePlaylistsSection extends StatelessWidget {
  const _GenrePlaylistsSection({
    required this.controller,
    required this.coreBridge,
    required this.onItemTap,
    required this.onSelectionMenuTap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final ValueChanged<Playlist>? onItemTap;
  final ValueChanged<List<Playlist>> onSelectionMenuTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.genrePlaylistsListenable,
      builder: (BuildContext context, Widget? child) =>
          MediaListSectionMobile<Playlist>(
            title: 'Genres, die du liebst',
            isLoading: controller.isLoadingGenrePlaylists,
            items: controller.genrePlaylists,
            emptyText: 'Keine Genre-Playlists verfügbar.',
            coreBridge: coreBridge,
            onItemTap: onItemTap,
            onSelectionMenuTap: onSelectionMenuTap,
          ),
    );
  }
}

class _ArtistSections extends StatelessWidget {
  const _ArtistSections({
    required this.controller,
    required this.coreBridge,
    required this.coreEvents,
    required this.onItemTap,
    required this.onSelectionMenuTap,
    required this.sectionGap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final ValueChanged<Artist>? onItemTap;
  final ValueChanged<List<Artist>> onSelectionMenuTap;
  final double sectionGap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.artistSectionsListenable,
      builder: (BuildContext context, Widget? child) {
        final List<HomeArtistSection> sections = controller.artistSections;
        final bool showPlaceholder =
            controller.isLoadingArtistSections || sections.isEmpty;

        return Column(
          children: <Widget>[
            for (
              int index = 0;
              index < (showPlaceholder ? 1 : sections.length);
              index++
            ) ...<Widget>[
              if (index > 0) SizedBox(height: sectionGap),
              MediaRowSectionMobile<Artist>(
                title: showPlaceholder
                    ? 'Künstler:innen entdecken'
                    : sections[index].title,
                isLoading:
                    showPlaceholder && controller.isLoadingArtistSections,
                items: showPlaceholder
                    ? const <Artist>[]
                    : sections[index].artists,
                emptyText: 'Keine Künstlerempfehlungen verfügbar.',
                coreBridge: coreBridge,
                coreEvents: coreEvents,
                onItemTap: onItemTap,
                onSelectionMenuTap: onSelectionMenuTap,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ArtistPlaylistsSection extends StatelessWidget {
  const _ArtistPlaylistsSection({
    required this.controller,
    required this.coreBridge,
    required this.coreEvents,
    required this.onItemTap,
    required this.onSelectionMenuTap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final ValueChanged<Playlist>? onItemTap;
  final ValueChanged<List<Playlist>> onSelectionMenuTap;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.artistPlaylistsListenable,
        builder: (BuildContext context, Widget? child) {
          return MediaRowSectionMobile<Playlist>(
            title: 'Playlists, die du lieben wirst',
            isLoading: controller.isLoadingPlaylists,
            items: controller.artistPlaylists,
            emptyText: 'Keine Artist-Playlists verfügbar.',
            coreBridge: coreBridge,
            coreEvents: coreEvents,
            onItemTap: onItemTap,
            onSelectionMenuTap: onSelectionMenuTap,
            showPlaylistDetails: false,
          );
        },
      ),
    );
  }
}

class _TopTracksSection extends StatelessWidget {
  const _TopTracksSection({
    required this.controller,
    required this.coreBridge,
    required this.coreEvents,
    required this.onItemTap,
    required this.onSelectionMenuTap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final ValueChanged<MediaItem> onItemTap;
  final ValueChanged<List<Track>> onSelectionMenuTap;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.topTracksListenable,
        builder: (BuildContext context, Widget? child) {
          return MediaListSectionMobile<Track>(
            title: 'Deine meistgehörten Tracks',
            isLoading: controller.isLoadingTopTracks,
            items: controller.topTracks,
            emptyText: 'Keine Top-Tracks verfügbar.',
            coreBridge: coreBridge,
            coreEvents: coreEvents,
            onItemTap: onItemTap,
            onSelectionMenuTap: onSelectionMenuTap,
          );
        },
      ),
    );
  }
}

class _TopArtistsSection extends StatelessWidget {
  const _TopArtistsSection({
    required this.controller,
    required this.coreBridge,
    required this.coreEvents,
    required this.onItemTap,
    required this.onSelectionMenuTap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final ValueChanged<Artist>? onItemTap;
  final ValueChanged<List<Artist>> onSelectionMenuTap;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.topArtistsListenable,
        builder: (BuildContext context, Widget? child) {
          return MediaRowSectionMobile<Artist>(
            title: 'Deine meistgehörten Künstler:innen',
            isLoading: controller.isLoadingTopArtists,
            items: controller.topArtists,
            emptyText: 'Keine Top-Artists verfügbar.',
            coreBridge: coreBridge,
            coreEvents: coreEvents,
            onItemTap: onItemTap,
            onSelectionMenuTap: onSelectionMenuTap,
          );
        },
      ),
    );
  }
}

class _RecentListensSection extends StatelessWidget {
  const _RecentListensSection({
    required this.controller,
    required this.coreBridge,
    required this.coreEvents,
    required this.onItemTap,
    required this.onSelectionMenuTap,
  });

  final HomeController controller;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final ValueChanged<MediaItem> onItemTap;
  final ValueChanged<List<Track>> onSelectionMenuTap;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: controller.recentListensListenable,
        builder: (BuildContext context, Widget? child) {
          return MediaRowSectionMobile<Track>(
            title: 'Kürzlich gespielt',
            startsTrackRadio: true,
            isLoading: controller.isLoadingRecentListens,
            items: controller.recentListens,
            emptyText: 'Keine kürzlich gehörten Tracks verfügbar.',
            coreBridge: coreBridge,
            coreEvents: coreEvents,
            onItemTap: onItemTap,
            onSelectionMenuTap: onSelectionMenuTap,
          );
        },
      ),
    );
  }
}
