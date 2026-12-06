import 'package:flutter/material.dart';

import 'media_section_tv.dart';

class MediaListSectionTv extends StatelessWidget {
  const MediaListSectionTv({
    super.key,
    required this.title,
    required this.items,
  });

  final String title;
  final List<TvMediaTile> items;

  @override
  Widget build(BuildContext context) => TvMediaSection.builder(
    title: title,
    tileWidth: 292,
    shelfHeight: 80,
    itemCount: items.length,
    itemBuilder: (context, index) =>
        TvMediaCard(item: items[index], isHorizontal: true),
  );
}
