import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';

import '../shared/widgets/media_section_tv.dart';

/// The grid shares the page viewport and keeps the create action after the last playlist.
class PlaylistGridTv extends TvSliverSection {
  const PlaylistGridTv({
    super.key,
    required this.items,
    required this.createTile,
  }) : super(leadingInset: 0);

  final List<TvMediaTile> items;
  final Widget createTile;

  @override
  State<PlaylistGridTv> createState() => _PlaylistGridTvState();
}

class _PlaylistGridTvState extends State<PlaylistGridTv> {
  static const _tileWidth = 152.0;
  static const _stride = _tileWidth + TvMediaSection.columnSpacing;

  // Keep the original fixed tile size at every screen width.
  @override
  Widget build(BuildContext context) {
    final height = TvMediaCard.heightFor(
      context,
      artworkSize: 136,
      isHorizontal: false,
      maxDetailLines: 0,
    );
    final titleStyle = Theme.of(context).textTheme.titleLarge;
    // Sliver constraints change on every scroll tick. Only a width change
    // needs a new delegate while this widget and its theme are unchanged.
    double? previousWidth;
    late Widget grid;
    return SliverLayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.crossAxisExtent;
        if (width == previousWidth) return grid;
        previousWidth = width;
        final columns = math.max(
          1,
          ((width + TvMediaSection.columnSpacing) / _stride).floor(),
        );
        final remaining =
            width - (columns * _stride - TvMediaSection.columnSpacing);
        return grid = Focus(
          canRequestFocus: false,
          includeSemantics: false,
          onKeyEvent: (node, event) => _moveFocus(node, event, columns, height),
          child: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text('Deine Playlists', style: titleStyle),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.only(right: math.max(0, remaining)),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: height,
                    crossAxisSpacing: TvMediaSection.columnSpacing,
                    mainAxisSpacing: TvMediaSection.rowSpacing,
                  ),
                  itemCount: widget.items.length + 1,
                  itemBuilder: (_, index) => _PlaylistPosition(
                    index: index,
                    child: index == widget.items.length
                        ? widget.createTile
                        : TvMediaCard(
                            item: widget.items[index],
                            artworkSize: 136,
                            maxDetailLines: 0,
                            hasIdleBackground: false,
                          ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Navigation uses row and column indices, including the short last row.
  KeyEventResult _moveFocus(
    FocusNode grid,
    KeyEvent event,
    int columns,
    double height,
  ) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    final index = focused?.context
        ?.getInheritedWidgetOfExactType<_PlaylistPosition>()
        ?.index;
    if (index == null || focused == null) return KeyEventResult.ignored;
    final last = widget.items.length;
    final column = index % columns;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft && column == 0) {
      if (event is KeyDownEvent) {
        const TvShelfStartNotification().dispatch(focused.context!);
      }
      return KeyEventResult.handled;
    }
    final target = switch (key) {
      LogicalKeyboardKey.arrowLeft => index - 1,
      LogicalKeyboardKey.arrowRight =>
        column == columns - 1 || index == last ? index : index + 1,
      LogicalKeyboardKey.arrowUp => index >= columns ? index - columns : null,
      LogicalKeyboardKey.arrowDown =>
        index ~/ columns < last ~/ columns
            ? math.min(last, index + columns)
            : null,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    if (target == index) return KeyEventResult.handled;
    final isMovingUp = target < index;
    bool requestTile() {
      for (final node in grid.traversalDescendants) {
        final context = node.context!;
        if (context.getInheritedWidgetOfExactType<_PlaylistPosition>()?.index !=
            target) {
          continue;
        }
        node.requestFocus();
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 140),
          alignmentPolicy: isMovingUp
              ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
              : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
        return true;
      }
      return false;
    }

    // Repeated keys can outrun the cached rows. Mount the neighbour before moving focus.
    if (!requestTile()) {
      final context = focused.context!;
      final render = context.findRenderObject()!;
      final viewport = RenderAbstractViewport.of(render);
      final position = Scrollable.of(context).position;
      final edge = viewport
          .getOffsetToReveal(render, isMovingUp ? 0 : 1)
          .offset;
      final stride = height + TvMediaSection.rowSpacing;
      final offset = edge + (isMovingUp ? -stride : stride);
      position.jumpTo(
        offset.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focused.hasPrimaryFocus) requestTile();
      });
    }
    return KeyEventResult.handled;
  }
}

class _PlaylistPosition extends InheritedWidget {
  const _PlaylistPosition({required this.index, required super.child});

  final int index;

  @override
  bool updateShouldNotify(_PlaylistPosition oldWidget) =>
      index != oldWidget.index;
}
