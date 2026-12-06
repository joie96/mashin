import 'package:flutter/material.dart';

import 'media_section_tv.dart';

class MediaRowSectionTv extends StatelessWidget {
  const MediaRowSectionTv({
    super.key,
    required this.title,
    required this.items,
  });

  final String title;
  final List<TvMediaTile> items;

  @override
  Widget build(BuildContext context) => TvMediaSection.builder(
    title: title,
    tileWidth: 152,
    shelfHeight: 160 + MediaQuery.textScalerOf(context).scale(36),
    itemCount: items.length,
    itemBuilder: (context, index) =>
        TvMediaCard(item: items[index], artworkSize: 136),
  );
}
