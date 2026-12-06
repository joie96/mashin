import 'package:flutter/material.dart';

import 'media_section_tv.dart';

class MediaSlideSectionTv extends StatelessWidget {
  const MediaSlideSectionTv({
    super.key,
    required this.title,
    required this.items,
    this.icon = Icons.auto_awesome_outlined,
  });

  final String title;
  final List<TvMediaTile> items;
  final IconData icon;

  @override
  Widget build(BuildContext context) => TvMediaSection.builder(
    title: title,
    tileWidth: 320,
    shelfHeight: TvMediaCard.heightFor(
      context,
      artworkSize: 80,
      maxDetailLines: 1,
    ),
    itemCount: items.length,
    itemBuilder: (context, index) => TvMediaCard(
      item: items[index],
      onOpen: openTvTrackContainer(items, index),
      artworkSize: 80,
      isHorizontal: true,
      maxDetailLines: 1,
      showsProviderOnArtwork: true,
      fallbackIcon: icon,
    ),
  );
}
