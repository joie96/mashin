import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_models.dart';
import 'media_image.dart';

/// Media thumbnails resolve model sources only when their scroll view can
/// display them. Already mounted covers stay visible during subsequent flings.
class MediaArtwork extends StatefulWidget {
  const MediaArtwork({
    super.key,
    this.item,
    this.queueItem,
    required this.fallbackIcon,
    this.imageSize = 80,
    this.size = 52,
    this.radius = 8,
    this.fallbackIconSize,
    this.cacheWidth,
  }) : assert(item == null || queueItem == null);

  final MediaItem? item;
  final QueueItem? queueItem;
  final IconData? fallbackIcon;
  final int imageSize;
  final double size;
  final double radius;
  final double? fallbackIconSize;
  final int? cacheWidth;

  @override
  State<MediaArtwork> createState() => _MediaArtworkState();
}

class _MediaArtworkState extends State<MediaArtwork> {
  ScrollPosition? _waitingPosition;
  String? _source;
  ImageRequest? _embeddedCover;
  bool _hasResolvedSource = false;

  // Source identity includes the loader session as well as the model and size.
  @override
  void initState() {
    super.initState();
    MediaImage.sourceConfigurationChanges.addListener(_onConfigurationChanged);
  }

  @override
  void didUpdateWidget(covariant MediaArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.item, oldWidget.item) ||
        !identical(widget.queueItem, oldWidget.queueItem) ||
        widget.imageSize != oldWidget.imageSize) {
      _resetSource();
    }
  }

  @override
  void dispose() {
    MediaImage.sourceConfigurationChanges.removeListener(
      _onConfigurationChanged,
    );
    _waitForScrollEnd(null);
    super.dispose();
  }

  // Scroll and loader changes resume only thumbnails still in the tree.
  void _onConfigurationChanged() => setState(_resetSource);

  void _resetSource() {
    _hasResolvedSource = false;
    _source = null;
    _embeddedCover = null;
  }

  void _waitForScrollEnd(ScrollPosition? position) {
    if (identical(position, _waitingPosition)) return;
    _waitingPosition?.isScrollingNotifier.removeListener(_onScrollingChanged);
    _waitingPosition = position;
    position?.isScrollingNotifier.addListener(_onScrollingChanged);
  }

  void _onScrollingChanged() {
    if (_waitingPosition?.isScrollingNotifier.value == false) {
      setState(() {});
    }
  }

  // A horizontal shelf can also be moving with its enclosing vertical page.
  void _resolveSource(BuildContext context) {
    for (final axis in Axis.values) {
      final position = Scrollable.maybeOf(context, axis: axis)?.position;
      if (position != null &&
          position.isScrollingNotifier.value &&
          position.recommendDeferredLoading(context)) {
        _waitForScrollEnd(position);
        return;
      }
    }
    _waitForScrollEnd(null);
    final item = widget.item;
    if (item is Playlist) {
      _embeddedCover = MediaImage.embeddedPlaylistCover(
        item,
        size: widget.imageSize,
      );
    }
    if (_embeddedCover == null) {
      _source =
          (widget.queueItem?.imageUriForSize(widget.imageSize) ??
                  item?.imageUriForSize(widget.imageSize))
              ?.trim();
    }
    _hasResolvedSource = true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasResolvedSource) _resolveSource(context);
    final colors = context.mashinColors;
    final source = _source ?? '';
    final fallback = Icon(
      widget.fallbackIcon,
      color: colors.textSecondary,
      size: widget.fallbackIconSize ?? widget.size * 0.5,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      clipBehavior: widget.radius == 0 ? Clip.none : Clip.antiAlias,
      child: SizedBox.square(
        dimension: widget.size,
        child: ColoredBox(
          color: colors.bgTertiary,
          child: switch (_embeddedCover) {
            final request? => MediaImage.embedded(
              request: request,
              fit: BoxFit.cover,
              cacheWidth: widget.cacheWidth,
              fallback: fallback,
            ),
            null when source.isEmpty => fallback,
            null => MediaImage(
              source: source,
              fit: BoxFit.cover,
              cacheWidth: widget.cacheWidth,
              fallback: fallback,
            ),
          },
        ),
      ),
    );
  }
}
