import 'dart:async';

import 'package:flutter/material.dart';

import '../selection/selection_controller.dart';

typedef ContextMenuActionHandler = FutureOr<void> Function();

abstract interface class ContextMenuPresenter {
  Future<void> showContextMenu({
    required BuildContext context,
    required List<ContextMenuAction> actions,
    BuildContext? anchorContext,
    Offset? globalPosition,
  });

  Future<void> showCustomContextMenu({
    required BuildContext context,
    required BuildContext anchorContext,
    required Widget child,
    required double width,
  });
}

class ContextMenuAction {
  final String label;
  final IconData icon;
  final int iconQuarterTurns;
  final ContextMenuActionHandler onSelected;
  final bool isDestructive;
  final bool isEnabled;
  final bool clearsSelectionOnSuccess;

  /// Renders a horizontal divider instead of an actionable row.
  final bool isSeparator;

  /// Child entries shown in a flyout submenu when this entry is hovered.
  final List<ContextMenuAction> submenu;

  const ContextMenuAction({
    required this.label,
    required this.icon,
    required this.onSelected,
    this.iconQuarterTurns = 0,
    this.isDestructive = false,
    this.isEnabled = true,
    this.clearsSelectionOnSuccess = false,
  }) : isSeparator = false,
       submenu = const <ContextMenuAction>[];

  const ContextMenuAction.submenu({
    required this.label,
    required this.icon,
    required List<ContextMenuAction> children,
    this.iconQuarterTurns = 0,
    this.isEnabled = true,
  }) : isSeparator = false,
       isDestructive = false,
       clearsSelectionOnSuccess = false,
       submenu = children,
       onSelected = _noopAction;

  const ContextMenuAction.separator()
    : label = '',
      icon = Icons.remove,
      iconQuarterTurns = 0,
      onSelected = _noopAction,
      isDestructive = false,
      clearsSelectionOnSuccess = false,
      isEnabled = false,
      isSeparator = true,
      submenu = const <ContextMenuAction>[];

  static void _noopAction() {}

  bool get hasSubmenu => submenu.isNotEmpty;

  // Action execution.
  Future<void> execute() async {
    if (clearsSelectionOnSuccess) {
      await SelectionController.instance.runAndClearSelection(onSelected);
    } else {
      await onSelected();
    }
  }
}
