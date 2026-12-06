import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/session/app_session_controller.dart';
import '../shared/widgets/media_list_section_tv.dart';
import '../shared/widgets/media_row_section_tv.dart';
import '../shared/widgets/media_section_tv.dart';
import '../shared/widgets/session_media_tile_tv.dart';
import 'search_controller.dart' as catalog;

class SearchScreenTv extends StatefulWidget {
  const SearchScreenTv({super.key, required this.session});
  final AppSessionController session;

  @override
  State<SearchScreenTv> createState() => _SearchScreenTvState();
}

class _SearchScreenTvState extends State<SearchScreenTv> {
  late final _controller = catalog.SearchController(
    coreBridge: widget.session.coreBridge,
    userDataController: widget.session.userDataController,
  );
  Timer? _searchDelay;

  @override
  void dispose() {
    _searchDelay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final tile = sessionMediaTileBuilder(context, widget.session.coreBridge);
      return TvPage(
        title: 'Suche',
        status:
            _controller.isLoadingTracks ||
                _controller.isLoadingAlbums ||
                _controller.isLoadingPlaylists ||
                _controller.isLoadingArtists
            ? 'Suche läuft…'
            : null,
        sections: [
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Musik suchen',
                  border: OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.search,
                onChanged: (value) {
                  _searchDelay?.cancel();
                  if (value.trim().isEmpty) {
                    _controller.resetResults();
                  } else {
                    _searchDelay = Timer(
                      const Duration(milliseconds: 300),
                      () => _controller.runSearch(value.trim()),
                    );
                  }
                },
                onSubmitted: (value) {
                  _searchDelay?.cancel();
                  _controller.runSearch(value.trim());
                },
              ),
            ),
          ),
          MediaListSectionTv(
            title: 'Tracks',
            items: _controller.tracks.map(tile).toList(),
          ),
          MediaRowSectionTv(
            title: 'Alben',
            items: _controller.albums.map(tile).toList(),
          ),
          MediaRowSectionTv(
            title: 'Playlists',
            items: _controller.playlists.map(tile).toList(),
          ),
          MediaRowSectionTv(
            title: 'Künstler:innen',
            items: _controller.artists.map(tile).toList(),
          ),
        ],
      );
    },
  );
}
