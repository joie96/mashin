import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/core_models.dart';
import '../selection/tv_section_selection.dart';
import 'media_formatting.dart';
import 'media_playback.dart';
import 'media_section_tv.dart';

class MediaTableSectionTv extends StatelessWidget {
  const MediaTableSectionTv({
    super.key,
    required this.title,
    required this.items,
    required this.buildTile,
    this.buildAdditionalSelectionActions,
  });

  final String title;
  final List<Track> items;
  final TvMediaTile Function(Track) buildTile;
  final TvSelectionActions? buildAdditionalSelectionActions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      if (items.isEmpty)
        const Text('Keine Einträge verfügbar')
      else
        Focus(
          canRequestFocus: false,
          onKeyEvent: _moveBetweenRows,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, track) in items.indexed)
                _buildTrackRow(track, index),
            ],
          ),
        ),
    ],
  );

  // At table boundaries the page handles the jump to the adjacent section.
  KeyEventResult _moveBetweenRows(FocusNode table, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
        event is KeyDownEvent) {
      const TvShelfStartNotification().dispatch(table.context!);
      return KeyEventResult.handled;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    final rows = table.traversalDescendants.toList()
      ..sort((first, second) => first.rect.top.compareTo(second.rect.top));
    final current = rows.indexWhere((row) => row.hasPrimaryFocus);
    final target = current + direction;
    if (current < 0 || target < 0 || target >= rows.length) {
      return KeyEventResult.ignored;
    }
    final row = rows[target];
    row.requestFocus();
    Scrollable.ensureVisible(
      row.context!,
      duration: const Duration(milliseconds: 140),
      alignmentPolicy: direction > 0
          ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
    return KeyEventResult.handled;
  }

  Widget _buildTrackRow(Track track, int index) {
    final tile = buildTile(track);
    final year = track.album?.year;
    final artists = track.artists.map((artist) => artist.name).join(', ');
    return TvMediaCard(
      key: ValueKey((track.provider, track.itemId, index)),
      item: tile,
      buildAdditionalSelectionActions: buildAdditionalSelectionActions,
      onOpen: tile.openFromTrackContainer(playbackOrderFrom(items, index)),
      artworkSize: 36,
      isHorizontal: true,
      hasIdleBackground: false,
      fallbackIcon: Icons.music_note,
      buildRow: (cover) => _cells(
        number: '${index + 1}',
        cover: cover,
        title: tile.title,
        duration: track.duration > 0 ? formatDuration(track.duration) : '–',
        album: track.album?.name ?? '–',
        artist: artists.isEmpty ? '–' : artists,
        year: year != null && year > 0 ? '$year' : '–',
        source: tile.providerIcon,
      ),
    );
  }

  Widget _cells({
    required String number,
    required String title,
    required String duration,
    required String album,
    required String artist,
    required String year,
    required Widget cover,
    required Widget? source,
  }) => Row(
    spacing: 8,
    children: [
      SizedBox(width: 28, child: _text(number, align: TextAlign.center)),
      SizedBox(width: 36, child: cover),
      Expanded(flex: 5, child: _text(title)),
      SizedBox(width: 54, child: _text(duration, align: TextAlign.right)),
      Expanded(flex: 3, child: _text(album)),
      Expanded(flex: 3, child: _text(artist)),
      SizedBox(width: 40, child: _text(year)),
      SizedBox(width: 48, child: Center(child: source)),
      const SizedBox(width: 28),
    ],
  );

  Widget _text(String value, {TextAlign align = TextAlign.start}) => Text(
    value,
    textAlign: align,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}
