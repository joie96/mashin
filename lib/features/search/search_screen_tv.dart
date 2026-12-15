import 'package:flutter/material.dart';
import '../shared/widgets/page_load_status.dart';
import 'package:flutter/services.dart';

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
  final _pageFocus = FocusNode(canRequestFocus: false);
  final _searchFocus = FocusNode();
  final _query = TextEditingController();
  int _submission = 0;

  @override
  void dispose() {
    _pageFocus.dispose();
    _searchFocus.dispose();
    _query.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submitSearch(String value) async {
    final submission = ++_submission;
    await _controller.runSearch(value.trim());
    if (!mounted || submission != _submission) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && submission == _submission && _searchFocus.hasPrimaryFocus) {
      _focusFirstResult();
    }
  }

  bool _focusFirstResult() {
    final result = _pageFocus.traversalDescendants
        .where((node) => node != _searchFocus)
        .firstOrNull;
    if (result == null) return false;
    result.requestFocus();
    return true;
  }

  KeyEventResult _handleSearchDirection(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      return _focusFirstResult()
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
        (_query.text.isEmpty ||
            (_query.selection.isCollapsed &&
                _query.selection.baseOffset == 0))) {
      const TvShelfStartNotification().dispatch(node.context!);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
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
      return Focus(
        focusNode: _pageFocus,
        child: TvPage(
          title: 'Suche',
          preloadShelves: true,
          loadStatus: ListenableBuilder(
            listenable: _controller.readStatusListenable,
            builder: (context, child) => PageLoadStatus(
              isTv: true,
              isLoading: _controller.isPageLoading,
              hasLoadError: _controller.hasPageLoadError,
            ),
          ),
          sections: [
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Focus(
                  canRequestFocus: false,
                  onKeyEvent: _handleSearchDirection,
                  child: TextField(
                    controller: _query,
                    focusNode: _searchFocus,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'Musik suchen',
                      border: OutlineInputBorder(),
                    ),
                    textInputAction: TextInputAction.search,
                    onEditingComplete: () => SystemChannels.textInput
                        .invokeMethod<void>('TextInput.hide'),
                    onSubmitted: _submitSearch,
                  ),
                ),
              ),
            ),
            MediaListSectionTv(
              title: 'Tracks',
              items: TvShelfTiles(_controller.tracks, tile),
            ),
            MediaRowSectionTv(
              title: 'Alben',
              items: TvShelfTiles(_controller.albums, tile),
            ),
            MediaRowSectionTv(
              title: 'Playlists',
              items: TvShelfTiles(_controller.playlists, tile),
            ),
            MediaRowSectionTv(
              title: 'Künstler:innen',
              items: TvShelfTiles(_controller.artists, tile),
            ),
          ],
        ),
      );
    },
  );
}
