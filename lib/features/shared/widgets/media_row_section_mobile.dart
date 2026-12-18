import 'media_item_provider_icon.dart';
import 'media_provider_icon.dart';
import 'media_playback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'dart:async';
import 'dart:math' as math;

import '../../../app/theme/app_theme.dart';
import '../../core/core_bridge.dart';
import '../../core/core_models.dart';
import '../../core/core_events.dart';
import '../selection/mobile_section_selection.dart';
import 'media_artwork.dart';
import 'mobile_section_header.dart';

class MediaRowSectionMobile<T> extends StatefulWidget {
  final String title;
  final bool isLoading;
  final List<T> items;
  final String emptyText;
  final double itemWidth;
  final double coverSize;
  final double itemSpacing;
  final int skeletonCount;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents? coreEvents;
  final bool startsTrackRadio;
  final ValueChanged<T>? onItemTap;
  final ValueChanged<List<T>>? onSelectionMenuTap;
  final bool showAlbumArtist;
  final bool showPlaylistDetails;

  const MediaRowSectionMobile({
    super.key,
    required this.title,
    required this.isLoading,
    required this.items,
    required this.emptyText,
    this.itemWidth = 146,
    this.coverSize = 146,
    this.itemSpacing = 8,
    this.skeletonCount = 6,
    required this.coreBridge,
    this.coreEvents,
    this.startsTrackRadio = false,
    this.onItemTap,
    this.onSelectionMenuTap,
    this.showAlbumArtist = true,
    this.showPlaylistDetails = true,
  });

  bool get shouldShowLoadingPlaceholder => isLoading && items.isEmpty;

  @override
  State<MediaRowSectionMobile<T>> createState() =>
      _MediaRowSectionMobileState<T>();
}

