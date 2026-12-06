import 'package:flutter/material.dart';

import 'media_section_tv.dart';

class MediaRowSectionTv extends StatelessWidget {
  const MediaRowSectionTv({
    super.key,
    required this.title,
    required this.items,
    this.maxDetailLines = 2,
    this.wrapsTiles = false,
    this.trailingTile,
  });

  final String title;
  final List<TvMediaTile> items;
  final int maxDetailLines;
  final bool wrapsTiles;
  final Widget? trailingTile;

  @override
  Widget build(BuildContext context) => TvMediaSection.builder(
    title: title,
    tileWidth: 152,
    wrapsTiles: wrapsTiles,
    shelfHeight: TvMediaCard.heightFor(
      context,
      artworkSize: 136,
      isHorizontal: false,
      maxDetailLines: maxDetailLines,
    ),
    itemCount: items.length + (trailingTile == null ? 0 : 1),
    itemBuilder: (context, index) => index == items.length
      ? trailingTile!
      : TvMediaCard(
            item: items[index],
            onOpen: openTvTrackContainer(items, index),
            artworkSize: 136,
            maxDetailLines: maxDetailLines,
            hasIdleBackground: false,
          ),
  );
}
