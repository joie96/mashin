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
    tileWidth: 230,
    shelfHeight: 96,
    itemCount: items.length,
    itemBuilder: (context, index) => TvMediaCard(
      item: items[index],
      artworkSize: 80,
      isHorizontal: true,
      fallbackIcon: icon,
    ),
  );
}
