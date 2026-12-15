import 'dart:collection' show ListBase;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_events.dart';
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

/// Each shelf owns a stable media order and prepares tiles on viewport demand.
class TvShelfTiles extends ListBase<TvMediaTile> {
  TvShelfTiles(Iterable<MediaItem> items, this._buildTile)
    : _items = List<MediaItem>.unmodifiable(items);

  final List<MediaItem> _items;
  final TvMediaTile Function(MediaItem) _buildTile;
  final _tiles = <int, TvMediaTile>{};

  @override
  int get length => _items.length;

  @override
  TvMediaTile operator [](int index) =>
      _tiles[index] ??= _buildTile(_items[index]);

  @override
  set length(int value) => throw UnsupportedError('Read-only TV shelf');

  @override
  void operator []=(int index, TvMediaTile value) =>
      throw UnsupportedError('Read-only TV shelf');
}

VoidCallback? openTvTrackContainer(List<TvMediaTile> tiles, int index) {
  final tracks = tiles is TvShelfTiles
      ? playbackOrderFrom(tiles._items, index).whereType<Track>()
      : playbackOrderFrom(tiles, index)
            .map((tile) => tile.mediaItem)
            .whereType<Track>();
  return tiles[index].openFromTrackContainer(tracks);
}

class TvPage extends StatefulWidget {
  const TvPage({
    super.key,
    required this.title,
    required this.sections,
    this.pageHeader,
    this.loadStatus,
    this.openingShelf,
    this.preloadShelves = false,
    this.status,
    this.isContentReadOnly = false,
    this.autofocus = false,
  });

  final String title;
  final String? status;
  final List<Widget> sections;
  final Widget? pageHeader;
  final Widget? loadStatus;
  final bool preloadShelves;
  final ({Widget section, TvMediaTile firstTile})? openingShelf;
  final bool isContentReadOnly;
  final bool autofocus;

  static bool focusFromStart(FocusScopeNode scope) {
    final page = scope.descendants.whereType<_TvPageFocusNode>().firstOrNull;
    if (page == null) return false;
    page.focusFromStart();
    return true;
  }

  @override
  State<TvPage> createState() => _TvPageState();
}

abstract class TvSliverSection extends StatefulWidget {
  const TvSliverSection({super.key});
}

class _TvPageFocusNode extends FocusNode {
  _TvPageFocusNode(this.focusFromStart) : super(debugLabel: 'TV page');

  final VoidCallback focusFromStart;
}

class _TvPageState extends State<TvPage> {
  final _scroll = ScrollController();
  late final _pageFocus = _TvPageFocusNode(_focusFromStart);
  final _selection = TvSelectionController();
  final _sectionKeys = <Object, GlobalKey>{};
  final _lastTileOffsets = <Object, Offset>{};
  final _sectionStorage = PageStorageBucket();
  late Map<Object, int> _sectionIndices = _indexSections();
  Object? _focusedSection;
  int? _pendingDirection;
  int _focusRequest = 0;