class _MediaRowSectionMobileState<T> extends State<MediaRowSectionMobile<T>>
    with AutomaticKeepAliveClientMixin {
  final _selectionController = MobileSectionSelectionState<T>();

  String get title => widget.title;
  bool get shouldShowLoadingPlaceholder => widget.shouldShowLoadingPlaceholder;
  List<T> get items => widget.items;
  String get emptyText => widget.emptyText;
  double get itemWidth => widget.itemWidth;
  double get coverSize => widget.coverSize;
  double get itemSpacing => widget.itemSpacing;
  int get skeletonCount => widget.skeletonCount;
  MashinCoreBridgeEvents? get coreEvents => widget.coreEvents;
  ValueChanged<T>? get onItemTap => widget.onItemTap;
  bool get showAlbumArtist => widget.showAlbumArtist;
  bool get showPlaylistDetails => widget.showPlaylistDetails;

  // Moving a selected shelf offscreen must not close its active menu.
  @override
  bool get wantKeepAlive => _selectionController.isSelectionModeActive;

  @override
  void initState() {
    super.initState();
    _updateSelectionItems();
    _selectionController.addListener(updateKeepAlive);
  }

  @override
  void didUpdateWidget(covariant MediaRowSectionMobile<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateSelectionItems();
    updateKeepAlive();
  }

  @override
  void dispose() {
    _selectionController
      ..removeListener(updateKeepAlive)
      ..dispose();
    super.dispose();
  }

  void _updateSelectionItems() {
    _selectionController.updateItems(
      widget.items,
      onSelectionMenuTap: widget.onSelectionMenuTap,
    );
  }

  // Section and item playback commands.
  bool get _isTrackSection => T == Track;

  void _onPlayAllTap() {
    final playItems = playableItemsFrom<MediaItem>(
      widget.items,
      shouldStopAfterFirst: !_isTrackSection || widget.startsTrackRadio,
    );
    if (playItems.isEmpty) {
      return;
    }

    unawaited(() async {
      try {
        if (widget.startsTrackRadio && _isTrackSection) {
          await widget.coreBridge.startRadio(playItems);
        } else {
          await widget.coreBridge.queuePlayMedia(playItems);
        }
      } catch (_) {
        // Ignore failures to keep header interactions responsive.
      }
    }());
  }

  void _onShuffleAllTap() {
    final playItems = playableItemsFrom<MediaItem>(widget.items);
    if (playItems.isEmpty) {
      return;
    }

    unawaited(() async {
      try {
        if (_isTrackSection) {
          await widget.coreBridge.queuePlayMedia(playItems, shuffle: true);
          return;
        }

        final MediaItem item =
            playItems[math.Random().nextInt(playItems.length)];
        await widget.coreBridge.queuePlayMedia(<MediaItem>[item]);
      } catch (_) {
        // Ignore failures to keep header interactions responsive.
      }
    }());
  }

  void _onPlayTap(int index) {
    if (index < 0 || index >= items.length) {
      return;
    }

    final MediaItem? item = mediaItemForPlayback(items[index]);
    if (item == null || !canStartPlayback(item)) {
      return;
    }

    unawaited(() async {
      try {
        if (widget.startsTrackRadio && item is Track) {
          await widget.coreBridge.startRadio(<MediaItem>[item]);
        } else {
          await widget.coreBridge.queuePlayMedia(
            item is Track
                ? playableItemsFrom<MediaItem>(widget.items, startIndex: index)
                : <MediaItem>[item],
          );
        }
      } catch (_) {
        // Ignore failures to keep row interactions responsive.
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.mashinColors;
    final bool hasTitle = title.trim().isNotEmpty;
    final bool hasPlayableContent =
        hasTitle &&
        !shouldShowLoadingPlaceholder &&
        items.any(canStartPlayback);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (hasTitle)
          MobileSectionHeader(
            title: title,
            itemCount: hasPlayableContent ? items.length : null,
            showPlaybackActions: coreEvents != null,
            onPlayTap: hasPlayableContent ? _onPlayAllTap : null,
            onShuffleTap: hasPlayableContent ? _onShuffleAllTap : null,
            shuffleTooltip: 'Zufällig',
          ),
        if (hasTitle) const SizedBox(height: 10),
        if (!shouldShowLoadingPlaceholder && items.isEmpty)
          Text(emptyText, style: TextStyle(color: colors.textSecondary))
        else
          SizedBox(
            height: _sectionHeight(context),
            child: _buildHorizontalRows(),
          ),
      ],
    );
  }

  // Each label occupies one line. Measure the active text styles once per
  // section so offscreen titles never have to be shaped for viewport layout.
  double _sectionHeight(BuildContext context) {
    final hasSecondary =
        T != Artist &&
        (T != Album || showAlbumArtist) &&
        (T != Playlist || showPlaylistDetails);
    final hasTertiary = T != Artist && T != Track && T != Playlist;
    if (shouldShowLoadingPlaceholder) {
      return coverSize +
          8 +
          10 +
          (hasSecondary ? 16 : 0) +
          (hasTertiary ? 16 : 0);
    }

    final defaults = DefaultTextStyle.of(context).style;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double lineHeight(TextStyle? style) {
      painter.text = TextSpan(style: defaults.merge(style));
      return painter.preferredLineHeight;
    }

    try {
      final title = Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.normal);
      return coverSize +
          8 +
          lineHeight(title) +
          (hasSecondary ? 2 + lineHeight(const TextStyle(fontSize: 12)) : 0) +
          (hasTertiary ? 2 + lineHeight(const TextStyle(fontSize: 11)) : 0);
    } finally {
      painter.dispose();
    }
  }

  Widget _buildHorizontalRows() {
    final int itemCount = shouldShowLoadingPlaceholder
        ? skeletonCount
        : _visibleItemCount;

    return ListView.builder(
      primary: false,
      scrollDirection: Axis.horizontal,
      itemCount: itemCount,
      itemExtent: itemWidth + itemSpacing,
      scrollCacheExtent: ScrollCacheExtent.pixels(0),
      addAutomaticKeepAlives: false,
      addRepaintBoundaries: true,
      addSemanticIndexes: false,
      itemBuilder: (BuildContext context, int index) {
        final bool isLastItem = index == itemCount - 1;
        final Widget item = shouldShowLoadingPlaceholder
            ? _buildMobileTypedRowSkeleton()
            : MobileSelectableSectionItem.forIndex(
                selection: _selectionController,
                index: index,
                onTap: widget.startsTrackRadio && items[index] is Track
                    ? () => _onPlayTap(index)
                    : _itemTapCallback(items[index]),
                child: _buildMobileTypedRow(
                  item: items[index],
                  index: index,
                  onItemTap: null,
                ),
              );

        return Padding(
          padding: EdgeInsets.only(right: isLastItem ? 0 : itemSpacing),
          child: item,
        );
      },
    );
  }

  Widget _buildMobileTypedRow({
    required T item,
    required int index,
    required VoidCallback? onItemTap,
  }) {
    if (item is Album) {
      return _buildMobileMediaRowAlbum(
        item: item,
        itemWidth: itemWidth,
        coverSize: coverSize,
        showArtist: showAlbumArtist,
        onPlayTap: () => _onPlayTap(index),
        onItemTap: onItemTap,
      );
    }
    if (item is Playlist) {
      return _buildMobileMediaRowPlaylist(
        item: item,
        itemWidth: itemWidth,
        coverSize: coverSize,
        onPlayTap: () => _onPlayTap(index),
        onItemTap: onItemTap,
        showDetails: showPlaylistDetails,
      );
    }
    if (item is Artist) {
      return _buildMobileMediaRowArtist(
        item: item,
        itemWidth: itemWidth,
        coverSize: coverSize,
        onPlayTap: () => _onPlayTap(index),
        onItemTap: onItemTap,
      );
    }
    if (item is Track) {
      return Opacity(
        opacity: item.canPlay ? 1 : 0.35,
        child: _buildMobileMediaRowTrack(
          item: item,
          itemWidth: itemWidth,
          coverSize: coverSize,
          onPlayTap: item.canPlay ? () => _onPlayTap(index) : null,
          onItemTap: onItemTap,
          coreEvents: coreEvents,
        ),
      );
    }
    return _buildMobileMediaRowUnknown(
      itemWidth: itemWidth,
      coverSize: coverSize,
      onPlayTap: () => _onPlayTap(index),
      onItemTap: onItemTap,
    );
  }

  Widget _buildMobileTypedRowSkeleton() {
    if (T == Album) {
      return _buildMobileMediaRowAlbumSkeleton(
        itemWidth: itemWidth,
        coverSize: coverSize,
        showArtist: showAlbumArtist,
      );
    }
    if (T == Playlist) {
      return _buildMobileMediaRowPlaylistSkeleton(
        itemWidth: itemWidth,
        coverSize: coverSize,
        showDetails: showPlaylistDetails,
      );
    }
    if (T == Artist) {
      return _buildMobileMediaRowArtistSkeleton(
        itemWidth: itemWidth,
        coverSize: coverSize,
      );
    }
    if (T == Track) {
      return _buildMobileMediaRowTrackSkeleton(
        itemWidth: itemWidth,
        coverSize: coverSize,
      );
    }
    return _buildMobileMediaRowUnknownSkeleton(
      itemWidth: itemWidth,
      coverSize: coverSize,
    );
  }

  VoidCallback? _itemTapCallback(T item) {
    if (item is Track && !item.canPlay) {
      return null;
    }
    final ValueChanged<T>? onTap = onItemTap;
    return onTap == null ? null : () => onTap(item);
  }

  int get _visibleItemCount => items.length;
}

