import 'media_section_header.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class MobileSectionHeader extends StatelessWidget {
  static const double _separatorGap = 16;
  static const double _playbackActionsWidth = 64;

  final String title;
  final int? itemCount;
  final bool showPlaybackActions;
  final VoidCallback? onPlayTap;
  final VoidCallback? onShuffleTap;
  final String shuffleTooltip;

  const MobileSectionHeader({
    super.key,
    required this.title,
    this.itemCount,
    required this.showPlaybackActions,
    required this.onPlayTap,
    required this.onShuffleTap,
    required this.shuffleTooltip,
  });

  @override
  Widget build(BuildContext context) {
    final TextStyle titleStyle =
        Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.normal,
        ) ??
        DefaultTextStyle.of(context).style;

    final double badgeWidth = _badgeWidth(context);
    final double badgeGap = itemCount == null ? 0 : 10;
    final double actionsWidth = showPlaybackActions
        ? _separatorGap + _playbackActionsWidth
        : 0;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Let Text lay out the title once, reserving room for the badge and
        // actions. Only the divider grows when the title is short.
        final double titleMaxWidth = math.max(
          0,
          constraints.maxWidth -
              badgeGap -
              badgeWidth -
              _separatorGap -
              actionsWidth,
        );
        return Row(
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: titleMaxWidth),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: titleStyle,
              ),
            ),
            if (itemCount != null) ...<Widget>[
              SizedBox(width: badgeGap),
              SectionCountBadge(count: itemCount!, compact: true),
            ],
            const SizedBox(width: _separatorGap),
            const Expanded(child: SectionHeaderDivider()),
            if (showPlaybackActions) ...<Widget>[
              const SizedBox(width: _separatorGap),
              SectionHeaderIconButton(
                icon: Icons.play_arrow,
                tooltip: 'Abspielen',
                onTap: onPlayTap,
              ),
              const SizedBox(width: 8),
              SectionHeaderIconButton(
                icon: Icons.shuffle,
                tooltip: shuffleTooltip,
                onTap: onShuffleTap,
              ),
            ],
          ],
        );
      },
    );
  }

  // The compact badge adds five pixels of padding and a border on each side.
  double _badgeWidth(BuildContext context) {
    if (itemCount == null) {
      return 0;
    }
    final TextStyle countStyle = DefaultTextStyle.of(
      context,
    ).style.merge(const TextStyle(fontWeight: FontWeight.bold, fontSize: 9.5));
    final width = TextPainter.computeWidth(
      text: TextSpan(text: '$itemCount', style: countStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    return width + 12;
  }
}
