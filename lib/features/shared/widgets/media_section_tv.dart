import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_models.dart';
import '../selection/tv_section_selection.dart';
import 'media_image.dart';
import 'media_playback.dart';

class TvShelfStartNotification extends Notification {
  const TvShelfStartNotification();
}

typedef TvArtistBackdrop = ({
  (String, String) identity,
  Future<String?> Function() load,
});

class _TvTileFocused extends Notification {
  const _TvTileFocused(this.backdrop);

  final TvArtistBackdrop? backdrop;
}

class TvMediaTile {
  const TvMediaTile({
    required this.title,
    this.subtitle,
    this.tertiary,
    this.artwork,
    this.providerIcon,
    this.artistBackdrop,
    this.onOpen,
    this.onPlayTracks,
    this.mediaItem,
    this.buildSelectionActions,
    this.selectionKey,
    this.isCircular = false,
  });

  final String title;
  final String? subtitle;
  final String? tertiary;
  final Widget? artwork;
  final Widget? providerIcon;
  final TvArtistBackdrop? artistBackdrop;
  final VoidCallback? onOpen;
  final ValueChanged<List<Track>>? onPlayTracks;
  final MediaItem? mediaItem;
  final TvSelectionActions? buildSelectionActions;
  final Object? selectionKey;
  final bool isCircular;

  VoidCallback? openFromTrackContainer(Iterable<Track> tracks) {
    final playTracks = onPlayTracks;
    final selected = mediaItem;
    if (selected is! Track || playTracks == null) return onOpen;
    return () {
      if (selected.canPlay) {
        playTracks(tracks.where((track) => track.canPlay).toList());
      }
    };
  }
}

VoidCallback? openTvTrackContainer(List<TvMediaTile> tiles, int index) =>
    tiles[index].openFromTrackContainer(
        playbackOrderFrom(tiles, index)
          .map((tile) => tile.mediaItem)
          .whereType<Track>(),
    );

class TvPage extends StatefulWidget {
  const TvPage({
    super.key,
    required this.title,
    required this.sections,
    this.pageHeader,
    this.openingShelf,
    this.status,
    this.isContentReadOnly = false,
    this.autofocus = false,
  });

  final String title;
  final String? status;
  final List<Widget> sections;
  final Widget? pageHeader;
  final ({Widget section, TvMediaTile firstTile})? openingShelf;
  final bool isContentReadOnly;
  final bool autofocus;

  @override
  State<TvPage> createState() => _TvPageState();
}

class _TvPageState extends State<TvPage> {
  final _scroll = ScrollController();
  final _pageFocus = FocusNode(debugLabel: 'TV page');
  final _selection = TvSelectionController();

