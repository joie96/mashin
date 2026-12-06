import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import 'media_image.dart';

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
    this.artwork,
    this.artistBackdrop,
    this.onOpen,
    this.isCircular = false,
  });

  final String title;
  final String? subtitle;
  final Widget? artwork;
  final TvArtistBackdrop? artistBackdrop;
  final VoidCallback? onOpen;
  final bool isCircular;
}

class TvPage extends StatefulWidget {
  const TvPage({
    super.key,
    required this.title,
    required this.sections,
    this.openingShelf,
    this.status,
    this.isContentReadOnly = false,
  });

  final String title;
  final String? status;
  final List<Widget> sections;
  final ({Widget section, TvMediaTile firstTile})? openingShelf;
  final bool isContentReadOnly;

  @override
  State<TvPage> createState() => _TvPageState();
}

class _TvPageState extends State<TvPage> {
  final _scroll = ScrollController();
  final _pageFocus = FocusNode(debugLabel: 'TV page');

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
    _pageFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _moveVertically(FocusNode page, KeyEvent event) {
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
      tiles.sort(
        (first, second) => (first.rect.center.dx - column).abs().compareTo(
          (second.rect.center.dx - column).abs(),
        ),
      );
    }
    final tile = tiles.first;
    tile.requestFocus();
    _revealShelfTile(tile.context!, movingLeft: false);
  }

  void _centerSection(BuildContext context) {
    final section = context.findRenderObject();
    if (!_scroll.hasClients || section == null || !section.attached) return;
    _scroll.position.ensureVisible(
      section,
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
  Widget build(BuildContext context) => Focus(
    focusNode: _pageFocus,
    skipTraversal: !widget.isContentReadOnly,
    onKeyEvent: _moveVertically,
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
                                      stops: const [imageLeft, imageLeft + 0.06],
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
  if (position == null || tile == null) return;
  position.ensureVisible(
    tile,
    alignmentPolicy: movingLeft
        ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
        : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
  );
}

class TvMediaSection extends StatelessWidget {
  const TvMediaSection({
    super.key,
    this.title,
    required this.children,
    this.emptyText = 'Keine Einträge verfügbar',
  }) : tileWidth = null,
       shelfHeight = null,
       itemCount = null,
       itemBuilder = null;

  const TvMediaSection.builder({
    super.key,
    required this.title,
    required this.tileWidth,
    required this.shelfHeight,
    required this.itemCount,
    required this.itemBuilder,
    this.emptyText = 'Keine Einträge verfügbar',
  }) : children = const [];

  final String? title;
  final List<Widget> children;
  final String emptyText;
  final double? tileWidth;
  final double? shelfHeight;
  final int? itemCount;
  final IndexedWidgetBuilder? itemBuilder;

  KeyEventResult _moveAlongShelf(FocusNode shelf, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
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
    final target = index + direction;
    if (target >= 0 && target < tiles.length) {
      final tile = tiles[target];
      tile.requestFocus();
      _revealShelfTile(tile.context!, movingLeft: direction < 0);
    } else if (target < 0 && event is KeyDownEvent) {
      final tileContext = tiles[index].context!;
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
                : SizedBox(
                    height: shelfHeight,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      primary: false,
                      scrollCacheExtent: ScrollCacheExtent.pixels(
                        (tileWidth! + 12) * 2,
                      ),
                      itemExtent: tileWidth! + 12,
                      itemCount: itemCount,
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: SizedBox(
                            width: tileWidth,
                            child: itemBuilder!(context, index),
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

class TvMediaCard extends StatelessWidget {
  const TvMediaCard({
    super.key,
    required this.item,
    this.artworkSize = 64,
    this.isHorizontal = false,
    this.fallbackIcon = Icons.album_outlined,
  });

  final TvMediaTile item;
  final double artworkSize;
  final bool isHorizontal;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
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
    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (item.subtitle case final subtitle?)
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
    final content = isHorizontal
        ? Row(
            spacing: 12,
            children: [
              artwork,
              Expanded(child: labels),
            ],
          )
        : Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [artwork, labels],
          );
    if (item.onOpen == null) {
      return Focus(
        onFocusChange: notifyFocus,
        child: Builder(
          builder: (context) {
            final hasFocus = Focus.of(context).hasFocus;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: hasFocus ? colors.textPrimary : colors.bgSecondary,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: hasFocus ? colors.bgPrimary : colors.textPrimary,
                  ),
                  child: content,
                ),
              ),
            );
          },
        ),
      );
    }
    return FilledButton(
      onPressed: item.onOpen,
      onFocusChange: notifyFocus,
      style: tvButtonStyle(context),
      child: content,
    );
  }
}

ButtonStyle tvButtonStyle(BuildContext context, {bool isSelected = false}) {
  final colors = context.mashinColors;
  return ButtonStyle(
    alignment: Alignment.centerLeft,
    minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
    padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? colors.textPrimary
          : isSelected
          ? colors.selection
          : colors.bgSecondary,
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