// Typed mobile row builders
Widget _buildMobileMediaRowAlbum({
  required Album item,
  required double itemWidth,
  required double coverSize,
  required bool showArtist,
  required VoidCallback? onPlayTap,
  required VoidCallback? onItemTap,
}) {
  final _MobileRowText rowText = _mobileRowText(
    item,
    showAlbumArtist: showArtist,
  );
  return _buildMobileMediaRowItemBase(
    itemWidth: itemWidth,
    playbackItem: item,
    coverSize: coverSize,
    icon: Icons.album_outlined,
    title: rowText.title,
    secondaryText: rowText.secondary,
    tertiaryText: rowText.tertiary,
    providerLabel: _providerLabelFromId(item.provider),
    providerId: item.provider,
    onPlayTap: onPlayTap,
    onItemTap: onItemTap,
  );
}

Widget _buildMobileMediaRowPlaylist({
  required Playlist item,
  required double itemWidth,
  required double coverSize,
  required VoidCallback? onPlayTap,
  required VoidCallback? onItemTap,
  required bool showDetails,
}) {
  final _MobileRowText rowText = _mobileRowText(
    item,
    showPlaylistDetails: showDetails,
  );
  return _buildMobileMediaRowItemBase(
    itemWidth: itemWidth,
    playbackItem: item,
    coverSize: coverSize,
    icon: Icons.queue_music_outlined,
    title: rowText.title,
    secondaryText: rowText.secondary,
    tertiaryText: rowText.tertiary,
    providerLabel: _providerLabelFromId(item.provider),
    providerId: item.provider,
    onPlayTap: onPlayTap,
    onItemTap: onItemTap,
  );
}

