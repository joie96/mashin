import 'package:flutter/material.dart';

import 'media_section_tv.dart';

class MediaTableSectionTv extends StatelessWidget {
  const MediaTableSectionTv({
    super.key,
    required this.title,
    required this.items,
  });

  final String title;
  final List<TvMediaTile> items;

  @override
  Widget build(BuildContext context) => TvMediaSection.builder(
    title: title,
    tileWidth: 264,
    shelfHeight: 56,
    itemCount: items.length,
    itemBuilder: (context, index) => Row(
      spacing: 8,
      children: [
        SizedBox(
          width: 22,
          child: Text('${index + 1}', textAlign: TextAlign.center),
        ),
        Expanded(
          child: TvMediaCard(
            item: items[index],
            artworkSize: 36,
            isHorizontal: true,
            fallbackIcon: Icons.music_note,
          ),
        ),
      ],
    ),
  );
}
