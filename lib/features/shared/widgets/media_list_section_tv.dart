import 'package:flutter/material.dart';

import 'media_formatting.dart';
import 'media_section_tv.dart';

class MediaListSectionTv extends StatelessWidget {
  static const double _genreAccentWidth = 6;
  static const double _trackArtworkSize = 48;
  static const int _rowsPerColumn = 2;

  const MediaListSectionTv({
    super.key,
    required this.title,
    required this.items,
    this.isGenreList = false,
  });

  final String title;
  final List<TvMediaTile> items;
  final bool isGenreList;

  @override
  Widget build(BuildContext context) {
    final maxDetailLines = isGenreList ? 0 : 1;
    final tileHeight = TvMediaCard.heightFor(
      context,
      artworkSize: isGenreList ? 0 : _trackArtworkSize,
      maxDetailLines: maxDetailLines,
    );
    return TvMediaSection.builder(
      title: title,
      tileWidth: isGenreList ? 232 : 292,
      shelfHeight:
            tileHeight * _rowsPerColumn +
            TvMediaSection.rowSpacing * (_rowsPerColumn - 1),
          rowsPerColumn: _rowsPerColumn,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (!isGenreList) {
          return TvMediaCard(
            item: item,
            onOpen: openTvTrackContainer(items, index),
            artworkSize: _trackArtworkSize,
            isHorizontal: true,
            isListRow: true,
            maxDetailLines: maxDetailLines,
          );
        }

        return SizedBox(
          height: tileHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              TvMediaCard(
                item: item,
                leadingAccentWidth: _genreAccentWidth,
                isListRow: true,
                maxDetailLines: maxDetailLines,
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: _genreAccentWidth,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: accentColorFromText(item.title),
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
