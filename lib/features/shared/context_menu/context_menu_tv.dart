import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import '../widgets/tv_action_button_style.dart';
import 'context_menu_controller.dart';

Future<ContextMenuAction?> showTvContextMenu({
  required BuildContext context,
  required String title,
  required List<ContextMenuAction> actions,
  PhysicalKeyboardKey? openingKey,
}) {
  if (actions.isEmpty) return Future.value();
  final firstEnabledAction = actions
      .where((action) => action.isEnabled)
      .firstOrNull;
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
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final action in actions)
                  if (action.isSeparator)
                    const Divider()
                  else
                    OutlinedButton.icon(
                      style: tvOverlayButtonStyle(dialogContext),
                      autofocus: action == firstEnabledAction,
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
                    ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
