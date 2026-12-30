import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import 'context_menu_controller.dart';

class MobileOverlayDragHandle extends StatelessWidget {
  const MobileOverlayDragHandle({required this.isDragging, super.key});

  final bool isDragging;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Container(
      width: 52,
      height: 4,
      decoration: BoxDecoration(
        color: isDragging ? colors.textPrimary : colors.bgTertiary,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class MobileContextMenuPresenter implements ContextMenuPresenter {
  const MobileContextMenuPresenter();
  static const double _mobileDialogRadius = 8;
  static const double _mobileDismissThreshold = 120;
  static const Duration _mobileDragResetDuration = Duration(milliseconds: 260);
  Future<void> showMobileDialog({
    required BuildContext context,
    required List<ContextMenuAction> actions,
    String? title,
  }) async {
    if (actions.isEmpty) {
      return;
    }

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kontextmenü schließen',
      pageBuilder: (BuildContext dialogContext, _, _) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_mobileDialogRadius),
        ),
        child: SizedBox(
          width: 240,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                  child: Text(
                    title,
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Flexible(
                child: _buildMobileContextMenuList(
                  context: context,
                  menuContext: dialogContext,
                  actions: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Future<void> showCustomContextMenu({
    required BuildContext context,
    required BuildContext anchorContext,
    required Widget child,
    required double width,
  }) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kontextmenü schließen',
      pageBuilder: (_, _, _) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_mobileDialogRadius),
        ),
        child: SizedBox(width: width, child: child),
      ),
    );
  }

  @override
  Future<void> showContextMenu({
    required BuildContext context,
    required List<ContextMenuAction> actions,
    BuildContext? anchorContext,
    Offset? globalPosition,
  }) => actions.isEmpty
      ? Future<void>.value()
      : _showContextMenuSheet(context: context, buildActions: () => actions);

  Future<void> showLiveContextMenu({
    required BuildContext context,
    required Listenable listenable,
    required List<ContextMenuAction> Function() buildActions,
  }) => _showContextMenuSheet(
    context: context,
    buildActions: buildActions,
    listenable: listenable,
  );

  // Static and live actions share one sheet and keep its scroll position.
  Future<void> _showContextMenuSheet({
    required BuildContext context,
    required List<ContextMenuAction> Function() buildActions,
    Listenable? listenable,
  }) async {
    final double maxSheetHeight = MediaQuery.sizeOf(context).height * 0.9;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: false,
      enableDrag: false,
      constraints: BoxConstraints(maxHeight: maxSheetHeight),
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (BuildContext sheetContext) => _MobileContextMenuSheet(
        maxDragOffset: maxSheetHeight,
        onDismiss: () => Navigator.of(sheetContext).pop(),
        childBuilder: (ScrollController scrollController) {
          Widget buildList() => _buildMobileContextMenuList(
            context: context,
            menuContext: sheetContext,
            actions: buildActions(),
            scrollController: scrollController,
          );
          return listenable == null
              ? buildList()
              : ListenableBuilder(
                  listenable: listenable,
                  builder: (_, _) => buildList(),
                );
        },
      ),
    );
  }

