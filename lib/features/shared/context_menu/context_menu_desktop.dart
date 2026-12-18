import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import 'context_menu_controller.dart';
import 'playlist_menu_actions.dart';

class _DesktopCustomMenuLayout extends SingleChildLayoutDelegate {
  _DesktopCustomMenuLayout({required this.anchorCenter, required this.width});

  final Offset anchorCenter;
  final double width;

  // Content-sized layout and viewport positioning.
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: width,
      maxHeight:
          constraints.maxHeight -
          2 * DesktopContextMenuPresenter._desktopMenuViewportInset,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const viewportInset = DesktopContextMenuPresenter._desktopMenuViewportInset;
    const anchorGap = DesktopContextMenuPresenter._desktopMenuAnchorGap;
    double left = anchorCenter.dx + anchorGap;
    double top = anchorCenter.dy + anchorGap;
    if (left + childSize.width > size.width - viewportInset) {
      left = anchorCenter.dx - childSize.width - anchorGap;
    }
    if (top + childSize.height > size.height - viewportInset) {
      top = anchorCenter.dy - childSize.height - anchorGap;
    }
    return Offset(
      left.clamp(viewportInset, size.width - childSize.width - viewportInset),
      top.clamp(viewportInset, size.height - childSize.height - viewportInset),
    );
  }

  @override
  bool shouldRelayout(_DesktopCustomMenuLayout oldDelegate) {
    return anchorCenter != oldDelegate.anchorCenter ||
        width != oldDelegate.width;
  }
}

class DesktopContextMenuPresenter implements ContextMenuPresenter {
  const DesktopContextMenuPresenter();
  static const double _desktopMenuWidth = 240;
  static const double _desktopMenuItemHeight = 48;
  static const double _desktopMenuSeparatorHeight = 9;
  static const double _desktopMenuVerticalPadding = 8;
  static const double _desktopMenuBorderWidth = 1;
  static const double _desktopMenuViewportInset = 8;
  static const double _desktopMenuAnchorGap = 4;
  static const Duration _desktopMenuTransitionDuration = Duration(
    milliseconds: 120,
  );