  @override
  void didUpdateWidget(TvPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isContentReadOnly &&
        !widget.isContentReadOnly &&
        _pageFocus.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageFocus.hasPrimaryFocus) {
          _focusAdjacentSection(_pageFocus, 1);
        }
      });
    }
  }

  @override
  void dispose() {
    _selection.dispose();
    _pageFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _handleDirection(FocusNode page, KeyEvent event) {
    if (widget.isContentReadOnly &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      const TvShelfStartNotification().dispatch(page.context!);
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => null,
    };
    if (direction == null) return KeyEventResult.ignored;
    if (!widget.isContentReadOnly) {
      _focusAdjacentSection(page, direction);
    } else {
      final position = _scroll.position;
      final target = (position.pixels + direction * 144).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (target != position.pixels) {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
        );
      }
    }
    return KeyEventResult.handled;
  }

  void _focusAdjacentSection(FocusNode page, int direction) {
    final sections =
        page.descendants
            .where((node) => node.context?.widget is _TvSectionFocus)
            .where((node) => node.traversalDescendants.isNotEmpty)
            .toList()
          ..sort((first, second) => first.rect.top.compareTo(second.rect.top));
    final current = sections.indexWhere((section) => section.hasFocus);
    final target = current < 0
        ? (direction > 0 ? 0 : sections.length - 1)
        : current + direction;
    if (target < 0 || target >= sections.length) return;

    final focused = FocusManager.instance.primaryFocus;
    final tiles = sections[target].traversalDescendants.toList();
    if (current >= 0 && focused != null) {
      final column = focused.rect.center.dx;
      tiles.sort((first, second) {
        final distance = (first.rect.center.dx - column).abs().compareTo(
          (second.rect.center.dx - column).abs(),
        );
        return distance != 0
            ? distance
            : direction * first.rect.top.compareTo(second.rect.top);
      });
    }
    final tile = tiles.first;
    tile.requestFocus();
    _revealShelfTile(tile.context!, movingLeft: false);
  }

  void _centerSection(BuildContext context) {
    final section = context.findRenderObject();
    if (!_scroll.hasClients || section == null || !section.attached) return;
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findRenderObject();
    final target =
        section is RenderBox &&
            section.size.height > _scroll.position.viewportDimension &&
            focused != null &&
            focused.attached
        ? focused
        : section;
    _scroll.position.ensureVisible(
      target,
      alignment: 0.5,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildSection(Widget section) => Builder(
    builder: (context) => _TvSectionFocus(
      onFocusChange: (isFocused) {
        if (isFocused) _centerSection(context);
      },
      child: section,
    ),
  );

  Widget _buildHeading(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.title, style: Theme.of(context).textTheme.headlineLarge),
      if (widget.status case final status?)
        Text(
          status,
          style: TextStyle(color: context.mashinColors.textSecondary),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _selection,
    builder: (context, child) => PopScope<void>(
      canPop: !TickerMode.valuesOf(context).enabled || !_selection.isActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && TickerMode.valuesOf(context).enabled) _selection.clear();
      },
      child: child!,
    ),
    child: TvSectionSelection(controller: _selection, child: _buildPage()),
  );

  Widget _buildPage() => Focus(
    focusNode: _pageFocus,
    autofocus: widget.autofocus,
    skipTraversal: !widget.isContentReadOnly,
    onKeyEvent: _handleDirection,
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        controller: _scroll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.openingShelf case final opening?)
              _TvOpeningShelf(
                key: ValueKey(opening.firstTile.title),
                viewportHeight: constraints.maxHeight,
                firstTile: opening.firstTile,
                heading: _buildHeading(context),
                child: _buildSection(opening.section),
              )
            else if (widget.pageHeader case final header?)
              _buildSection(header)
            else
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: _buildHeading(context),
              ),
            for (final section in widget.sections)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: _buildSection(section),
              ),
            if (!widget.isContentReadOnly)
              SizedBox(height: constraints.maxHeight / 2),
          ],
        ),
      ),
    ),
  );
}

class _TvOpeningShelf extends StatefulWidget {
  const _TvOpeningShelf({
    super.key,
    required this.viewportHeight,
    required this.firstTile,
    required this.heading,
    required this.child,
  });

  final double viewportHeight;
  final TvMediaTile firstTile;
  final Widget heading;
  final Widget child;

  @override
  State<_TvOpeningShelf> createState() => _TvOpeningShelfState();
}

class _TvOpeningShelfState extends State<_TvOpeningShelf> {
  final _sources = <(String, String), Future<String?>>{};
  TvArtistBackdrop? _selectedBackdrop;
  bool _hasSelectedTile = false;

