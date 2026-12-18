import 'media_item_provider_icon.dart';
import 'media_provider_icon.dart';
import 'media_playback.dart';
import 'media_table_scroll_controller.dart';
import 'media_artwork.dart';
import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import '../selection/mobile_section_selection.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_bridge.dart';
import '../../core/core_events.dart';
import '../../core/core_models.dart';
import 'media_track_row_skeleton.dart';
import 'mobile_section_header.dart';

class MediaTableSectionMobile<T> extends StatefulWidget {
  final String title;
  final List<T> items;
  final bool isLoading;
  final String emptyText;
  final int skeletonRowCount;
  final int maxItemsPerPage;
  final bool enableSelection;
  final int? currentItemIndex;
  final void Function(T item, int index)? onRowTap;
  final ValueChanged<List<T>>? onSelectionChanged;
  final ValueChanged<List<T>>? onSelectionMenuTap;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final bool startsTrackRadio;
  final Widget Function(Playlist playlist, TextStyle style)?
  playlistSubtitleBuilder;

  const MediaTableSectionMobile({
    super.key,
    required this.title,
    required this.items,
    required this.isLoading,
    required this.emptyText,
    this.skeletonRowCount = 10,
    this.maxItemsPerPage = 10,
    this.enableSelection = true,
    this.currentItemIndex,
    this.onRowTap,
    this.onSelectionChanged,
    this.onSelectionMenuTap,
    required this.coreBridge,
    required this.coreEvents,
    this.startsTrackRadio = false,
    this.playlistSubtitleBuilder,
  });

  bool get shouldShowLoadingPlaceholder => isLoading && items.isEmpty;

  @override
  State<MediaTableSectionMobile<T>> createState() =>
      _MediaTableSectionMobileState<T>();
}

