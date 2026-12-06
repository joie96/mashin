import 'package:flutter/material.dart';

import '../../core/core_bridge.dart';
import '../../core/core_models.dart';
import 'media_image.dart';
import 'media_section_tv.dart';
import 'media_table_section_tv.dart';

TvMediaTile Function(MediaItem) sessionMediaTileBuilder(
  BuildContext context,
  MashinCoreBridgeApi bridge,
) => (item) {
  final source = item.imageUriForSize(256);
  return TvMediaTile(
    title: item.name,
    artistBackdrop: switch (item) {
      Track(:final artists) => _artistBackdrop(artists.firstOrNull, bridge),
      Artist() => _artistBackdrop(item, bridge),
      _ => null,
    },
    isCircular: item is Artist,
    artwork: source == null
        ? null
        : MediaImage(
            source: source,
            fit: BoxFit.cover,
            fallback: const Icon(Icons.music_note_outlined),
          ),
    onOpen: () {
      if (item is Album) {
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => _AlbumTracksTv(album: item, bridge: bridge),
          ),
        );
      } else {
        _play(context, bridge, item);
      }
    },
  );
};

TvArtistBackdrop? _artistBackdrop(Artist? artist, MashinCoreBridgeApi bridge) {
  if (artist == null) return null;
  return (
    identity: (artist.provider, artist.itemId),
    load: () async {
      String? sourceFor(Artist artist, {required bool allowThumbnail}) {
        final images = artist.metadata?.images ?? const <MediaItemImage>[];
        final backdrop = images
            .where((image) => image.type == 'fanart')
            .firstOrNull;
        final image = backdrop ?? (allowThumbnail ? images.firstOrNull : null);
        return image?.getProxyPath(
          ownerUri: artist.uri,
          size: 1024,
          position: backdrop == null ? 0 : images.indexOf(backdrop),
        );
      }

      final wideImage = sourceFor(artist, allowThumbnail: false);
      if (wideImage != null) return wideImage;
      final fallback = sourceFor(artist, allowThumbnail: true);
      if (artist.itemId.isEmpty || artist.provider.isEmpty) return fallback;
      try {
        final details = await bridge.getArtist(artist.itemId, artist.provider);
        return sourceFor(details, allowThumbnail: true) ?? fallback;
      } catch (_) {
        return fallback;
      }
    },
  );
}

Future<void> _play(
  BuildContext context,
  MashinCoreBridgeApi bridge,
  MediaItem item,
) async {
  try {
    await bridge.queuePlayMedia([item]);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Wiedergabe konnte nicht gestartet werden.'),
        ),
      );
    }
  }
}

class _AlbumTracksTv extends StatefulWidget {
  const _AlbumTracksTv({required this.album, required this.bridge});

  final Album album;
  final MashinCoreBridgeApi bridge;

  @override
  State<_AlbumTracksTv> createState() => _AlbumTracksTvState();
}

class _AlbumTracksTvState extends State<_AlbumTracksTv> {
  late final _tracks = widget.bridge.getAlbumTracks(
    widget.album.itemId,
    widget.album.provider,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      minimum: const EdgeInsets.symmetric(horizontal: 40, vertical: 28),
      child: FutureBuilder<List<Track>>(
        future: _tracks,
        builder: (context, snapshot) => TvPage(
          title: widget.album.name,
          status: snapshot.hasError
              ? 'Titel konnten nicht geladen werden'
              : snapshot.connectionState == ConnectionState.waiting
              ? 'Wird geladen…'
              : null,
          sections: [
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                autofocus: true,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Zur Bibliothek'),
              ),
            ),
            MediaTableSectionTv(
              title: 'Titelliste',
              items: (snapshot.data ?? const <Track>[])
                  .map(sessionMediaTileBuilder(context, widget.bridge))
                  .toList(),
            ),
          ],
        ),
      ),
    ),
  );
}