  @override
  Widget build(BuildContext context) {
    final backdrop = _hasSelectedTile
        ? _selectedBackdrop
        : widget.firstTile.artistBackdrop;
    final background = context.mashinColors.bgPrimary;
    const imageWidthFactor = 0.92;
    const imageLeft = 1 - imageWidthFactor;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.viewportHeight * 0.60),
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          if (backdrop != null)
            Positioned.fill(
              bottom: -widget.viewportHeight * 0.12,
              child: ExcludeSemantics(
                child: FutureBuilder<String?>(
                  future: _sources.putIfAbsent(
                    backdrop.identity,
                    backdrop.load,
                  ),
                  builder: (context, snapshot) {
                    final source =
                        snapshot.connectionState == ConnectionState.done
                        ? snapshot.data
                        : null;
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: source == null
                          ? const SizedBox.shrink()
                          : Stack(
                              key: ValueKey(source),
                              fit: StackFit.expand,
                              children: [
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: FractionallySizedBox(
                                    widthFactor: imageWidthFactor,
                                    heightFactor: 1,
                                    child: MediaImage(
                                      source: source,
                                      fit: BoxFit.cover,
                                      fallback: const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: _TvBackdropEllipse.center,
                                      radius: 0.86,
                                      transform: const _TvBackdropEllipse(),
                                      stops: const [0.18, 0.48, 0.76, 0.92],
                                      colors: [
                                        background.withValues(alpha: 0.14),
                                        background.withValues(alpha: 0.28),
                                        background.withValues(alpha: 0.72),
                                        background,
                                      ],
                                    ),
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      stops: const [
                                        imageLeft,
                                        imageLeft + 0.06,
                                      ],
                                      colors: [
                                        background,
                                        background.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    );
                  },
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: widget.heading,
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 80),
              child: NotificationListener<_TvTileFocused>(
                onNotification: (notification) {
                  setState(() {
                    _hasSelectedTile = true;
                    _selectedBackdrop = notification.backdrop;
                  });
                  return true;
                },
                child: widget.child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TvBackdropEllipse extends GradientTransform {
  const _TvBackdropEllipse();

  static const center = Alignment(0.75, -0.90);
  static const _verticalStretch = 1.19;
  static const _lowerLeftSlant = 0.18;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final pivot = center.withinRect(bounds);
    final shortestSide = bounds.shortestSide;
    if (shortestSide <= 0) return Matrix4.identity();
    final scaleX = bounds.width / shortestSide;
    final scaleY = bounds.height / shortestSide * _verticalStretch;
    final shearX = -scaleX * _verticalStretch * _lowerLeftSlant;
    return Matrix4.diagonal3Values(scaleX, scaleY, 1)
      ..setEntry(0, 1, shearX)
      ..setTranslationRaw(
        pivot.dx * (1 - scaleX) - pivot.dy * shearX,
        pivot.dy * (1 - scaleY),
        0,
      );
  }
}

class _TvSectionFocus extends Focus {
  const _TvSectionFocus({required super.child, required super.onFocusChange})
    : super(canRequestFocus: false);
}

void _revealShelfTile(BuildContext context, {required bool movingLeft}) {
  final position = Scrollable.maybeOf(context, axis: Axis.horizontal)?.position;
  final tile = context.findRenderObject();
  if (position == null || tile == null || !tile.attached) return;
  final viewport = RenderAbstractViewport.maybeOf(tile);
  if (viewport == null) return;
  final start = viewport.getOffsetToReveal(tile, 0).offset;
  final end = viewport.getOffsetToReveal(tile, 1).offset;
  final pixels = position.pixels;
  final target = (end <= start
          ? pixels.clamp(end, start)
          : movingLeft
          ? start
          : end)
      .clamp(position.minScrollExtent, position.maxScrollExtent);
  if (target == pixels) {
    if (position.isScrollingNotifier.value) position.jumpTo(pixels);
    return;
  }
  position.animateTo(
    target,
    duration: const Duration(milliseconds: 140),
    curve: Curves.easeOut,
  );
}

class _TvShelfColumnIndex extends InheritedWidget {
  const _TvShelfColumnIndex({required this.index, required super.child});

  final int index;

  @override
  bool updateShouldNotify(_TvShelfColumnIndex oldWidget) =>
      index != oldWidget.index;
}

class TvMediaSection extends StatelessWidget {
  static const double rowSpacing = 8;
  static const double columnSpacing = 12;

  const TvMediaSection({
    super.key,
    this.title,
    required this.children,
    this.emptyText = 'Keine Einträge verfügbar',
  }) : tileWidth = null,
       shelfHeight = null,
       itemCount = null,
       rowsPerColumn = 1,
       wrapsTiles = false,
      scrollController = null,
      scrollPadding = null,
       itemBuilder = null;

  const TvMediaSection.builder({
    super.key,
    required this.title,
    required this.tileWidth,
    required this.shelfHeight,
    required this.itemCount,
    required this.itemBuilder,
    this.rowsPerColumn = 1,
    this.wrapsTiles = false,
    this.scrollController,
    this.scrollPadding,
    this.emptyText = 'Keine Einträge verfügbar',
  }) : assert(rowsPerColumn > 0),
       assert(!wrapsTiles || rowsPerColumn == 1),
       children = const [];

  final String? title;
  final List<Widget> children;
  final String emptyText;
  final double? tileWidth;
  final double? shelfHeight;
  final int? itemCount;
  final int rowsPerColumn;
  final bool wrapsTiles;
  final ScrollController? scrollController;
  final EdgeInsets? scrollPadding;
  final IndexedWidgetBuilder? itemBuilder;

  KeyEventResult _moveAlongShelf(FocusNode shelf, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (wrapsTiles) return _moveBetweenWrappedTiles(shelf, event);
    final verticalDirection = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      _ => null,
    };
    if (rowsPerColumn > 1 && verticalDirection != null) {
      final focused = FocusManager.instance.primaryFocus;
      if (focused == null) return KeyEventResult.ignored;
      final origin = focused.rect.center;
      final target = shelf.traversalDescendants.where((tile) {
        final delta = tile.rect.center - origin;
        return delta.dx.abs() < 1 && delta.dy * verticalDirection > 1;
      }).firstOrNull;
      if (target == null) return KeyEventResult.ignored;
      target.requestFocus();
      return KeyEventResult.handled;
    }
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => null,
    };
    if (direction == null) return KeyEventResult.ignored;
    final tiles = shelf.traversalDescendants.toList()
      ..sort((first, second) => first.rect.left.compareTo(second.rect.left));
    final index = tiles.indexWhere((tile) => tile.hasPrimaryFocus);
    if (index < 0) return KeyEventResult.ignored;
    final focused = tiles[index];
    final column = _columnOf(focused);
    if (scrollController != null && rowsPerColumn == 1 && column != null) {
      final nextColumn = column + direction;
      if (nextColumn >= 0 && nextColumn < itemCount!) {
        _focusShelfColumn(shelf, focused, nextColumn, movingLeft: direction < 0);
        return KeyEventResult.handled;
      }
      if (direction > 0) return KeyEventResult.handled;
    }
    final adjacent = index + direction;
    final target = rowsPerColumn == 1
        ? (adjacent >= 0 && adjacent < tiles.length ? tiles[adjacent] : null)
        : _adjacentColumnTile(tiles, tiles[index], direction);
    if (target != null) {
      target.requestFocus();
      _revealShelfTile(target.context!, movingLeft: direction < 0);
    } else if (direction < 0 && event is KeyDownEvent) {
      final tileContext = tiles[index].context!;
      if (column != null && column != 0) {
        _revealShelfTile(tileContext, movingLeft: true);
        return KeyEventResult.handled;
      }
      final position = Scrollable.maybeOf(
        tileContext,
        axis: Axis.horizontal,
      )?.position;
      if (position != null &&
          position.pixels > position.minScrollExtent + 0.5) {
        position.animateTo(
          position.minScrollExtent,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
        );
      } else {
        const TvShelfStartNotification().dispatch(tileContext);
      }
    }
    return KeyEventResult.handled;
  }

  int? _columnOf(FocusNode tile) => tile.context
      ?.getInheritedWidgetOfExactType<_TvShelfColumnIndex>()
      ?.index;

  // A rapid D-pad step can reach a neighbor before the lazy list builds it.
  void _focusShelfColumn(
    FocusNode shelf,
    FocusNode focused,
    int column, {
    required bool movingLeft,
  }) {
    FocusNode? findTarget() => shelf.traversalDescendants
        .where((tile) => _columnOf(tile) == column)
        .firstOrNull;
    if (findTarget() case final target?) {
      target.requestFocus();
      _revealShelfTile(target.context!, movingLeft: movingLeft);
      return;
    }
    final position = scrollController!.position;
    final stride = tileWidth! + columnSpacing;
    final start = (scrollPadding?.left ?? 0) + column * stride;
    final end = start + tileWidth! - position.viewportDimension;
    final offset = (movingLeft ? start : end)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    position.jumpTo(offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focused.hasPrimaryFocus) findTarget()?.requestFocus();
    });
  }

  KeyEventResult _moveBetweenWrappedTiles(FocusNode shelf, KeyEvent event) {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight => const Offset(1, 0),
      LogicalKeyboardKey.arrowUp => const Offset(0, -1),
      LogicalKeyboardKey.arrowDown => const Offset(0, 1),
      _ => null,
    };
    if (direction == null) return KeyEventResult.ignored;
    final origin = focused.rect.center;
    final isHorizontal = direction.dx != 0;
    final candidates =
        shelf.traversalDescendants.where((tile) {
          final offset = tile.rect.center - origin;
          return isHorizontal
              ? offset.dy.abs() < 1 && offset.dx * direction.dx > 1
              : offset.dy * direction.dy > 1;
        }).toList()..sort((first, second) {
          final firstOffset = first.rect.center - origin;
          final secondOffset = second.rect.center - origin;
          if (!isHorizontal) {
            final rows = firstOffset.dy.abs().compareTo(secondOffset.dy.abs());
            if (rows != 0) return rows;
          }
          return firstOffset.dx.abs().compareTo(secondOffset.dx.abs());
        });
    if (candidates.firstOrNull case final target?) {
      target.requestFocus();
      Scrollable.ensureVisible(
        target.context!,
        duration: const Duration(milliseconds: 140),
        alignmentPolicy: direction.dy < 0
            ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      return KeyEventResult.handled;
    }
    if (!isHorizontal) return KeyEventResult.ignored;
    if (direction.dx < 0 && event is KeyDownEvent) {
      const TvShelfStartNotification().dispatch(focused.context!);
    }
    return KeyEventResult.handled;
  }

  FocusNode? _adjacentColumnTile(
    List<FocusNode> tiles,
    FocusNode focused,
    int direction,
  ) {
    final origin = focused.rect.center;
    final candidates =
        tiles.where((tile) {
          return (tile.rect.center.dx - origin.dx) * direction > 1;
        }).toList()..sort((first, second) {
          final firstOffset = first.rect.center - origin;
          final secondOffset = second.rect.center - origin;
          final columns = firstOffset.dx.abs().compareTo(secondOffset.dx.abs());
          return columns != 0
              ? columns
              : firstOffset.dy.abs().compareTo(secondOffset.dy.abs());
        });
    return candidates.firstOrNull;
  }

  Widget _buildShelfColumn(BuildContext context, int column) {
    final start = column * rowsPerColumn;
    if (rowsPerColumn == 1) return itemBuilder!(context, start);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: rowSpacing,
      children: [
        for (
          var row = 0;
          row < rowsPerColumn && start + row < itemCount!;
          row++
        )
          itemBuilder!(context, start + row),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (title case final heading?) ...[
        Text(heading, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
      ],
      if ((itemCount ?? children.length) == 0)
        Text(
          emptyText,
          style: TextStyle(color: context.mashinColors.textSecondary),
        )
      else
        Focus(
          canRequestFocus: false,
          onKeyEvent: _moveAlongShelf,
          child: FocusTraversalGroup(
            child: tileWidth == null
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 12,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: children,
                    ),
                  )
                : wrapsTiles
                ? Wrap(
                    spacing: columnSpacing,
                    runSpacing: rowSpacing,
                    children: [
                      for (var index = 0; index < itemCount!; index++)
                        SizedBox(
                          width: tileWidth,
                          height: shelfHeight,
                          child: itemBuilder!(context, index),
                        ),
                    ],
                  )
                : SizedBox(
                    height: shelfHeight,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      primary: false,
                      controller: scrollController,
                      padding: scrollPadding,
                      scrollCacheExtent: ScrollCacheExtent.pixels(
                        (tileWidth! + 12) * 2,
                      ),
                      itemExtent: tileWidth! + columnSpacing,
                      itemCount:
                          (itemCount! + rowsPerColumn - 1) ~/ rowsPerColumn,
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.only(right: columnSpacing),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: SizedBox(
                            width: tileWidth,
                            child: _TvShelfColumnIndex(
                              index: index,
                              child: _buildShelfColumn(context, index),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
    ],
  );
}

const double _tvCardPadding = 8;

class TvMediaCard extends StatelessWidget {
  static const double _leadingContentGap = 12;
  static const double _titleSize = 14;
  static const double _detailSize = 12;
  static const double _lineHeight = 1.25;

  static double heightFor(
    BuildContext context, {
    required double artworkSize,
    bool isHorizontal = true,
    int maxDetailLines = 2,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final labelHeight =
        (scaler.scale(_titleSize) +
            maxDetailLines * scaler.scale(_detailSize)) *
        _lineHeight;
    final contentHeight = isHorizontal
        ? math.max(28.0, math.max(artworkSize, labelHeight))
        : artworkSize + 8 + labelHeight;
    return (contentHeight + 2 * _tvCardPadding).ceilToDouble();
  }

  const TvMediaCard({
    super.key,
    required this.item,
    this.artworkSize = 64,
    this.isHorizontal = false,
    this.maxDetailLines = 2,
    this.showsProviderOnArtwork = false,
    this.leadingAccentWidth,
    this.hasIdleBackground = true,
    this.hasAccentedTitle = false,
    this.fallbackIcon = Icons.album_outlined,
    this.isListRow = false,
    this.buildRow,
    this.onOpen,
    this.buildAdditionalSelectionActions,
  });

  final TvMediaTile item;
  final double artworkSize;
  final bool isHorizontal;
  final int maxDetailLines;
  final bool showsProviderOnArtwork;
  final double? leadingAccentWidth;
  final bool hasIdleBackground;
  final bool hasAccentedTitle;
  final IconData fallbackIcon;
  final bool isListRow;
  final Widget Function(Widget cover)? buildRow;
  final VoidCallback? onOpen;
  final TvSelectionActions? buildAdditionalSelectionActions;

  static Color _focusedTitleColor(Color accent, Color background) {
    final backgroundLuminance = background.computeLuminance();
    final contrastColor = backgroundLuminance > 0.179
        ? Colors.black
        : Colors.white;
    for (var step = 3; step < 10; step++) {
      final candidate = Color.lerp(accent, contrastColor, step / 10)!;
      final luminance = candidate.computeLuminance();
      final contrast = (math.max(luminance, backgroundLuminance) + 0.05) /
          (math.min(luminance, backgroundLuminance) + 0.05);
      if (contrast >= 4.5) return candidate;
    }
    return contrastColor;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final shouldPaintIdleBackground = hasIdleBackground && !item.isCircular;
    void notifyFocus(bool isFocused) {
      if (isFocused && context.mounted) {
        _TvTileFocused(item.artistBackdrop).dispatch(context);
      }
    }

    final artwork = SizedBox.square(
      dimension: artworkSize,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          item.isCircular ? artworkSize / 2 : 5,
        ),
        child:
            item.artwork ??
            ColoredBox(
              color: colors.bgTertiary,
              child: Icon(fallbackIcon, color: colors.accent),
            ),
      ),
    );
    Widget buildTitle({Color? color}) => Text(
      item.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w700,
        fontSize: _titleSize,
        height: _lineHeight,
      ),
    );
    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasAccentedTitle)
          Builder(
            builder: (context) => buildTitle(
              color: Focus.of(context).hasFocus
                  ? _focusedTitleColor(colors.accent, colors.textPrimary)
                  : colors.accent,
            ),
          )
        else
          buildTitle(),
        for (final detail in [
          if (maxDetailLines >= 1) item.subtitle,
          if (maxDetailLines >= 2) item.tertiary,
        ].nonNulls)
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: _detailSize, height: _lineHeight),
          ),
      ],
    );
    final providerIcon = leadingAccentWidth == null ? item.providerIcon : null;
    final hasProviderOverlay =
        providerIcon != null && (showsProviderOnArtwork || !isHorizontal);
    final cover = hasProviderOverlay
        ? Stack(
            children: [
              artwork,
              Positioned(left: 6, top: 6, child: providerIcon),
            ],
          )
        : artwork;
    final trailingLabels = providerIcon == null || hasProviderOverlay
        ? labels
        : Row(
            spacing: 8,
            children: [
              Expanded(child: labels),
              providerIcon,
            ],
          );
    Widget buildContent(double scale) {
      final scaledCover = Transform.scale(scale: scale, child: cover);
      if (buildRow case final builder?) return builder(scaledCover);
      final rowLabels = isListRow
          ? Padding(
              padding: const EdgeInsets.only(right: 28),
              child: trailingLabels,
            )
          : trailingLabels;
      return leadingAccentWidth != null
          ? Padding(
              padding: EdgeInsets.only(
                left: leadingAccentWidth! + _leadingContentGap - _tvCardPadding,
              ),
              child: rowLabels,
            )
          : isHorizontal
          ? Row(
              spacing: _leadingContentGap,
              children: [
                scaledCover,
                Expanded(child: rowLabels),
              ],
            )
          : Column(
              spacing: 8,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [scaledCover, labels],
            );
    }