  static Widget _buildDesktopMenuFade(
    Animation<double> animation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: Curves.easeOut,
        reverseCurve: Curves.easeIn,
      ),
      child: child,
    );
  }

  static double _measureMenuHeight(List<ContextMenuAction> actions) {
    double height = (_desktopMenuVerticalPadding + _desktopMenuBorderWidth) * 2;
    // Playlist targets have no separators. Measuring must not resolve the list.
    if (actions is PlaylistMenuActions) {
      return height + actions.length * _desktopMenuItemHeight;
    }
    for (final ContextMenuAction action in actions) {
      height += action.isSeparator
          ? _desktopMenuSeparatorHeight
          : _desktopMenuItemHeight;
    }
    return height;
  }

  @override
  Future<void> showCustomContextMenu({
    required BuildContext context,
    required BuildContext anchorContext,
    required Widget child,
    required double width,
  }) async {
    final RenderBox overlayBox =
        Navigator.of(
              context,
              rootNavigator: true,
            ).overlay!.context.findRenderObject()!
            as RenderBox;
    final RenderBox anchorBox = anchorContext.findRenderObject()! as RenderBox;
    final Offset anchorCenter = overlayBox.globalToLocal(
      anchorBox.localToGlobal(anchorBox.size.center(Offset.zero)),
    );

    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Kontextmenü schließen',
      barrierColor: Colors.transparent,
      transitionDuration: _desktopMenuTransitionDuration,
      transitionBuilder: (_, animation, _, dialogChild) =>
          _buildDesktopMenuFade(animation, dialogChild),
      pageBuilder: (_, _, _) => CustomSingleChildLayout(
        delegate: _DesktopCustomMenuLayout(
          anchorCenter: anchorCenter,
          width: width,
        ),
        child: SizedBox(width: width, child: child),
      ),
    );
  }

  @override
  Future<void> showContextMenu({
    required BuildContext context,
    BuildContext? anchorContext,
    required List<ContextMenuAction> actions,
    Offset? globalPosition,
  }) async {
    if (actions.isEmpty) return;
    final RenderBox overlayBox =
        Navigator.of(
              context,
              rootNavigator: true,
            ).overlay!.context.findRenderObject()!
            as RenderBox;

    final double menuHeight = math.min(
      _measureMenuHeight(actions),
      overlayBox.size.height - 2 * _desktopMenuViewportInset,
    );
    double left;
    double top;

    if (globalPosition != null) {
      // Open directly at the pointer like a classic right-click context menu.
      final Offset pointerPosition = overlayBox.globalToLocal(globalPosition);
      left = pointerPosition.dx;
      top = pointerPosition.dy;
      if (left + _desktopMenuWidth >
          overlayBox.size.width - _desktopMenuViewportInset) {
        left = pointerPosition.dx - _desktopMenuWidth;
      }
      if (top + menuHeight >
          overlayBox.size.height - _desktopMenuViewportInset) {
        top = pointerPosition.dy - menuHeight;
      }
    } else {
      final RenderBox anchorBox =
          (anchorContext ?? context).findRenderObject()! as RenderBox;
      final Offset anchorCenter = overlayBox.globalToLocal(
        anchorBox.localToGlobal(anchorBox.size.center(Offset.zero)),
      );

      left = anchorCenter.dx + _desktopMenuAnchorGap;
      top = anchorCenter.dy + _desktopMenuAnchorGap;

      if (left + _desktopMenuWidth >
          overlayBox.size.width - _desktopMenuViewportInset) {
        left = anchorCenter.dx - _desktopMenuWidth - _desktopMenuAnchorGap;
      }
      if (top + menuHeight >
          overlayBox.size.height - _desktopMenuViewportInset) {
        top = anchorCenter.dy - menuHeight - _desktopMenuAnchorGap;
      }
    }

    left = left.clamp(
      _desktopMenuViewportInset,
      overlayBox.size.width - _desktopMenuWidth - _desktopMenuViewportInset,
    );
    top = top.clamp(
      _desktopMenuViewportInset,
      overlayBox.size.height - menuHeight - _desktopMenuViewportInset,
    );

    final ContextMenuAction? selected =
        await showGeneralDialog<ContextMenuAction>(
          context: context,
          useRootNavigator: true,
          barrierDismissible: true,
          barrierLabel: 'Kontextmenü schließen',
          barrierColor: Colors.transparent,
          transitionDuration: _desktopMenuTransitionDuration,
          transitionBuilder: (_, animation, _, child) =>
              _buildDesktopMenuFade(animation, child),
          pageBuilder: (BuildContext dialogContext, _, _) {
            return Stack(
              children: <Widget>[
                Positioned(
                  left: left,
                  top: top,
                  width: _desktopMenuWidth,
                  height: menuHeight,
                  child: _DesktopContextMenu(
                    actions: actions,
                    onSelected: (ContextMenuAction action) {
                      Navigator.of(dialogContext).pop(action);
                    },
                  ),
                ),
              ],
            );
          },
        );
    if (selected != null && selected.isEnabled && !selected.isSeparator) {
      await selected.execute();
    }
  }
}

class _DesktopContextMenu extends StatefulWidget {
  final List<ContextMenuAction> actions;
  final ValueChanged<ContextMenuAction> onSelected;
  final _DesktopContextMenuSubmenuController? submenuController;

  const _DesktopContextMenu({
    required this.actions,
    required this.onSelected,
    this.submenuController,
  });

  @override
  State<_DesktopContextMenu> createState() => _DesktopContextMenuState();
}

class _DesktopContextMenuState extends State<_DesktopContextMenu> {
  late final _DesktopContextMenuSubmenuController _submenuController =
      widget.submenuController ?? _DesktopContextMenuSubmenuController();

