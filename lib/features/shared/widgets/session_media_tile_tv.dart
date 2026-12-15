import 'package:flutter/material.dart';

import '../../album/album_detail_page_tv.dart';
import '../../artist/artist_detail_page_tv.dart';
import '../../core/core_bridge.dart';
import '../../core/core_models.dart';
import '../../core/core_userdata.dart';
import '../../playlist/playlist_detail_page_tv.dart';
import '../context_menu/context_menu_controller.dart';
import '../selection/tv_section_selection.dart';
import 'media_formatting.dart';
import 'media_image.dart';
import 'media_item_provider_icon.dart';
import 'media_section_tv.dart';

TvMediaTile Function(MediaItem) sessionMediaTileBuilder(
  BuildContext context,
  MashinCoreBridgeApi bridge, {
  UserData? userDataController,
  Widget? Function(Playlist)? playlistCoverBuilder,
  TvSelectionActions? buildAdditionalSelectionActions,
}) => (item) {
  final customCover = item is Playlist ? playlistCoverBuilder?.call(item) : null;
  final source = customCover == null ? item.imageUriForSize(256) : null;
  final (subtitle, tertiary) = _mediaDetails(item);
  TvMediaTile buildDetailTile(BuildContext detailContext, MediaItem media) =>
      sessionMediaTileBuilder(
        detailContext,
        bridge,
        userDataController: userDataController,
        playlistCoverBuilder: playlistCoverBuilder,
      )(media);
  void openMedia(MediaItem media) {
    final Widget? detailPage = switch (media) {
      Artist() => ArtistDetailPageTv(
        artist: media,
        coreBridge: bridge,
        userDataController: userDataController,
        buildTile: buildDetailTile,
      ),
      Album() => AlbumDetailPageTv(
        album: media,
        coreBridge: bridge,
        userDataController: userDataController,
        buildTile: buildDetailTile,
      ),
      Playlist() => PlaylistDetailPageTv(
        playlist: media,
        coreBridge: bridge,
        userDataController: userDataController,
        buildTile: buildDetailTile,
        buildCover: playlistCoverBuilder,
      ),
      _ => null,
    };
    if (detailPage != null) {
      Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => detailPage));
    } else {
      _play(context, bridge, [media]);
    }
  }

  return TvMediaTile(
    title: item.name,
    mediaItem: item,
    onPlayTracks: item is Track
      ? (tracks) => _play(context, bridge, tracks)
      : null,
    buildSelectionActions: (items) => [
      ..._selectionActions(bridge, items, openMedia, userDataController),
      ...?buildAdditionalSelectionActions?.call(items),
    ],
    subtitle: subtitle,
    tertiary: tertiary,
    providerIcon: MediaItemProviderIcon(
      item: item,
      hitTargetSize: const Size.square(16),
      canChangeProvider: false,
    ),
    artistBackdrop: switch (item) {
      Track(:final artists) => tvArtistBackdrop(artists.firstOrNull, bridge),
      Artist() => tvArtistBackdrop(item, bridge),
      _ => null,
    },
    isCircular: item is Artist,
    artwork:
        customCover ??
        (source == null
            ? null
            : MediaImage(
                source: source,
                fit: BoxFit.cover,
                fallback: const Icon(Icons.music_note_outlined),
              )),
    onOpen: () => openMedia(item),
  );
};

List<ContextMenuAction> _selectionActions(
  MashinCoreBridgeApi bridge,
  List<MediaItem> items,
  void Function(MediaItem) openMedia,
  UserData? userData,
) {
  final playable = items.where((item) => item.canPlay).toList();
  return [
    for (final (label, icon, iconQuarterTurns, onSelected) in [
      ('Abspielen', Icons.play_arrow, 0, () => bridge.queuePlayMedia(playable)),
      (
        'Zufällig abspielen',
        Icons.shuffle_outlined,
        0,
        () => bridge.queuePlayMedia(playable, shuffle: true),
      ),
      (
        'Radio starten',
        Icons.radio_outlined,
        0,
        () => bridge.startRadio(playable),
      ),
      (
        'Als Nächstes spielen',
        Icons.keyboard_return,
        2,
        () => bridge.queuePlayMedia(playable, option: QueueOption.next),
      ),
      (
        'Als Letztes spielen',
        Icons.last_page,
        0,
        () => bridge.queuePlayMedia(playable, option: QueueOption.add),
      ),
    ])
      if (icon != Icons.shuffle_outlined || items.any((item) => item is! Track))
        ContextMenuAction(
          label: label,
          icon: icon,
          iconQuarterTurns: iconQuarterTurns,
          isEnabled: playable.isNotEmpty,
          onSelected: onSelected,
        ),
    ...tvMediaContextActions(items, openMedia, userData),
  ];
}