  Widget _buildMobileContextMenuList({
    required BuildContext context,
    required BuildContext menuContext,
    required List<ContextMenuAction> actions,
    ScrollController? scrollController,
  }) => ListView.builder(
    primary: false,
    controller: scrollController,
    shrinkWrap: true,
    itemCount: actions.length,
    itemBuilder: (BuildContext itemContext, int index) {
      final ContextMenuAction action = actions[index];
      final colors = itemContext.mashinColors;

      if (action.isSeparator) {
        return Container(
          height: 9,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(height: 1, color: colors.bgTertiary),
        );
      }

      final Color textColor = action.isDestructive
          ? Theme.of(itemContext).colorScheme.error
          : colors.textPrimary;
      final Color iconColor = action.isDestructive
          ? Theme.of(itemContext).colorScheme.error
          : colors.textSecondary;

      return ListTile(
        enabled: action.isEnabled,
        leading: RotatedBox(
          quarterTurns: action.iconQuarterTurns,
          child: Icon(action.icon, size: 20, weight: 300, color: iconColor),
        ),
        title: Text(
          action.label,
          style: TextStyle(
            color: textColor,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
        trailing: action.hasSubmenu
            ? Icon(
                Icons.chevron_right_outlined,
                size: 18,
                weight: 300,
                color: colors.textSecondary,
              )
            : null,
        onTap: !action.isEnabled
            ? null
            : () async {
                if (action.hasSubmenu) {
                  await showMobileDialog(
                    context: context,
                    actions: action.submenu,
                    title: 'Zu Playlist hinzufügen',
                  );
                  return;
                }
                Navigator.of(menuContext).pop();
                await action.execute();
              },
      );
    },
  );
}

class _MobileContextMenuSheet extends StatefulWidget {
  const _MobileContextMenuSheet({
    required this.childBuilder,
    required this.maxDragOffset,
    required this.onDismiss,
  });

  final Widget Function(ScrollController scrollController) childBuilder;
  final double maxDragOffset;
  final VoidCallback onDismiss;

  @override
  State<_MobileContextMenuSheet> createState() =>
      _MobileContextMenuSheetState();
}

class _MobileContextMenuSheetState extends State<_MobileContextMenuSheet> {
  final ScrollController _scrollController = ScrollController();
  final _isDragging = ValueNotifier(false);
  final _dragOffset = ValueNotifier<double>(0);
  double? _nonScrollableDragPointerY;

  @override
  void dispose() {
    _scrollController.dispose();
    _isDragging.dispose();
    _dragOffset.dispose();
    super.dispose();
  }

  // Handle and content drags share the same displacement and release threshold.
  void _updateDismissDrag(double delta) {
    if (delta <= 0) return;
    _isDragging.value = true;
    _dragOffset.value = (_dragOffset.value + delta).clamp(
      0,
      widget.maxDragOffset,
    );
  }

  void _finishDismissDrag(double velocity) {
    if (!_isDragging.value) return;
    _isDragging.value = false;
    if (_dragOffset.value >=
            MobileContextMenuPresenter._mobileDismissThreshold ||
        velocity > 700) {
      widget.onDismiss();
      return;
    }
    _dragOffset.value = 0;
  }

  // Short menus cannot overscroll, so follow their pointer directly.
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
      _updateDismissDrag(downwardDelta);
    }
  }

  void _finishContentPointerDrag() {
    _nonScrollableDragPointerY = null;
    _finishDismissDrag(0);
  }

  bool _handleMenuScrollNotification(ScrollNotification notification) {
    if (notification.metrics.maxScrollExtent <=
        notification.metrics.minScrollExtent) {
      return false;
    }
    if (notification.metrics.pixels > notification.metrics.minScrollExtent) {
      return false;
    }
    if (notification is OverscrollNotification && notification.overscroll < 0) {
      _updateDismissDrag(-notification.overscroll);
    } else if (notification is ScrollEndNotification) {
      _finishDismissDrag(notification.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  // Keep the action list mounted unchanged while the sheet follows a drag.
  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return ValueListenableBuilder<double>(
      valueListenable: _dragOffset,
      builder: (context, offset, child) => AnimatedSlide(
        duration: offset == 0
            ? MobileContextMenuPresenter._mobileDragResetDuration
            : Duration.zero,
        curve: Curves.easeOutCubic,
        offset: Offset(0, offset / widget.maxDragOffset),
        child: child,
      ),
      child: Material(
        color: colors.bgSecondary,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GestureDetector(
                onVerticalDragStart: (_) => _isDragging.value = true,
                onVerticalDragUpdate: (DragUpdateDetails details) {
                  _updateDismissDrag(details.delta.dy);
                },
                onVerticalDragEnd: (DragEndDetails details) {
                  _finishDismissDrag(details.primaryVelocity ?? 0);
                },
                onVerticalDragCancel: () => _finishDismissDrag(0),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 0),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _isDragging,
                    builder: (_, isDragging, _) =>
                        MobileOverlayDragHandle(isDragging: isDragging),
                  ),
                ),
              ),
              Flexible(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _handleContentPointerDown,
                  onPointerMove: _handleContentPointerMove,
                  onPointerUp: (_) => _finishContentPointerDrag(),
                  onPointerCancel: (_) => _finishContentPointerDrag(),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleMenuScrollNotification,
                    child: widget.childBuilder(_scrollController),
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
