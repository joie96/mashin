import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../core/core_events.dart';
import '../shared/context_menu/context_menu_controller.dart';
import '../shared/context_menu/context_menu_mobile.dart';
import '../shared/context_menu/playlist_menu_actions.dart';
import '../core/core_userdata.dart';
import '../shared/widgets/media_table_scroll_controller.dart';
import '../shared/widgets/media_table_section_mobile.dart';

class QueueOverlayMobile extends StatefulWidget {
  final String queueTrackCountText;
  final String queueTotalDurationText;
  final List<QueueItem> queueItems;
  final int? currentQueueIndex;
  final MashinCoreBridgeApi coreBridge;
  final MashinCoreBridgeEvents coreEvents;
  final UserData? userDataController;
  final ValueChanged<Artist>? onOpenArtist;
  final ValueChanged<Album>? onOpenAlbum;
  final ValueChanged<double> onDismissDragUpdate;
  final ValueChanged<double> onDismissDragEnd;

  const QueueOverlayMobile({
    required this.queueTrackCountText,
    required this.queueTotalDurationText,
    required this.queueItems,
    required this.currentQueueIndex,
    required this.coreBridge,
    required this.coreEvents,
    this.userDataController,
    this.onOpenArtist,
    this.onOpenAlbum,
    required this.onDismissDragUpdate,
    required this.onDismissDragEnd,
    super.key,
  });

  @override
  State<QueueOverlayMobile> createState() => _QueueOverlayMobileState();
}

class _QueueOverlayMobileState extends State<QueueOverlayMobile> {
  late final MediaTableScrollController _scrollController;
  final _isDragging = ValueNotifier(false);
  double? _nonScrollableDragPointerY;

  // The handle and the queue have independent update lifetimes.
  @override
  void initState() {
    super.initState();
    _scrollController = MediaTableScrollController(
      currentIndex: widget.currentQueueIndex,
      itemCount: widget.queueItems.length,
    );
  }