Widget _buildMobileMediaRowArtist({
  required Artist item,
  required double itemWidth,
  required double coverSize,
  required VoidCallback? onPlayTap,
  required VoidCallback? onItemTap,
}) {
  final _MobileRowText rowText = _mobileRowText(item);
  return _buildMobileMediaRowItemBase(
    itemWidth: itemWidth,
    playbackItem: item,
    coverSize: coverSize,
    coverBorderRadius: coverSize / 2,
    icon: Icons.person_outlined,
    title: rowText.title,
    secondaryText: rowText.secondary,
    tertiaryText: rowText.tertiary,
    providerLabel: _providerLabelFromId(item.provider),
    providerId: item.provider,
    onPlayTap: onPlayTap,
    onItemTap: onItemTap,
  );
}

Widget _buildMobileMediaRowTrack({
  required Track item,
  required double itemWidth,
  required double coverSize,
  required VoidCallback? onPlayTap,
  required VoidCallback? onItemTap,
  MashinCoreBridgeEvents? coreEvents,
}) {
  final _MobileRowText rowText = _mobileRowText(item);
  return _buildMobileMediaRowItemBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.music_note_outlined,
    title: rowText.title,
    secondaryText: rowText.secondary,
    tertiaryText: rowText.tertiary,
    providerLabel: _providerLabelFromId(item.provider),
    providerId: item.provider,
    onPlayTap: onPlayTap,
    onItemTap: onItemTap,
    coreEvents: coreEvents,
    playbackItem: item,
  );
}

Widget _buildMobileMediaRowUnknown({
  required double itemWidth,
  required double coverSize,
  required VoidCallback? onPlayTap,
  required VoidCallback? onItemTap,
}) {
  final _MobileRowText rowText = _mobileRowText(null);
  return _buildMobileMediaRowItemBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.music_note_outlined,
    title: rowText.title,
    secondaryText: rowText.secondary,
    tertiaryText: rowText.tertiary,
    providerLabel: '-',
    providerId: null,
    onPlayTap: onPlayTap,
    onItemTap: onItemTap,
  );
}