  @override
  void didUpdateWidget(TvPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final indices = _indexSections();
    if (indices.length != _sectionIndices.length ||
        indices.entries.any(
          (entry) => _sectionIndices[entry.key] != entry.value,
        )) {
      _cancelPendingFocus();
      _sectionKeys.removeWhere((id, _) => !indices.containsKey(id));
      _lastTileOffsets.removeWhere((id, _) => !indices.containsKey(id));
    }
    _sectionIndices = indices;
    if (oldWidget.isContentReadOnly &&
        !widget.isContentReadOnly &&
        _pageFocus.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageFocus.hasPrimaryFocus) {
          _focusAdjacentSection(1);
        }
      });
    }
  }

  void _cancelPendingFocus() {
    _focusRequest++;
    _pendingDirection = null;
  }

  void _focusFromStart() {
    _cancelPendingFocus();
    _pageFocus.requestFocus();
    if (widget.isContentReadOnly || !_scroll.hasClients) return;
    final request = _focusRequest;
    final position = _scroll.position;
    if (position.pixels != position.minScrollExtent) {
      position.jumpTo(position.minScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && request == _focusRequest && _pageFocus.hasFocus) {
          _focusSectionFrom(0, 1, null, request, fromStart: true);
        }
      });
    } else {
      _focusSectionFrom(0, 1, null, request, fromStart: true);
    }
  }

  // The opening section has a reserved slot; keyed shelves keep their identity after reordering.
  Object _sectionId(int index) {
    if (index == 0) return 0;
    final section = widget.sections[index - 1];
    final id = section.key ?? index;
    return section is TvSliverSection ? (TvSliverSection, id) : id;
  }

  Map<Object, int> _indexSections() => {
    for (var index = 0; index <= widget.sections.length; index++)
      _sectionId(index): index,
  };

  BuildContext? _sectionContext(int index) =>
      index < 0 || index > widget.sections.length
      ? null
      : _sectionKeys[_sectionId(index)]?.currentContext;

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
      _focusAdjacentSection(direction);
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

  void _focusAdjacentSection(int direction) {
    if (_pendingDirection == direction) return;
    _pendingDirection = null;
    final request = ++_focusRequest;
    final current = _sectionIndices[_focusedSection];
    final focused = FocusManager.instance.primaryFocus;
    final column = current == null ? null : focused?.rect.center.dx;
    if (current != null && focused != null) {
      final context = _sectionContext(current);
      if (context != null) {
        final section = Focus.of(context);
        _lastTileOffsets[_sectionId(current)] =
            focused.rect.center - section.rect.topLeft;
      }
    }
    final count = widget.sections.length + 1;
    final start = current == null
        ? (direction > 0 ? 0 : count - 1)
        : current + direction;
    _focusSectionFrom(start, direction, column, request);
  }

  void _focusSectionFrom(
    int start,
    int direction,
    double? column,
    int request, {
    bool hasMovedViewport = false,
    bool fromStart = false,
  }) {
    final count = widget.sections.length + 1;
    for (var index = start; index >= 0 && index < count; index += direction) {
      if (index == 0 &&
          widget.openingShelf == null &&
          widget.pageHeader == null) {
        continue;
      }
      final context = _sectionContext(index);
      if (context == null) {
        _mountSection(
          index,
          direction,
          column,
          request,
          hasMovedViewport,
          fromStart,
        );
        return;
      }
      final section = Focus.of(context);
        final isSliver =
          index > 0 && widget.sections[index - 1] is TvSliverSection;
      final savedOffset = fromStart ? null : _lastTileOffsets[_sectionId(index)];
      final savedCenter = savedOffset == null
          ? null
          : section.rect.topLeft + savedOffset;
      final targetColumn = savedCenter?.dx ?? column;
      FocusNode? target;
      for (final tile in section.traversalDescendants) {
        final previous = target;
        if (previous == null) {
          target = tile;
        } else if (isSliver) {
          if (direction * tile.rect.top.compareTo(previous.rect.top) < 0) {
            target = tile;
          }
        } else if (fromStart) {
          final position = tile.rect;
          final previousPosition = previous.rect;
          if (position.left < previousPosition.left ||
                (position.left == previousPosition.left &&
                  position.top < previousPosition.top)) {
            target = tile;
          }
        } else if (targetColumn != null) {
          final distance = (tile.rect.center.dx - targetColumn).abs().compareTo(
            (previous.rect.center.dx - targetColumn).abs(),
          );
          final rowOrder = savedCenter == null
              ? direction * tile.rect.top.compareTo(previous.rect.top)
              : (tile.rect.center.dy - savedCenter.dy).abs().compareTo(
                  (previous.rect.center.dy - savedCenter.dy).abs(),
                );
            if (distance < 0 || (distance == 0 && rowOrder < 0)) {
            target = tile;
          }
        }
      }
      if (target == null && isSliver && !hasMovedViewport) {
        final render = context.findRenderObject()!;
        _scroll.position.ensureVisible(
          render,
          alignment: direction > 0 ? 0 : 1,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && request == _focusRequest && _pageFocus.hasFocus) {
            _focusSectionFrom(
              index,
              direction,
              column,
              request,
              hasMovedViewport: true,
              fromStart: fromStart,
            );
          }
        });
        return;
      }
      if (target == null) continue;
      if (fromStart) {
        final horizontal = Scrollable.maybeOf(
          target.context!,
          axis: Axis.horizontal,
        )?.position;
        if (horizontal != null &&
            horizontal.pixels != horizontal.minScrollExtent) {
          horizontal.jumpTo(horizontal.minScrollExtent);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && request == _focusRequest && _pageFocus.hasFocus) {
              _focusSectionFrom(
                index,
                direction,
                null,
                request,
                fromStart: true,
              );
            }
          });
          return;
        }
      }
      target.requestFocus();
      _revealShelfTile(target.context!, movingLeft: false);
      return;
    }
    if (hasMovedViewport) _restoreFocusedSectionPosition();
  }

  // Move only as far as needed to let the sliver build the next candidate.
  void _mountSection(
    int index,
    int direction,
    double? column,
    int request,
    bool hasMovedViewport,
    bool fromStart,
  ) {
    final position = _scroll.position;
    final adjacent = _sectionContext(index - direction)?.findRenderObject();
    final viewport = adjacent == null
        ? null
        : RenderAbstractViewport.maybeOf(adjacent);
    final offset = adjacent != null && viewport != null
        ? viewport.getOffsetToReveal(adjacent, direction > 0 ? 0 : 1).offset
        : position.pixels + direction * position.viewportDimension / 2;
    var target = offset.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels) * direction <= 0.5) {
      target = (position.pixels + direction * position.viewportDimension / 2)
          .clamp(position.minScrollExtent, position.maxScrollExtent);
    }
    if (target == position.pixels) {
      if (hasMovedViewport) _restoreFocusedSectionPosition();
      return;
    }
    _pendingDirection = direction;
    position.jumpTo(target.toDouble());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _focusRequest) return;
      _pendingDirection = null;
      if (_pageFocus.hasFocus && _scroll.hasClients) {
        _focusSectionFrom(
          index,
          direction,
          column,
          request,
          hasMovedViewport: true,
          fromStart: fromStart,
        );
      }
    });
  }

  void _restoreFocusedSectionPosition() {
    final context = _sectionKeys[_focusedSection]?.currentContext;
    if (context != null) _centerSection(context);
  }

  void _centerSection(BuildContext context) {
    final section = context.findRenderObject();
    if (!_scroll.hasClients || section == null || !section.attached) return;
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findRenderObject();
    final target =
        (section is! RenderBox ||
          section.size.height > _scroll.position.viewportDimension) &&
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

  Widget _buildSection(int index, Widget section) {
    final id = _sectionId(index);
    return _TvSectionFocus(
      keepFocused: section is! TvSliverSection,
      includeSemantics: section is! TvSliverSection,
      onFocusChange: (isFocused) {
        if (isFocused) {
          _focusedSection = id;
          final context = _sectionKeys[id]?.currentContext;
          if (context != null) _centerSection(context);
        } else if (_focusedSection == id) {
          _focusedSection = null;
        }
      },
      child: Builder(
        key: _sectionKeys.putIfAbsent(id, GlobalKey.new),
        builder: (_) => section,
      ),
    );
  }

  Widget _buildHeading(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(widget.title, style: Theme.of(context).textTheme.headlineLarge),
          ),
          if (widget.loadStatus case final indicator?)
            Padding(padding: const EdgeInsets.only(right: 24), child: indicator),
        ],
      ),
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
    onFocusChange: (hasFocus) {
      if (!hasFocus) _cancelPendingFocus();
    },
    onKeyEvent: _handleDirection,
    child: LayoutBuilder(
      builder: (context, constraints) => PageStorage(
        bucket: _sectionStorage,
        child: CustomScrollView(
          key: const ValueKey('tv-page-scroll'),
          controller: _scroll,
            scrollCacheExtent: widget.preloadShelves
              ? const ScrollCacheExtent.viewport(0.75)
              : null,
          slivers: _buildSlivers(constraints.maxHeight),
        ),
      ),
    ),
  );

  // Keep box groups lazy without nesting a second vertical viewport for tables.
  List<Widget> _buildSlivers(double viewportHeight) {
    final slivers = <Widget>[];
    var start = 0;
    for (final (offset, section) in widget.sections.indexed) {
      if (section is! TvSliverSection) continue;
      final index = offset + 1;
      if (start < index) slivers.add(_buildBoxSections(start, index, viewportHeight));
      slivers.add(
        SliverPadding(
          key: ValueKey(_sectionId(index)),
          padding: const EdgeInsets.only(top: 24, left: 16),
          sliver: _buildSection(index, section),
        ),
      );
      start = index + 1;
    }
    slivers.add(_buildBoxSections(start, widget.sections.length + 2, viewportHeight));
    return slivers;
  }

  Widget _buildBoxSections(int start, int end, double viewportHeight) =>
      SliverList.builder(
        itemCount: end - start,
        findChildIndexCallback: (key) {
          final index = key is PageStorageKey<Object>
              ? _sectionIndices[key.value]
              : null;
          return index != null && index >= start && index < end
              ? index - start
              : null;
        },
        itemBuilder: (context, offset) {
          final index = start + offset;
          if (index == 0) return _buildPageStart(context, viewportHeight);
          if (index > widget.sections.length) {
            return SizedBox(
              height: widget.isContentReadOnly ? 0 : viewportHeight / 2,
            );
          }
          return Padding(
            key: PageStorageKey<Object>(_sectionId(index)),
            padding: const EdgeInsets.only(top: 24),
            child: _buildSection(index, widget.sections[index - 1]),
          );
        },
      );

  Widget _buildPageStart(BuildContext context, double viewportHeight) {
    if (widget.openingShelf case final opening?) {
      return _TvOpeningShelf(
        key: PageStorageKey(opening.firstTile.title),
        viewportHeight: viewportHeight,
        firstTile: opening.firstTile,
        heading: _buildHeading(context),
        child: _buildSection(0, opening.section),
      );
    }
    if (widget.pageHeader case final header?) {
      return Stack(
        children: [
          _buildSection(0, header),
          if (widget.loadStatus case final indicator?)
            Positioned(top: 16, right: 24, child: indicator),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: _buildHeading(context),
    );
  }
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

class _TvSectionFocus extends StatefulWidget {
  const _TvSectionFocus({
    required this.child,
    required this.onFocusChange,
    required this.keepFocused,
    required this.includeSemantics,
  });

  final Widget child;
  final ValueChanged<bool> onFocusChange;
  final bool keepFocused;
  final bool includeSemantics;

  @override
  State<_TvSectionFocus> createState() => _TvSectionFocusState();
}

class _TvSectionFocusState extends State<_TvSectionFocus>
    with AutomaticKeepAliveClientMixin {
  bool _hasFocus = false;

  @override
  bool get wantKeepAlive => widget.keepFocused && _hasFocus;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Focus(
      canRequestFocus: false,
      includeSemantics: widget.includeSemantics,
      onFocusChange: (hasFocus) {
        _hasFocus = hasFocus;
        updateKeepAlive();
        widget.onFocusChange(hasFocus);
      },
      child: widget.child,
    );
  }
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

class TvPlaybackScope extends InheritedWidget {
  const TvPlaybackScope({
    super.key,
    required this.coreEvents,
    required super.child,
  });

  final MashinCoreBridgeEvents coreEvents;

  static MashinCoreBridgeEvents? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TvPlaybackScope>()?.coreEvents;

  @override
  bool updateShouldNotify(TvPlaybackScope oldWidget) =>
      coreEvents != oldWidget.coreEvents;
}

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
    this.isCurrentQueueItem,
    this.fallbackIcon = Icons.album_outlined,
    this.isListRow = false,
    this.buildRow,
    this.onOpen,
    this.buildAdditionalSelectionActions,
    this.focusNode,
  });

  final TvMediaTile item;
  final double artworkSize;
  final bool isHorizontal;
  final int maxDetailLines;
  final bool showsProviderOnArtwork;
  final double? leadingAccentWidth;
  final bool hasIdleBackground;
  final bool? isCurrentQueueItem;
  final IconData fallbackIcon;
  final bool isListRow;
  final Widget Function(Widget cover, Color? titleColor)? buildRow;
  final VoidCallback? onOpen;
  final TvSelectionActions? buildAdditionalSelectionActions;
  final FocusNode? focusNode;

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
    final media = item.mediaItem;
    if (isCurrentQueueItem case final isCurrent?) {
      return _buildCard(context, isCurrent);
    }
    if (media is! Track) return _buildCard(context, false);
    return PlaybackAwareBuilder(
      coreEvents: TvPlaybackScope.maybeOf(context),
      item: media,
      builder: _buildCard,
    );
  }

  Widget _buildCard(BuildContext context, bool isCurrent) {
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
    Widget buildLabels(Color? titleColor) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        buildTitle(color: titleColor),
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
    Widget buildContent(double scale) => Builder(builder: (context) {
      final titleColor = !isCurrent
          ? null
          : Focus.of(context).hasFocus
          ? _focusedTitleColor(colors.accent, colors.textPrimary)
          : colors.accent;
      final scaledCover = Transform.scale(scale: scale, child: cover);
      if (buildRow case final builder?) return builder(scaledCover, titleColor);
      final labels = buildLabels(titleColor);
      final trailingLabels = providerIcon == null || hasProviderOverlay
          ? labels
          : Row(
              spacing: 8,
              children: [Expanded(child: labels), providerIcon],
            );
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
    });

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
          focusNode: focusNode,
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