  @override
  void dispose() {
    if (widget.submenuController == null) {
      _submenuController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return MouseRegion(
      onEnter: (_) => _submenuController.cancelPendingClose(),
      onExit: (_) => _submenuController.scheduleClose(),
      child: Material(
        color: colors.bgSecondary,
        elevation: 12,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: DesktopContextMenuPresenter._desktopMenuVerticalPadding,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: colors.border,
              width: DesktopContextMenuPresenter._desktopMenuBorderWidth,
            ),
          ),
          child: ListView.builder(
            primary: false,
            padding: EdgeInsets.zero,
            itemCount: widget.actions.length,
            itemExtent: widget.actions is PlaylistMenuActions
                ? DesktopContextMenuPresenter._desktopMenuItemHeight
                : null,
            itemBuilder: (_, index) {
              final action = widget.actions[index];
              final key = ValueKey<int>(index);
              return action.isSeparator
                  ? _DesktopContextMenuSeparator(key: key)
                  : _DesktopContextMenuActionTile(
                      key: key,
                      action: action,
                      onSelected: widget.onSelected,
                      submenuController: _submenuController,
                    );
            },
          ),
        ),
      ),
    );
  }
}

class _DesktopContextMenuSubmenuController {
  static const Duration _closeDelay = Duration(milliseconds: 220);

  _DesktopContextMenuActionTileState? _activeTile;
  Timer? _closeTimer;

  void activate(_DesktopContextMenuActionTileState tile) {
    cancelPendingClose();
    if (identical(_activeTile, tile)) {
      return;
    }
    _activeTile?._hideSubmenu();
    _activeTile = tile;
  }

  void deactivate(_DesktopContextMenuActionTileState tile) {
    if (identical(_activeTile, tile)) {
      _activeTile = null;
    }
  }

  void cancelPendingClose() {
    _closeTimer?.cancel();
    _closeTimer = null;
  }

  void scheduleClose() {
    cancelPendingClose();
    _closeTimer = Timer(_closeDelay, () {
      _closeTimer = null;
      _activeTile?._hideSubmenu();
    });
  }

  void dispose() {
    cancelPendingClose();
    final _DesktopContextMenuActionTileState? activeTile = _activeTile;
    _activeTile = null;
    activeTile?._removeSubmenuImmediately();
  }
}

class _DesktopContextMenuSeparator extends StatelessWidget {
  const _DesktopContextMenuSeparator({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return SizedBox(
      height: DesktopContextMenuPresenter._desktopMenuSeparatorHeight,
      child: Center(
        child: Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: colors.border,
        ),
      ),
    );
  }
}

class _DesktopContextMenuActionTile extends StatefulWidget {
  final ContextMenuAction action;
  final ValueChanged<ContextMenuAction> onSelected;
  final _DesktopContextMenuSubmenuController submenuController;

  const _DesktopContextMenuActionTile({
    super.key,
    required this.action,
    required this.onSelected,
    required this.submenuController,
  });

  @override
  State<_DesktopContextMenuActionTile> createState() =>
      _DesktopContextMenuActionTileState();
}

