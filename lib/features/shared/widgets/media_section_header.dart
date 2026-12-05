import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';

// Section header badge showing item count, matching the MAUI Album/Playlist detail header pill.
class SectionCountBadge extends StatelessWidget {
  final int count;
  final bool compact;

  const SectionCountBadge({
    super.key,
    required this.count,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return Container(
      height: compact ? 20 : 22,
      padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: compact ? 9.5 : 10,
          color: colors.textPrimary,
        ),
      ),
    );
  }
}

// Horizontal separator filling the space between the title/badge and the header actions.
class SectionHeaderDivider extends StatelessWidget {
  const SectionHeaderDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return Container(height: 1, color: colors.border.withValues(alpha: 0.75));
  }
}

// Vertical separator between header actions and pagination controls.
class SectionHeaderVerticalDivider extends StatelessWidget {
  const SectionHeaderVerticalDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: colors.border.withValues(alpha: 0.75),
    );
  }
}

class SectionHeaderIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double iconSize;

  const SectionHeaderIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.iconSize = 18,
  });

  @override
  State<SectionHeaderIconButton> createState() =>
      _SectionHeaderIconButtonState();
}

class _SectionHeaderIconButtonState extends State<SectionHeaderIconButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final bool isDisabled = widget.onTap == null;
    final isFavoriteOrContextAction = const <IconData>[
      Icons.favorite,
      Icons.favorite_outlined,
      Icons.favorite_border,
      Icons.favorite_border_outlined,
      Icons.more_vert,
      Icons.more_vert_outlined,
    ].contains(widget.icon);
    final bool enableHoverAndTooltip = switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia => false,
      _ => true,
    };

    final Widget buttonCore = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: widget.onTap,
        splashColor: colors.selection,
        hoverColor: isFavoriteOrContextAction ? Colors.transparent : null,
        child: Opacity(
          opacity: isDisabled ? 0.4 : 1,
          child: Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _isHovered && !isDisabled && !isFavoriteOrContextAction
                  ? colors.hover
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: AnimatedScale(
              scale: _isHovered && !isDisabled
                  ? (isFavoriteOrContextAction ? 1.24 : 1.18)
                  : 1,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              child: Icon(
                widget.icon,
                size: widget.iconSize,
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );

    final Widget button = enableHoverAndTooltip
        ? MouseRegion(
            cursor: isDisabled
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: buttonCore,
          )
        : buttonCore;

    if (!enableHoverAndTooltip ||
        widget.tooltip == null ||
        widget.tooltip!.isEmpty) {
      return button;
    }
    return Tooltip(message: widget.tooltip!, child: button);
  }
}
