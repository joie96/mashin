import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import 'context_menu_controller.dart';
import 'playlist_menu_actions.dart';

Future<ContextMenuAction?> showTvContextMenu({
  required BuildContext context,
  required String title,
  required List<ContextMenuAction> actions,
  PhysicalKeyboardKey? openingKey,
}) {
  if (actions.isEmpty) return Future.value();
  // Lazy playlist menus create a new action object on each indexed read.
  final firstEnabledIndex = actions.indexWhere((action) => action.isEnabled);
  var isOpeningKeyHeld = openingKey != null;
  return showDialog<ContextMenuAction>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      backgroundColor: dialogContext.mashinColors.bgSecondary,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      content: SizedBox(
        width: 340,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (!isOpeningKeyHeld || event.physicalKey != openingKey) {
              return KeyEventResult.ignored;
            }
            if (event is KeyDownEvent) {
              isOpeningKeyHeld = false;
              return KeyEventResult.ignored;
            }
            if (event is KeyUpEvent) isOpeningKeyHeld = false;
            return KeyEventResult.handled;
          },
          child: _buildTvMenuActions(dialogContext, actions, firstEnabledIndex),
        ),
      ),
    ),
  );
}

// Keep every command in the focus tree for short, mixed management menus.
// Playlist targets can scroll far beyond the dialog and are built on demand.
Widget _buildTvMenuActions(
  BuildContext dialogContext,
  List<ContextMenuAction> actions,
  int firstEnabledIndex,
) {
  final buttonStyle = tvOverlayButtonStyle(dialogContext);
  Widget buildAction(int index) {
    final action = actions[index];
    if (action.isSeparator) return const Divider();
    return OutlinedButton.icon(
      style: buttonStyle,
      autofocus: index == firstEnabledIndex,
      onPressed: !action.isEnabled
          ? null
          : () async {
              final selected = action.hasSubmenu
                  ? await showTvContextMenu(
                      context: dialogContext,
                      title: action.label,
                      actions: action.submenu,
                    )
                  : action;
              if (selected != null && dialogContext.mounted) {
                Navigator.of(dialogContext).pop(selected);
              }
            },
      icon: RotatedBox(
        quarterTurns: action.iconQuarterTurns,
        child: Icon(action.icon),
      ),
      label: Text(action.label),
    );
  }

  if (actions is PlaylistMenuActions) {
    return ListView.builder(
      primary: false,
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      itemCount: actions.length,
      itemBuilder: (_, index) => buildAction(index),
    );
  }
  return SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(actions.length, buildAction, growable: false),
    ),
  );
}