class _MediaTableSectionMobileState<T>
    extends State<MediaTableSectionMobile<T>> {
  static const double _mobileChunkViewportFraction = 0.92;
  static const double _mobileChunkGap = 8;

  final _selectionController = MobileSectionSelectionState<T>();
  late final _queueNumbers = QueueItemNumberCache();
  final PageController _mobileChunkPageController = PageController(
    viewportFraction: _mobileChunkViewportFraction,
  );

  bool get _isChunkModeEnabled => widget.maxItemsPerPage > 0;
  int get _chunkSize => _isChunkModeEnabled ? widget.maxItemsPerPage : 0;
  int get _effectiveSkeletonRowCount =>
      _isChunkModeEnabled ? widget.maxItemsPerPage : widget.skeletonRowCount;
  bool get _hasRowMoreAction =>
      widget.onSelectionMenuTap != null || widget.onRowTap != null;
  bool get _isTrackSection => T == Track;

  // Selection follows the mounted section, including new data and callbacks.
  @override
  void initState() {
    super.initState();
    _updateSelectionItems();
  }

  @override
  void didUpdateWidget(covariant MediaTableSectionMobile<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateSelectionItems();
  }

  @override
  void dispose() {
    _mobileChunkPageController.dispose();
    _selectionController.dispose();
    super.dispose();
  }

  void _updateSelectionItems() {
    _selectionController.updateItems(
      widget.enableSelection ? widget.items : const [],
      onSelectionMenuTap: widget.onSelectionMenuTap,
      onSelectionChanged: widget.onSelectionChanged,
    );
  }

  // Section and row playback commands.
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

  Future<bool> _handleRowActivate({required T item, required int index}) async {
    if (index < 0 || index >= widget.items.length) {
      return false;
    }

    final Object? rawItem = item;
    if (rawItem is QueueItem) {
      try {
        await widget.coreBridge.playQueueIndex(index);
        return true;
      } catch (_) {
        return false;
      }
    }

    try {
      if (widget.startsTrackRadio && item is Track) {
        if (!canStartPlayback(item)) return false;
        await widget.coreBridge.startRadio(<MediaItem>[item]);
      } else {
        final playItems = playableItemsFrom<MediaItem>(
          widget.items,
          startIndex: index,
        );
        if (playItems.isEmpty) return false;
        await widget.coreBridge.queuePlayMedia(playItems);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _onRowActivated({required T item, required int index}) {
    if (item is QueueItem && !item.canPlay) {
      return;
    }
    if (item is MediaItem && !item.canPlay) {
      return;
    }
    if (!_isTrackSection && item is! QueueItem) {
      widget.onRowTap?.call(item, index);
      return;
    }

    unawaited(() async {
      final bool handled = await _handleRowActivate(item: item, index: index);
      if (!handled) {
        widget.onRowTap?.call(item, index);
      }
    }());
  }

  void _onRowMoreTap({required T item, required int index}) {
    final ValueChanged<List<T>>? onSelectionMenuTap = widget.onSelectionMenuTap;
    if (onSelectionMenuTap != null) {
      onSelectionMenuTap(<T>[item]);
      return;
    }

    widget.onRowTap?.call(item, index);
  }

  // Build
  @override
  Widget build(BuildContext context) {
    final bool hasTitle = widget.title.trim().isNotEmpty;
    final bool hasPlayableContent =
        hasTitle &&
        !widget.shouldShowLoadingPlaceholder &&
        widget.items.any(canStartPlayback);
    final queueItemNumbers = T == QueueItem
        ? _queueNumbers.numbersFor(widget.items as List<QueueItem>)
        : const <int>[];

    return SliverMainAxisGroup(
      slivers: <Widget>[
        if (hasTitle)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: MobileSectionHeader(
                title: widget.title,
                itemCount:
                    !widget.shouldShowLoadingPlaceholder &&
                        widget.items.isNotEmpty
                    ? widget.items.length
                    : null,
                showPlaybackActions: true,
                onPlayTap: hasPlayableContent ? _onPlayAllTap : null,
                onShuffleTap: hasPlayableContent ? _onShuffleAllTap : null,
                shuffleTooltip: 'Zufällig',
              ),
            ),
          ),
        if (widget.shouldShowLoadingPlaceholder)
          SliverFixedExtentList.builder(
            itemExtent: mediaTableRowExtent,
            addAutomaticKeepAlives: false,
            itemCount: _effectiveSkeletonRowCount,
            itemBuilder: (BuildContext context, int index) =>
                _buildMobileTypedSkeletonRow(isFirst: index == 0),
          )
        else if (widget.items.isEmpty)
          SliverToBoxAdapter(
            child: Text(
              widget.emptyText,
              style: context.mashinTableTextStyles.emptyState,
            ),
          )
        else if (_isChunkModeEnabled)
          SliverToBoxAdapter(child: _buildPagedRows(queueItemNumbers))
        else
          SliverFixedExtentList.builder(
            itemExtent: mediaTableRowExtent,
            addAutomaticKeepAlives: false,
            itemCount: widget.items.length,
            itemBuilder: (context, index) => _buildRowAt(
              index,
              isFirst: index == 0,
              queueItemNumbers: queueItemNumbers,
            ),
          ),
      ],
    );
  }

  // Horizontal pages use the same source indexes as the vertical sliver.
  Widget _buildPagedRows(List<int> queueItemNumbers) {
    final pageCount = (widget.items.length / _chunkSize).ceil();
    return SizedBox(
      height: _chunkSize * mediaTableRowExtent,
      child: PageView.builder(
        controller: _mobileChunkPageController,
        padEnds: false,
        physics: const PageScrollPhysics(parent: BouncingScrollPhysics()),
        itemCount: pageCount,
        itemBuilder: (context, pageIndex) {
          final start = pageIndex * _chunkSize;
          return Padding(
            padding: EdgeInsets.only(
              right: pageIndex == pageCount - 1 ? 0 : _mobileChunkGap,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(_chunkSize, (offset) {
                final index = start + offset;
                return SizedBox(
                  height: mediaTableRowExtent,
                  child: index >= widget.items.length
                      ? null
                      : _buildRowAt(
                          index,
                          isFirst: offset == 0,
                          queueItemNumbers: queueItemNumbers,
                        ),
                );
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRowAt(
    int index, {
    required bool isFirst,
    required List<int> queueItemNumbers,
  }) {
    final item = widget.items[index];
    Widget buildRow(bool isSelected, bool isSelectionModeActive) =>
        _buildMobileTypedRow(
          item: item,
          index: index,
          queueItemNumber: queueItemNumbers.isEmpty
              ? null
              : queueItemNumbers[index],
          isFirst: isFirst,
          isSelected: isSelected,
          selectionModeActive: isSelectionModeActive,
          selectionEnabled: widget.enableSelection,
          onToggleSelected: () => _selectionController.toggle(index),
          onLongPressSelect: () => _selectionController.select(index),
          onTap: () => _onRowActivated(item: item, index: index),
          onMoreTap: _hasRowMoreAction
              ? () => _onRowMoreTap(item: item, index: index)
              : null,
        );

    if (!widget.enableSelection) return buildRow(false, false);
    return MobileSectionSelectionBuilder<T>(
      selection: _selectionController,
      index: index,
      builder: buildRow,
    );
  }

  Widget _buildMobileTypedRow({
    required T item,
    required int index,
    int? queueItemNumber,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    final Object? typedItem = item;

    if (typedItem is Track) {
      return Opacity(
        opacity: typedItem.canPlay ? 1 : 0.35,
        child: _buildMobileTableRowTrack(
          item: typedItem,
          isFirst: isFirst,
          isSelected: isSelected,
          selectionModeActive: selectionModeActive,
          selectionEnabled: selectionEnabled,
          onToggleSelected: onToggleSelected,
          onLongPressSelect: onLongPressSelect,
          onTap: typedItem.canPlay ? onTap : null,
          onMoreTap: onMoreTap,
        ),
      );
    }

    if (typedItem is QueueItem) {
      return Opacity(
        opacity: typedItem.isAvailable ? 1 : 0.35,
        child: _buildMobileTableRowQueue(
          item: typedItem,
          itemNumber: queueItemNumber ?? index + 1,
          isFirst: isFirst,
          isSelected: isSelected,
          selectionModeActive: selectionModeActive,
          selectionEnabled: selectionEnabled,
          onToggleSelected: onToggleSelected,
          onLongPressSelect: onLongPressSelect,
          onTap: typedItem.canPlay ? onTap : null,
          onMoreTap: onMoreTap,
        ),
      );
    }

    if (typedItem is Album) {
      return _buildMobileTableRowAlbum(
        item: typedItem,
        isFirst: isFirst,
        isSelected: isSelected,
        selectionModeActive: selectionModeActive,
        selectionEnabled: selectionEnabled,
        onToggleSelected: onToggleSelected,
        onLongPressSelect: onLongPressSelect,
        onTap: onTap,
        onMoreTap: onMoreTap,
      );
    }

    if (typedItem is Playlist) {
      return _buildMobileTableRowPlaylist(
        item: typedItem,
        isFirst: isFirst,
        isSelected: isSelected,
        selectionModeActive: selectionModeActive,
        selectionEnabled: selectionEnabled,
        onToggleSelected: onToggleSelected,
        onLongPressSelect: onLongPressSelect,
        onTap: onTap,
        onMoreTap: onMoreTap,
      );
    }

    if (typedItem is Artist) {
      return _buildMobileTableRowArtist(
        item: typedItem,
        isFirst: isFirst,
        isSelected: isSelected,
        selectionModeActive: selectionModeActive,
        selectionEnabled: selectionEnabled,
        onToggleSelected: onToggleSelected,
        onLongPressSelect: onLongPressSelect,
        onTap: onTap,
        onMoreTap: onMoreTap,
      );
    }

    return _buildMobileTableRowUnknown(
      itemLabel: typedItem?.toString() ?? '-',
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
    );
  }

  Widget _buildMobileTypedSkeletonRow({required bool isFirst}) {
    if (T == Album) {
      return _buildMobileTableRowAlbumSkeleton(isFirst: isFirst);
    }
    if (T == Playlist) {
      return _buildMobileTableRowPlaylistSkeleton(isFirst: isFirst);
    }
    if (T == Artist) {
      return _buildMobileTableRowArtistSkeleton(isFirst: isFirst);
    }
    if (T == Track) {
      return _buildMobileTableRowTrackSkeleton(isFirst: isFirst);
    }
    if (T == QueueItem) {
      return _buildMobileTableRowQueueSkeleton(isFirst: isFirst);
    }
    return _buildMobileTableRowUnknownSkeleton(isFirst: isFirst);
  }

  Widget _buildMobileTableRowTrack({
    required Track item,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    return _MobileTableRowBase(
      title: _prefer(item.name, 'Unknown Track'),
      subtitle: _trackSubtitle(item),
      trailing: _formatDuration(item.duration),
      fallbackIcon: Icons.music_note_outlined,
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
      coreEvents: widget.coreEvents,
      playbackItem: item,
    );
  }

  Widget _buildMobileTableRowQueue({
    required QueueItem item,
    required int itemNumber,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    final MediaItem mediaItem = item.mediaItem;
    final Track? track = mediaItem is Track ? mediaItem : null;
    final String title = item.mediaItem.name.trim().isNotEmpty
        ? item.mediaItem.name.trim()
        : item.name.trim().isNotEmpty
        ? item.name.trim()
        : 'Unbekannter Titel';
    final String subtitle =
        track?.artists
            .map((artist) => artist.name.trim())
            .where((name) => name.isNotEmpty)
            .join(', ') ??
        '';
    return _MobileTableRowBase(
      title: title,
      subtitle: subtitle.isEmpty ? '-' : subtitle,
      trailing: _formatDuration(item.duration ?? 0),
      fallbackIcon: Icons.music_note_outlined,
      queueItem: item,
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
      coreEvents: widget.coreEvents,
      playbackItem: item.mediaItem,
      queueItemNumber: itemNumber,
    );
  }

  Widget _buildMobileTableRowAlbum({
    required Album item,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    return _MobileTableRowBase(
      title: _prefer(item.name, 'Unknown Album'),
      subtitle: _albumSubtitle(item),
      trailing: item.year != null && item.year! > 0 ? '${item.year}' : '-',
      fallbackIcon: Icons.album_outlined,
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
      coreEvents: widget.coreEvents,
      playbackItem: item,
    );
  }

  Widget _buildMobileTableRowPlaylist({
    required Playlist item,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    return _MobileTableRowBase(
      title: _prefer(item.name, 'Unknown Playlist'),
      subtitle: _playlistSubtitle(item),
      playlistSubtitleBuilder: widget.playlistSubtitleBuilder,
      trailing: null,
      fallbackIcon: Icons.queue_music_outlined,
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
      coreEvents: widget.coreEvents,
      playbackItem: item,
    );
  }

  Widget _buildMobileTableRowArtist({
    required Artist item,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    return _MobileTableRowBase(
      title: _prefer(item.name, 'Unknown Artist'),
      subtitle: 'Artist',
      trailing: _artistTertiary(item),
      fallbackIcon: Icons.person_outlined,
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
      coreEvents: widget.coreEvents,
      playbackItem: item,
    );
  }

  Widget _buildMobileTableRowUnknown({
    required String itemLabel,
    required bool isFirst,
    required bool isSelected,
    required bool selectionModeActive,
    required bool selectionEnabled,
    required VoidCallback onToggleSelected,
    required VoidCallback onLongPressSelect,
    required VoidCallback? onTap,
    required VoidCallback? onMoreTap,
  }) {
    return _MobileTableRowBase(
      title: itemLabel,
      subtitle: '-',
      trailing: '-',
      fallbackIcon: Icons.music_note_outlined,
      isFirst: isFirst,
      isSelected: isSelected,
      selectionModeActive: selectionModeActive,
      selectionEnabled: selectionEnabled,
      onToggleSelected: onToggleSelected,
      onLongPressSelect: onLongPressSelect,
      onTap: onTap,
      onMoreTap: onMoreTap,
      coreEvents: widget.coreEvents,
    );
  }
}

class _MobileTableRowBase extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget Function(Playlist playlist, TextStyle style)?
  playlistSubtitleBuilder;
  final String? trailing;
  final QueueItem? queueItem;
  final IconData fallbackIcon;
  final bool isFirst;
  final bool isSelected;
  final bool selectionModeActive;
  final bool selectionEnabled;
  final VoidCallback onToggleSelected;
  final VoidCallback onLongPressSelect;
  final VoidCallback? onTap;
  final VoidCallback? onMoreTap;
  final MashinCoreBridgeEvents coreEvents;
  final MediaItem? playbackItem;
  final int? queueItemNumber;

  const _MobileTableRowBase({
    this.queueItem,
    required this.title,
    required this.subtitle,
    this.playlistSubtitleBuilder,
    required this.trailing,
    required this.fallbackIcon,
    required this.isFirst,
    required this.isSelected,
    required this.selectionModeActive,
    required this.selectionEnabled,
    required this.onToggleSelected,
    required this.onLongPressSelect,
    this.onTap,
    this.onMoreTap,
    required this.coreEvents,
    this.playbackItem,
    this.queueItemNumber,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final textStyles = context.mashinTableTextStyles;
    final allowsProviderSelection = queueItem == null && playbackItem != null;
    final playbackProvider = queueItem?.playbackProvider;

    final Color rowBackground = isSelected
        ? colors.selection
        : Colors.transparent;
    final Color splashColor = colors.selection.withValues(alpha: 0.42);
    final Color highlightColor = colors.selection.withValues(alpha: 0.18);

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: rowBackground,
          border: isFirst
              ? null
              : Border(top: BorderSide(color: colors.border)),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: mediaTableRowExtent),
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: InkWell(
                  onLongPress: selectionEnabled ? onLongPressSelect : null,
                  onTap: selectionModeActive ? onToggleSelected : onTap,
                  splashColor: splashColor,
                  highlightColor: highlightColor,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 48, 6),
                    child: Row(
                      children: <Widget>[
                        if (queueItemNumber != null)
                          SizedBox(
                            width: 32,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$queueItemNumber',
                                style: textStyles.mobileSubtitle,
                              ),
                            ),
                          ),
                        MediaArtwork(
                          item: queueItem == null ? playbackItem : null,
                          queueItem: queueItem,
                          fallbackIcon: fallbackIcon,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              PlaybackAwareBuilder(
                                coreEvents: coreEvents,
                                item: playbackItem,
                                builder:
                                    (BuildContext context, bool isCurrent) {
                                      return Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textStyles.mobileTitle.copyWith(
                                          color: isCurrent
                                              ? colors.accent
                                              : null,
                                        ),
                                      );
                                    },
                              ),
                              const SizedBox(height: 1),
                              if (playbackItem case final Playlist playlist
                                  when playlistSubtitleBuilder != null)
                                playlistSubtitleBuilder!(
                                  playlist,
                                  textStyles.mobileSubtitle,
                                )
                              else
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textStyles.mobileSubtitle,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (trailing != null) ...<Widget>[
                          Text(
                            trailing!,
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textStyles.mobileTrailing,
                          ),
                          const SizedBox(width: 10),
                        ],
                        SizedBox(
                          width: allowsProviderSelection ? 48 : 20,
                          child: Align(
                            alignment: Alignment.center,
                            child: allowsProviderSelection
                                ? MediaItemProviderIcon(item: playbackItem!)
                                : MediaProviderIcon(
                                    providerLabel: _providerLabelFromId(
                                      playbackProvider ?? '',
                                    ),
                                    providerId: playbackProvider,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: 48,
                child: Material(
                  color: Colors.transparent,
                  child: Center(
                    child: selectionEnabled && selectionModeActive
                        ? MobileSelectionCheckBox(
                            isChecked: isSelected,
                            isVisible: true,
                            onTap: onToggleSelected,
                          )
                        : IconButton(
                            onPressed: onMoreTap,
                            splashColor: splashColor,
                            highlightColor: highlightColor,
                            icon: Icon(
                              Icons.more_vert_outlined,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _buildMobileTableRowTrackSkeleton({required bool isFirst}) {
  return MediaTrackRowSkeleton(isFirst: isFirst);
}

Widget _buildMobileTableRowQueueSkeleton({required bool isFirst}) {
  return _MobileTableRowSkeleton(
    isFirst: isFirst,
    fallbackIcon: Icons.music_note_outlined,
    titleWidth: 172,
    subtitleWidth: 116,
    trailingWidth: 34,
  );
}

Widget _buildMobileTableRowAlbumSkeleton({required bool isFirst}) {
  return _MobileTableRowSkeleton(
    isFirst: isFirst,
    fallbackIcon: Icons.album_outlined,
    titleWidth: 168,
    subtitleWidth: 110,
    trailingWidth: 28,
  );
}

Widget _buildMobileTableRowPlaylistSkeleton({required bool isFirst}) {
  return _MobileTableRowSkeleton(
    isFirst: isFirst,
    fallbackIcon: Icons.queue_music_outlined,
    titleWidth: 170,
    subtitleWidth: 96,
    trailingWidth: 60,
  );
}

Widget _buildMobileTableRowArtistSkeleton({required bool isFirst}) {
  return _MobileTableRowSkeleton(
    isFirst: isFirst,
    fallbackIcon: Icons.person_outlined,
    titleWidth: 176,
    subtitleWidth: 82,
    trailingWidth: 68,
  );
}

Widget _buildMobileTableRowUnknownSkeleton({required bool isFirst}) {
  return _MobileTableRowSkeleton(
    isFirst: isFirst,
    fallbackIcon: Icons.music_note_outlined,
    titleWidth: 120,
    subtitleWidth: 80,
    trailingWidth: 28,
  );
}

class _MobileTableRowSkeleton extends StatelessWidget {
  final bool isFirst;
  final IconData fallbackIcon;
  final double titleWidth;
  final double subtitleWidth;
  final double trailingWidth;

  const _MobileTableRowSkeleton({
    required this.isFirst,
    required this.fallbackIcon,
    required this.titleWidth,
    required this.subtitleWidth,
    required this.trailingWidth,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    Widget skeletonBox({
      required double width,
      required double height,
      double radius = 6,
    }) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: colors.bgTertiary,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(minHeight: mediaTableRowExtent),
      decoration: BoxDecoration(
        color: Colors.transparent,
        border: isFirst ? null : Border(top: BorderSide(color: colors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.bgTertiary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(fallbackIcon, color: colors.textSecondary, size: 24),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                skeletonBox(width: titleWidth, height: 15),
                const SizedBox(height: 4),
                skeletonBox(width: subtitleWidth, height: 12),
              ],
            ),
          ),
          const SizedBox(width: 10),
          skeletonBox(width: trailingWidth, height: 12, radius: 4),
          const SizedBox(width: 10),
          SizedBox(
            width: 20,
            child: Center(child: skeletonBox(width: 16, height: 16, radius: 8)),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 40,
            height: 40,
            child: Center(child: skeletonBox(width: 18, height: 18, radius: 9)),
          ),
        ],
      ),
    );
  }
}

// Helper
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

String _playlistSubtitle(Playlist playlist) {
  final owner = _stripOrEmpty(playlist.owner);
  if (owner.isNotEmpty) {
    return owner;
  }
  return 'Playlist';
}

String _artistTertiary(Artist artist) {
  final provider = _stripOrEmpty(artist.provider);
  if (provider.isEmpty) {
    return '-';
  }

  final cut = provider.split('--').first.trim();
  return cut.isEmpty ? provider : cut;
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

String _formatDuration(int seconds) {
  if (seconds <= 0) {
    return '0:00';
  }

  final int minutes = seconds ~/ 60;
  final int remainingSeconds = seconds % 60;
  return '$minutes:${remainingSeconds.toString().padLeft(2, '0')}';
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
