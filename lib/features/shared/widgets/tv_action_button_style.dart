import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';

ButtonStyle tvActionButtonStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  bool isHighlighted(Set<WidgetState> states) =>
      !states.contains(WidgetState.disabled) &&
      (states.contains(WidgetState.focused) ||
          states.contains(WidgetState.hovered));

  return ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => isHighlighted(states) ? colors.primary : null,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => isHighlighted(states) ? colors.onPrimary : null,
    ),
    iconColor: WidgetStateProperty.resolveWith(
      (states) => isHighlighted(states) ? colors.onPrimary : null,
    ),
    side: WidgetStateProperty.resolveWith(
      (states) => isHighlighted(states) ? BorderSide.none : null,
    ),
  );
}

ButtonStyle tvOverlayButtonStyle(
  BuildContext context, {
  bool isSelected = false,
}) {
  final colors = context.mashinColors;
  bool isHighlighted(Set<WidgetState> states) =>
      states.contains(WidgetState.focused) ||
      states.contains(WidgetState.hovered);

  final foreground = WidgetStateProperty.resolveWith<Color>((states) {
    if (states.contains(WidgetState.disabled)) return colors.textTertiary;
    if (isSelected) return colors.onSelection;
    return isHighlighted(states) ? colors.bgPrimary : colors.textSecondary;
  });
  return ButtonStyle(
    alignment: Alignment.centerLeft,
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return Colors.transparent;
      if (isSelected) return colors.selection;
      return isHighlighted(states) ? colors.textPrimary : Colors.transparent;
    }),
    foregroundColor: foreground,
    iconColor: foreground,
    overlayColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.pressed)
          ? foreground.resolve(states).withValues(alpha: 0.12)
          : Colors.transparent,
    ),
    side: WidgetStateProperty.resolveWith(
      (states) => isSelected && states.contains(WidgetState.focused)
          ? BorderSide(color: colors.onSelection, width: 2)
          : BorderSide.none,
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
  );
}