    final open = onOpen ?? item.onOpen;
    if (open == null) {
      return Focus(
        onFocusChange: notifyFocus,
        child: Builder(
          builder: (context) {
            final hasFocus = Focus.of(context).hasFocus;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: hasFocus
                    ? colors.textPrimary
                    : shouldPaintIdleBackground
                    ? colors.bgSecondary
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.all(_tvCardPadding),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: hasFocus ? colors.bgPrimary : colors.textPrimary,
                  ),
                  child: buildContent(1),
                ),
              ),
            );
          },
        ),
      );
    }
    Widget buildButton(double scale, bool isSelected, VoidCallback onPressed) =>
        FilledButton(
          onPressed: onPressed,
          onFocusChange: notifyFocus,
          style: tvButtonStyle(
            context,
            isSelected: isSelected,
            hasIdleBackground: shouldPaintIdleBackground,
          ),
          child: buildContent(scale),
        );
    if (item.mediaItem case final media?
        when item.buildSelectionActions != null) {
      return TvSelectableItem(
        item: media,
        selectionKey: item.selectionKey,
        buildActions: (items) => [
          ...item.buildSelectionActions!(items),
          ...?buildAdditionalSelectionActions?.call(items),
        ],
        onOpen: open,
        indicatorAlignment: isListRow || buildRow != null
            ? Alignment.centerRight
            : Alignment.topRight,
        builder: (scale, isSelected, _, onPressed) =>
            buildButton(scale, isSelected, onPressed),
      );
    }
    return buildButton(1, false, open);
  }
}

ButtonStyle tvButtonStyle(
  BuildContext context, {
  bool isSelected = false,
  bool hasIdleBackground = true,
}) {
  final colors = context.mashinColors;
  return ButtonStyle(
    alignment: Alignment.centerLeft,
    minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
    padding: const WidgetStatePropertyAll(EdgeInsets.all(_tvCardPadding)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? colors.textPrimary
          : isSelected
          ? colors.selection
          : hasIdleBackground
          ? colors.bgSecondary
          : Colors.transparent,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? colors.bgPrimary
          : isSelected
          ? colors.onSelection
          : colors.textPrimary,
    ),
  );
}