class _DesktopContextMenuActionTileState
    extends State<_DesktopContextMenuActionTile>
    with SingleTickerProviderStateMixin {
  OverlayEntry? _submenuEntry;
  bool _isSubmenuClosing = false;
  late final AnimationController _submenuAnimationController;
  late final Animation<double> _submenuAnimation;

  @override
  void initState() {
    super.initState();
    _submenuAnimationController = AnimationController(
      duration: DesktopContextMenuPresenter._desktopMenuTransitionDuration,
      reverseDuration:
          DesktopContextMenuPresenter._desktopMenuTransitionDuration,
      vsync: this,
    )..addStatusListener(_onSubmenuAnimationStatus);
    _submenuAnimation = CurvedAnimation(
      parent: _submenuAnimationController,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
  }

  bool get _hasSubmenu => widget.action.hasSubmenu && widget.action.isEnabled;

  void _showSubmenu() {
    if (!mounted || !_hasSubmenu) {
      return;
    }
    widget.submenuController.activate(this);
    if (_submenuEntry != null) {
      _isSubmenuClosing = false;
      _submenuAnimationController.forward();
      return;
    }

    final OverlayState overlay = Overlay.of(context);
    final RenderBox overlayBox =
        overlay.context.findRenderObject() as RenderBox? ??
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;

    final double viewportInset = math.min(
      DesktopContextMenuPresenter._desktopMenuViewportInset,
      math.min(overlayBox.size.width, overlayBox.size.height) / 2,
    );
    final double submenuWidth = math.min(
      DesktopContextMenuPresenter._desktopMenuWidth,
      overlayBox.size.width - 2 * viewportInset,
    );
    final double submenuHeight = math.min(
      DesktopContextMenuPresenter._measureMenuHeight(widget.action.submenu),
      overlayBox.size.height - 2 * viewportInset,
    );

    final RenderBox tileBox = context.findRenderObject()! as RenderBox;
    final Offset tileTopLeft = tileBox.localToGlobal(
      Offset.zero,
      ancestor: overlayBox,
    );
    final Offset tileBottomRight = tileBox.localToGlobal(
      tileBox.size.bottomRight(Offset.zero),
      ancestor: overlayBox,
    );

    double left = tileBottomRight.dx;
    double top = tileTopLeft.dy;
    if (left + submenuWidth > overlayBox.size.width - viewportInset) {
      left = tileTopLeft.dx - submenuWidth;
    }
    if (top + submenuHeight > overlayBox.size.height - viewportInset) {
      top = tileBottomRight.dy - submenuHeight;
    }
    left = left.clamp(
      viewportInset,
      overlayBox.size.width - submenuWidth - viewportInset,
    );
    top = top.clamp(
      viewportInset,
      overlayBox.size.height - submenuHeight - viewportInset,
    );

    _submenuEntry = OverlayEntry(
      builder: (BuildContext submenuContext) {
        return Stack(
          children: <Widget>[
            Positioned(
              left: left,
              top: top,
              width: submenuWidth,
              height: submenuHeight,
              child: FadeTransition(
                opacity: _submenuAnimation,
                child: _DesktopContextMenu(
                  actions: widget.action.submenu,
                  onSelected: (ContextMenuAction action) {
                    _hideSubmenu();
                    widget.onSelected(action);
                  },
                  submenuController: widget.submenuController,
                ),
              ),
            ),
          ],
        );
      },
    );

    overlay.insert(_submenuEntry!);
    _isSubmenuClosing = false;
    _submenuAnimationController.forward(from: 0);
  }

  void _hideSubmenu() {
    widget.submenuController.deactivate(this);
    if (_submenuEntry == null) {
      return;
    }
    _isSubmenuClosing = true;
    _submenuAnimationController.reverse();
  }

  void _removeSubmenuImmediately() {
    _isSubmenuClosing = false;
    _submenuEntry?.remove();
    _submenuEntry = null;
  }

  void _onSubmenuAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _isSubmenuClosing) {
      _submenuEntry?.remove();
      _submenuEntry = null;
      _isSubmenuClosing = false;
    }
  }

  @override
  void dispose() {
    _removeSubmenuImmediately();
    _submenuAnimationController.dispose();
    widget.submenuController.deactivate(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final Color color = widget.action.isDestructive
        ? Theme.of(context).colorScheme.error
        : colors.textPrimary;

    final Widget tile = SizedBox(
      height: DesktopContextMenuPresenter._desktopMenuItemHeight,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.action.isEnabled && !_hasSubmenu
              ? () => widget.onSelected(widget.action)
              : null,
          hoverColor: colors.hover,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: <Widget>[
                RotatedBox(
                  quarterTurns: widget.action.iconQuarterTurns,
                  child: Icon(widget.action.icon, size: 18, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color),
                  ),
                ),
                if (_hasSubmenu)
                  Icon(
                    Icons.chevron_right_outlined,
                    size: 16,
                    color: colors.textSecondary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!_hasSubmenu) {
      return tile;
    }

    return MouseRegion(
      onEnter: (_) => _showSubmenu(),
      onExit: (_) => widget.submenuController.scheduleClose(),
      child: tile,
    );
  }
}