Widget _buildMobileMediaRowItemBase({
  required double itemWidth,
  required double coverSize,
  required IconData icon,
  double? coverBorderRadius,
  required String title,
  required String? secondaryText,
  required String? tertiaryText,
  required String providerLabel,
  required String? providerId,
  required VoidCallback? onPlayTap,
  required VoidCallback? onItemTap,
  bool showPlayOverlay = true,
  MashinCoreBridgeEvents? coreEvents,
  MediaItem? playbackItem,
}) {
  return Builder(
    builder: (BuildContext context) {
      final colors = context.mashinColors;
      final bool hasSecondary =
          secondaryText != null && secondaryText.trim().isNotEmpty;
      final bool hasTertiary =
          tertiaryText != null && tertiaryText.trim().isNotEmpty;
      final double effectiveCoverRadius = coverBorderRadius ?? 8;
      final coverScale = MobileSectionSelectionScope.coverScaleOf(context);

      return GestureDetector(
        onTap: onItemTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: itemWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Stack(
                children: <Widget>[
                  ScaleTransition(
                    scale: coverScale,
                    child: MediaArtwork(
                      item: playbackItem,
                      fallbackIcon: icon,
                      fallbackIconSize: 56,
                      imageSize: 256,
                      size: coverSize,
                      radius: effectiveCoverRadius,
                    ),
                  ),
                  if (showPlayOverlay)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onPlayTap,
                          splashColor: colors.selection,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colors.overlayPlayButtonBackground
                                  .withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Icon(
                              Icons.play_arrow_sharp,
                              size: 24,
                              color: colors.overlayPlayButtonForeground,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: playbackItem == null
                        ? MediaProviderIcon(
                            providerLabel: providerLabel,
                            providerId: providerId,
                            size: 18,
                          )
                        : MediaItemProviderIcon(
                            item: playbackItem,
                            size: 18,
                            primaryIconOffset: Offset.zero,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (coreEvents == null || playbackItem == null)
                _MobileRowTitleText(title: title, isCurrent: false)
              else
                PlaybackAwareBuilder(
                  coreEvents: coreEvents,
                  item: playbackItem,
                  builder: (BuildContext context, bool isCurrent) {
                    return _MobileRowTitleText(
                      title: title,
                      isCurrent: isCurrent,
                    );
                  },
                ),
              if (hasSecondary) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  secondaryText,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
              if (hasTertiary) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  tertiaryText,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textTertiary, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _MobileRowTitleText extends StatelessWidget {
  const _MobileRowTitleText({required this.title, required this.isCurrent});

  final String title;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Text(
      title,
      maxLines: 1,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.normal,
        color: isCurrent ? colors.accent : null,
      ),
    );
  }
}

// Typed mobile row skeleton builders
Widget _buildMobileMediaRowAlbumSkeleton({
  required double itemWidth,
  required double coverSize,
  required bool showArtist,
}) {
  return _buildMobileMediaRowSkeletonBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.album_outlined,
    lineCount: showArtist ? 3 : 2,
  );
}

Widget _buildMobileMediaRowPlaylistSkeleton({
  required double itemWidth,
  required double coverSize,
  required bool showDetails,
}) {
  return _buildMobileMediaRowSkeletonBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.queue_music_outlined,
    lineCount: showDetails ? 2 : 1,
  );
}

Widget _buildMobileMediaRowArtistSkeleton({
  required double itemWidth,
  required double coverSize,
}) {
  return _buildMobileMediaRowSkeletonBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.person_outlined,
    coverBorderRadius: coverSize / 2,
    lineCount: 1,
  );
}

Widget _buildMobileMediaRowTrackSkeleton({
  required double itemWidth,
  required double coverSize,
}) {
  return _buildMobileMediaRowSkeletonBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.music_note_outlined,
    lineCount: 2,
  );
}

Widget _buildMobileMediaRowUnknownSkeleton({
  required double itemWidth,
  required double coverSize,
}) {
  return _buildMobileMediaRowSkeletonBase(
    itemWidth: itemWidth,
    coverSize: coverSize,
    icon: Icons.music_note_outlined,
  );
}

Widget _buildMobileMediaRowSkeletonBase({
  required double itemWidth,
  required double coverSize,
  required IconData icon,
  double? coverBorderRadius,
  int lineCount = 3,
}) {
  return Builder(
    builder: (BuildContext context) {
      final colors = context.mashinColors;
      final double titleWidth = (itemWidth * 0.72)
          .clamp(48, itemWidth)
          .toDouble();
      final double? secondaryWidth = lineCount > 1
          ? (itemWidth * 0.56).clamp(42, itemWidth).toDouble()
          : null;
      final double? tertiaryWidth = lineCount > 2
          ? (itemWidth * 0.46).clamp(36, itemWidth).toDouble()
          : null;
      final double effectiveCoverRadius = coverBorderRadius ?? 8;

      Widget line(double width) {
        return Container(
          width: width,
          height: 10,
          decoration: BoxDecoration(
            color: colors.bgTertiary,
            borderRadius: BorderRadius.circular(6),
          ),
        );
      }

      return SizedBox(
        width: itemWidth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Stack(
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(effectiveCoverRadius),
                  child: Container(
                    width: coverSize,
                    height: coverSize,
                    color: colors.bgTertiary,
                    child: Icon(icon, color: colors.textSecondary, size: 56),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            line(titleWidth),
            if (secondaryWidth != null) ...<Widget>[
              const SizedBox(height: 6),
              line(secondaryWidth),
            ],
            if (tertiaryWidth != null) ...<Widget>[
              const SizedBox(height: 6),
              line(tertiaryWidth),
            ],
          ],
        ),
      );
    },
  );
}

// Helper
typedef _MobileRowText = ({String title, String? secondary, String? tertiary});

_MobileRowText _mobileRowText(
  Object? item, {
  bool showAlbumArtist = true,
  bool showPlaylistDetails = true,
}) {
  if (item is Album) {
    return (
      title: _prefer(item.name, 'Unknown Album'),
      secondary: showAlbumArtist ? _albumSubtitle(item) : null,
      tertiary: _albumTertiary(item),
    );
  }
  if (item is Playlist) {
    return (
      title: _prefer(item.name, 'Unknown Playlist'),
      secondary: showPlaylistDetails ? _playlistSubtitle(item) : null,
      tertiary: null,
    );
  }
  if (item is Artist) {
    return (
      title: _prefer(item.name, 'Unknown Artist'),
      secondary: null,
      tertiary: null,
    );
  }
  if (item is Track) {
    return (
      title: _prefer(item.name, 'Unknown Track'),
      secondary: _trackSubtitle(item),
      tertiary: null,
    );
  }
  return (title: 'Unknown Item', secondary: '-', tertiary: '-');
}

String _stripOrEmpty(String? value) {
  return value?.trim() ?? '';
}

String _prefer(String primary, String fallback) {
  final a = primary.trim();
  if (a.isNotEmpty) {
    return a;
  }
  return fallback.trim();
}

String _albumSubtitle(Album album) {
  final artist = _firstArtistName(album.artists);
  if (artist != '-') {
    return artist;
  }
  return _mediaTypeLabel(album.albumType.name);
}

String _trackSubtitle(Track track) {
  final artist = _firstArtistName(track.artists);
  if (artist != '-') {
    return artist;
  }
  return _prefer(track.album?.name ?? '', 'Track');
}

String _albumTertiary(Album album) {
  if (album.year != null && album.year! > 0) {
    return '${album.year}';
  }
  return 'Album';
}

String _playlistSubtitle(Playlist playlist) {
  final owner = _stripOrEmpty(playlist.owner);
  if (owner.isNotEmpty) {
    return owner;
  }
  return 'Playlist';
}

String _mediaTypeLabel(String? rawType) {
  final value = rawType?.trim().toLowerCase() ?? '';
  if (value.isEmpty) {
    return '-';
  }

  switch (value) {
    case 'album':
      return 'Album';
    case 'single':
      return 'Single';
    case 'compilation':
      return 'Compilation';
    case 'ep':
      return 'EP';
    default:
      return rawType ?? '-';
  }
}

String _firstArtistName(List<Artist> artists) {
  if (artists.isEmpty) {
    return '-';
  }

  return artists.first.name;
}

String _providerLabelFromId(String providerOrDomain) {
  final String trimmed = providerOrDomain.trim();
  if (trimmed.isEmpty) {
    return '-';
  }

  final String domain = trimmed.split('--').first.trim();
  if (domain.isEmpty) {
    return trimmed;
  }

  return domain[0].toUpperCase() + domain.substring(1);
}
