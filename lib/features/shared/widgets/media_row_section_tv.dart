import 'package:flutter/material.dart';

import 'media_section_tv.dart';

class MediaRowSectionTv extends StatelessWidget {
  const MediaRowSectionTv({
    super.key,
    required this.title,
    required this.items,
    this.maxDetailLines = 2,
  });

  final String title;
  final List<TvMediaTile> items;
  final int maxDetailLines;

  @override
  Widget build(BuildContext context) => TvMediaSection.builder(
    title: title,
    tileWidth: 152,
    shelfHeight: TvMediaCard.heightFor(
      context,
      artworkSize: 136,
      isHorizontal: false,
      maxDetailLines: maxDetailLines,
    ),
    itemCount: items.length,
    itemBuilder: (context, index) => TvMediaCard(
      item: items[index],
      onOpen: openTvTrackContainer(items, index),
      artworkSize: 136,
      maxDetailLines: maxDetailLines,
      hasIdleBackground: false,
    ),
  );
}
