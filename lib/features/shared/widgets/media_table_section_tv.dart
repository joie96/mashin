import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/core_models.dart';
import '../selection/tv_section_selection.dart';
import 'media_formatting.dart';
import 'media_playback.dart';
import 'media_section_tv.dart';

class MediaTableSectionTv extends TvSliverSection {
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
  State<MediaTableSectionTv> createState() => _MediaTableSectionTvState();
}

class _MediaTableSectionTvState extends State<MediaTableSectionTv> {
  static const _rowExtent = 56.0;
  final _rowFocus = <int, _TrackRowFocusNode>{};
  int? _pendingRow;

  @override
  void dispose() {
    for (final node in _rowFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    includeSemantics: false,
    onKeyEvent: _moveBetweenRows,
    child: SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              widget.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        if (widget.items.isEmpty)
          const SliverToBoxAdapter(child: Text('Keine Einträge verfügbar'))
        else
          SliverFixedExtentList.builder(
            itemExtent: _rowExtent,
            itemCount: widget.items.length,
            itemBuilder: (_, index) =>
                _buildTrackRow(widget.items[index], index),
          ),
      ],
    ),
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
    final current = FocusManager.instance.primaryFocus;
    if (current is! _TrackRowFocusNode) return KeyEventResult.ignored;
    final target = current.index + direction;
    if (target < 0 || target >= widget.items.length) {
      return KeyEventResult.ignored;
    }
    if (_pendingRow == target) return KeyEventResult.handled;
    final row = _rowFocus[target];
    if (row?.context != null) {
      _focusRow(row!, direction);
    } else {
      final currentContext = current.context!;
      final render = currentContext.findRenderObject()!;
      final viewport = RenderAbstractViewport.of(render);
      final position = Scrollable.of(currentContext).position;
      final alignment = direction > 0 ? 1.0 : 0.0;
      final offset =
          viewport.getOffsetToReveal(render, alignment).offset +
          direction * _rowExtent;
      _pendingRow = target;
      position.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pendingRow = null;
        final mountedRow = _rowFocus[target];
        if (current.hasPrimaryFocus && mountedRow?.context != null) {
          _focusRow(mountedRow!, direction);
        }
      });
    }
    return KeyEventResult.handled;
  }

  void _focusRow(FocusNode row, int direction) {
    row.requestFocus();
    Scrollable.ensureVisible(
      row.context!,
      duration: const Duration(milliseconds: 140),
      alignmentPolicy: direction > 0
          ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
          : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
  }

  Widget _buildTrackRow(Track track, int index) {
    final tile = widget.buildTile(track);
    final year = track.album?.year;
    final artists = track.artists.map((artist) => artist.name).join(', ');
    return TvMediaCard(
      key: ValueKey((track.provider, track.itemId, index)),
      item: tile,
      focusNode: _rowFocus.putIfAbsent(index, () => _TrackRowFocusNode(index)),
      buildAdditionalSelectionActions: widget.buildAdditionalSelectionActions,
      onOpen: tile.openFromTrackContainer(
        playbackOrderFrom(widget.items, index),
      ),
      artworkSize: 36,
      isHorizontal: true,
      hasIdleBackground: false,
      fallbackIcon: Icons.music_note,
      buildRow: (cover, titleColor) => _cells(
        number: '${index + 1}',
        cover: cover,
        title: tile.title,
        titleColor: titleColor,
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
    required Color? titleColor,
    required String duration,
    required String album,
    required String artist,
    required String year,
    required Widget cover,
    required Widget? source,
  }) => Row(
    spacing: 8,
    children: [
      SizedBox(width: 28, child: _buildPlaybackIndicator(number, titleColor)),
      SizedBox(width: 36, child: cover),
      Expanded(flex: 5, child: _text(title, color: titleColor)),
      SizedBox(width: 54, child: _text(duration, align: TextAlign.right)),
      Expanded(flex: 3, child: _text(album)),
      Expanded(flex: 3, child: _text(artist)),
      SizedBox(width: 40, child: _text(year)),
      SizedBox(width: 48, child: Center(child: source)),
      const SizedBox(width: 28),
    ],
  );

  Widget _buildPlaybackIndicator(String number, Color? accentColor) {
    final coreEvents = accentColor == null
        ? null
        : TvPlaybackScope.maybeOf(context);
    if (accentColor == null || coreEvents == null) {
      return _text(number, align: TextAlign.center);
    }
    return ListenableBuilder(
      listenable: coreEvents,
      builder: (context, child) {
        final playbackState =
          coreEvents.mediaSessionState.playerState.playbackState;
        return Center(
          child: switch (playbackState) {
            PlayState.buffering || PlayState.seeking => SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: accentColor,
              ),
            ),
            _ => Icon(
                playbackState == PlayState.playing
                  ? Icons.pause
                  : Icons.play_arrow,
              size: 16,
              color: accentColor,
            ),
          },
        );
      },
    );
  }

  Widget _text(
    String value, {
    TextAlign align = TextAlign.start,
    Color? color,
  }) => Text(
    value,
    textAlign: align,
    style: color == null ? null : TextStyle(color: color),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

class _TrackRowFocusNode extends FocusNode {
  _TrackRowFocusNode(this.index);

  final int index;
}