  @override
  void didUpdateWidget(covariant QueueOverlayMobile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scrollController.followCurrentRow(
      currentIndex: widget.currentQueueIndex,
      itemCount: widget.queueItems.length,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _isDragging.dispose();
    super.dispose();
  }

  // A scrollable table owns overscroll. Short queues use raw pointer movement.
  void _finishDismissDrag(double velocity) {
    if (!_isDragging.value) return;
    _isDragging.value = false;
    widget.onDismissDragEnd(velocity);
  }

  bool _handleTableScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollEndNotification) {
      _finishDismissDrag(notification.dragDetails?.primaryVelocity ?? 0);
      return false;
    }
    if (notification.metrics.maxScrollExtent <=
        notification.metrics.minScrollExtent) {
      return false;
    }
    if (notification.metrics.pixels > notification.metrics.minScrollExtent) {
      return false;
    }
    if (notification is OverscrollNotification && notification.overscroll < 0) {
      _isDragging.value = true;
      widget.onDismissDragUpdate(-notification.overscroll);
    }
    return false;
  }

  void _handleContentPointerDown(PointerDownEvent event) {
    if (!_scrollController.hasClients ||
        _scrollController.position.maxScrollExtent >
            _scrollController.position.minScrollExtent) {
      _nonScrollableDragPointerY = null;
      return;
    }
    _nonScrollableDragPointerY = event.position.dy;
  }

  void _handleContentPointerMove(PointerMoveEvent event) {
    final double? previousY = _nonScrollableDragPointerY;
    if (previousY == null) {
      return;
    }

    _nonScrollableDragPointerY = event.position.dy;
    final double downwardDelta = event.position.dy - previousY;
    if (downwardDelta > 0) {
      _isDragging.value = true;
      widget.onDismissDragUpdate(downwardDelta);
    }
  }

  void _finishContentPointerDrag() {
    if (_nonScrollableDragPointerY == null) return;
    _nonScrollableDragPointerY = null;
    _finishDismissDrag(0);
  }

  // Commands preserve the displayed order of selected queue items.
  Future<void> _moveTargetItemsNext(List<QueueItem> targets) async {
    final Set<String> targetIds = targets
        .map((QueueItem item) => item.queueItemId)
        .where((String id) => id.isNotEmpty)
        .toSet();
    final List<String> orderedTargetIds = widget.queueItems
        .map((QueueItem item) => item.queueItemId)
        .where(targetIds.contains)
        .toList(growable: false);
    for (final String itemId in orderedTargetIds.reversed) {
      await widget.coreBridge.moveQueueItem(itemId, 0);
    }
  }

  Future<void> _moveTargetItemsLast(List<QueueItem> targets) async {
    final Set<String> targetIds = targets
        .map((QueueItem item) => item.queueItemId)
        .where((String id) => id.isNotEmpty)
        .toSet();
    final List<String> orderedTargetIds = widget.queueItems
        .map((QueueItem item) => item.queueItemId)
        .where(targetIds.contains)
        .toList(growable: false);
    for (final String itemId in orderedTargetIds) {
      await widget.coreBridge.moveQueueItemToEnd(itemId);
    }
  }

  List<ContextMenuAction> _buildMenuActions(List<QueueItem> targets) {
    final List<Track> tracks = targets
        .map((QueueItem item) => item.mediaItem)
        .whereType<Track>()
        .toList(growable: false);
    final Track? track = tracks.length == 1 ? tracks.single : null;
    final UserData? controller = widget.userDataController;
    final bool areAllFavorites =
        tracks.isNotEmpty &&
        tracks.every(
          (Track item) => controller?.isFavorite(item) ?? item.favorite,
        );
    return <ContextMenuAction>[
      ContextMenuAction(
        label: 'Abspielen',
        icon: Icons.play_arrow,
        onSelected: () =>
            widget.coreBridge.selectQueueItem(targets.first.queueItemId),
      ),
      ContextMenuAction(
        label: 'Als Nächstes spielen',
        icon: Icons.keyboard_return,
        iconQuarterTurns: 2,
        onSelected: () => _moveTargetItemsNext(targets),
      ),
      ContextMenuAction(
        label: 'Als Letztes spielen',
        icon: Icons.last_page,
        onSelected: () => _moveTargetItemsLast(targets),
      ),
      ContextMenuAction(
        label: 'Aus Queue entfernen',
        icon: Icons.remove_circle_outline,
        clearsSelectionOnSuccess: true,
        onSelected: () => widget.coreBridge.deleteQueueItems(
          targets
              .map((QueueItem target) => target.queueItemId)
              .where((String id) => id.isNotEmpty)
              .toList(growable: false),
        ),
      ),
      if (track != null &&
          (widget.onOpenArtist != null ||
              widget.onOpenAlbum != null)) ...<ContextMenuAction>[
        const ContextMenuAction.separator(),
        if (track.artists.isNotEmpty && widget.onOpenArtist != null)
          ContextMenuAction(
            label: 'Künstler:in öffnen',
            icon: Icons.person_outline,
            onSelected: () => widget.onOpenArtist!(track.artists.first),
          ),
        if (track.album != null && widget.onOpenAlbum != null)
          ContextMenuAction(
            label: 'Album öffnen',
            icon: Icons.album_outlined,
            onSelected: () => widget.onOpenAlbum!(track.album!),
          ),
      ],
      if (tracks.isNotEmpty &&
          controller != null &&
          controller.playlists.isNotEmpty) ...<ContextMenuAction>[
        const ContextMenuAction.separator(),
        ContextMenuAction.submenu(
          label: 'Zu Wiedergabeliste hinzufügen',
          icon: Icons.playlist_add_outlined,
          children: PlaylistMenuActions(
            playlists: controller.playlists,
            tracks: tracks,
            addPlaylistTracks: controller.addPlaylistTracks,
          ),
        ),
      ],
      if (tracks.isNotEmpty && controller != null) ...<ContextMenuAction>[
        const ContextMenuAction.separator(),
        ContextMenuAction(
          label: areAllFavorites
              ? 'Aus Favoriten entfernen'
              : 'Zu Favoriten hinzufügen',
          clearsSelectionOnSuccess: areAllFavorites,
          icon: areAllFavorites
              ? Icons.favorite_outlined
              : Icons.favorite_border_outlined,
          onSelected: () => controller.setFavorite(tracks, !areAllFavorites),
        ),
      ],
    ];
  }

  Future<void> _showSelectionMenu(List<QueueItem> items) {
    return const MobileContextMenuPresenter().showContextMenu(
      context: context,
      actions: _buildMenuActions(items),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        children: <Widget>[
          GestureDetector(
            onVerticalDragStart: (_) => _isDragging.value = true,
            onVerticalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dy > 0) {
                widget.onDismissDragUpdate(details.delta.dy);
              }
            },
            onVerticalDragEnd: (details) =>
                _finishDismissDrag(details.primaryVelocity ?? 0),
            onVerticalDragCancel: () => _finishDismissDrag(0),
            behavior: HitTestBehavior.opaque,
            child: Column(
              children: <Widget>[
                ValueListenableBuilder<bool>(
                  valueListenable: _isDragging,
                  builder: (context, isDragging, child) =>
                      MobileOverlayDragHandle(isDragging: isDragging),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      'Warteschlange',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    for (final value in [
                      widget.queueTrackCountText,
                      widget.queueTotalDurationText,
                    ])
                      Text(
                        '•  $value',
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 14,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _handleContentPointerDown,
              onPointerMove: _handleContentPointerMove,
              onPointerUp: (_) => _finishContentPointerDrag(),
              onPointerCancel: (_) => _finishContentPointerDrag(),
              child: NotificationListener<ScrollNotification>(
                onNotification: _handleTableScrollNotification,
                child: CustomScrollView(
                  primary: false,
                  controller: _scrollController,
                  slivers: <Widget>[
                    MediaTableSectionMobile<QueueItem>(
                      title: ' ',
                      items: widget.queueItems,
                      isLoading: false,
                      emptyText: 'Queue ist leer',
                      maxItemsPerPage: 0,
                      enableSelection: true,
                      currentItemIndex: widget.currentQueueIndex,
                      coreBridge: widget.coreBridge,
                      coreEvents: widget.coreEvents,
                      onSelectionMenuTap: (List<QueueItem> items) =>
                          _showSelectionMenu(items),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