List<ContextMenuAction> tvMediaContextActions(
  List<MediaItem> items,
  void Function(MediaItem) openMedia,
  UserData? userData,
) {
  final selected = items.length == 1 ? items.single : null;
  final artist = switch (selected) {
    Track(:final artists) || Album(:final artists) => artists
      .where(
        (artist) =>
          artist.itemId.trim().isNotEmpty &&
          artist.provider.trim().isNotEmpty,
      )
      .firstOrNull,
    Artist() => selected,
    _ => null,
  };
  final album = switch (selected) {
    Track(:final album) => album,
    Album() => selected,
    _ => null,
  };
  final tracks = items.whereType<Track>().toList();
  final editablePlaylists = userData?.playlists.where(
    (playlist) => playlist.isEditable,
  );
  final isFavorite = userData != null && items.every(userData.isFavorite);
  return [
    if (artist != null || album != null || selected is Playlist)
      const ContextMenuAction.separator(),
    if (artist != null)
      ContextMenuAction(
        label: 'Künstler:in öffnen',
        icon: Icons.person_outline,
        onSelected: () => openMedia(artist),
      ),
    if (album != null)
      ContextMenuAction(
        label: 'Album öffnen',
        icon: Icons.album_outlined,
        onSelected: () => openMedia(album),
      ),
    if (selected is Playlist)
      ContextMenuAction(
        label: 'Wiedergabeliste öffnen',
        icon: Icons.queue_music_outlined,
        onSelected: () => openMedia(selected),
      ),
    if (userData != null) ...[
      const ContextMenuAction.separator(),
      if (tracks.isNotEmpty && editablePlaylists!.isNotEmpty)
        ContextMenuAction.submenu(
          label: 'Zu Wiedergabeliste hinzufügen',
          icon: Icons.playlist_add_outlined,
          children: [
            for (final playlist in editablePlaylists)
              ContextMenuAction(
                label: playlist.name,
                icon: Icons.playlist_play_outlined,
                onSelected: () =>
                    userData.addPlaylistTracks(playlist.itemId, tracks),
              ),
          ],
        ),
      ContextMenuAction(
        label: isFavorite
            ? 'Aus Favoriten entfernen'
            : 'Zu Favoriten hinzufügen',
        icon: isFavorite ? Icons.favorite : Icons.favorite_border_outlined,
        onSelected: () => userData.setFavorite(items, !isFavorite),
      ),
    ],
  ];
}

(String?, String?) _mediaDetails(MediaItem item) => switch (item) {
  Track(:final artists, :final album, :final duration) => (
    _detailText(artists.firstOrNull?.name),
    _detailText(album?.name) ??
        (duration > 0 ? formatDuration(duration) : null),
  ),
  Album(:final artists, :final year) => (
    _detailText(artists.firstOrNull?.name) ?? 'Album',
    year != null && year > 0 ? '$year' : null,
  ),
  Playlist(:final owner, :final isEditable) => (
    _detailText(owner) ?? 'Playlist',
    isEditable ? 'Bearbeitbar' : 'Schreibgeschützt',
  ),
  Artist(:final metadata) => (
    'Artist',
    _detailText(metadata?.genres.take(2).join(', ')),
  ),
  _ => (null, null),
};

String? _detailText(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}

TvArtistBackdrop? tvArtistBackdrop(Artist? artist, MashinCoreBridgeApi bridge) {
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
          size: 0,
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
  List<MediaItem> items,
) async {
  try {
    await bridge.queuePlayMedia(items);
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
