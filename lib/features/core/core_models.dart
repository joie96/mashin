import 'dart:async';
import 'dart:collection' show UnmodifiableListView;
import 'dart:convert';

import 'package:flutter/foundation.dart';

// Music Assistant media and playback enumerations.

enum MediaType {
  artist,
  album,
  track,
  playlist,
  radio,
  audiobook,
  podcast,
  podcastEpisode,
  folder,
  collection,
  announcement,
  flowStream,
  pluginSource,
  audioSource,
  soundEffect,
  genre,
  unknown,
}

enum AlbumType { album, single, live, soundtrack, compilation, ep, unknown }

enum RecommendationView { home, explore }

enum CatalogQueryKind {
  providerManifests,
  providerItem,
  artist,
  album,
  playlist,
  albumTracks,
  playlistTracks,
  artistAlbums,
  artistTopTracks,
  artistTracks,
  similarArtists,
  similarTracks,
  trackVersions,
  recommendationFolders,
  recommendationItems,
  recentlyPlayed,
  search,
  other,
}

enum CatalogLoadPhase { readingLocal, refreshing, ready, failed, invalidated }

enum CatalogReadKnowledge { unknown, partial, observedResponse }

enum CatalogFreshness { unknown, stale, fresh }

enum CatalogDataSource { cache, server }

class CatalogReadChange {
  const CatalogReadChange({
    required this.kind,
    required this.phase,
    required this.knowledge,
    required this.freshness,
    this.itemId,
    this.provider,
    this.limit,
    this.allowDynamicTracks,
    this.observedAt,
    this.error,
    this.source,
    this.cacheError,
    this.searchQuery,
    this.mediaType,
    this.isRefreshing = false,
    this.isServerComplete = false,
    this.isPersisting = false,
    this.isPersistenceComplete = false,
  });

  final CatalogQueryKind kind;
  final CatalogLoadPhase phase;
  final CatalogReadKnowledge knowledge;
  final CatalogFreshness freshness;
  final String? itemId;
  final String? provider;
  final int? limit;
  final bool? allowDynamicTracks;
  final int? observedAt;
  final String? error;
  final CatalogDataSource? source;
  final String? cacheError;
  final String? searchQuery;
  final MediaType? mediaType;
  final bool isRefreshing;
  bool get hasLoadError => phase == CatalogLoadPhase.failed;
  final bool isServerComplete;
  final bool isPersisting;
  final bool isPersistenceComplete;

  // Decode missing data as unknown state, never as a synthetic empty response.
  factory CatalogReadChange.fromJson(Map<String, dynamic> json) {
    final rawQuery = json['query'];
    final query = rawQuery is String
        ? <String, dynamic>{rawQuery: const <String, dynamic>{}}
        : Map<String, dynamic>.from(rawQuery as Map);
    if (query.length != 1) throw const FormatException('invalid catalog query');
    final arguments = Map<String, dynamic>.from(query.values.single as Map);
    final snapshot = Map<String, dynamic>.from(json['snapshot'] as Map);
    return CatalogReadChange(
      kind: CatalogQueryKind.values.firstWhere(
        (kind) => kind.name.toLowerCase() == query.keys.single.toLowerCase(),
        orElse: () => CatalogQueryKind.other,
      ),
      phase: switch (snapshot['phase']) {
        'reading_local' => CatalogLoadPhase.readingLocal,
        'refreshing' => CatalogLoadPhase.refreshing,
        'ready' => CatalogLoadPhase.ready,
        'failed' => CatalogLoadPhase.failed,
        'invalidated' => CatalogLoadPhase.invalidated,
        _ => throw const FormatException('invalid catalog phase'),
      },
      knowledge: switch (snapshot['knowledge']) {
        'unknown' => CatalogReadKnowledge.unknown,
        'partial' => CatalogReadKnowledge.partial,
        'observed_response' => CatalogReadKnowledge.observedResponse,
        _ => throw const FormatException('invalid catalog knowledge'),
      },
      freshness: CatalogFreshness.values.byName(
        snapshot['freshness'] as String,
      ),
      itemId: arguments['item_id'] as String?,
      provider: arguments['provider'] as String?,
      limit: arguments['limit'] as int?,
      allowDynamicTracks: arguments['allow_dynamic_tracks'] as bool?,
      observedAt: snapshot['observed_at'] as int?,
      error: snapshot['error'] as String?,
      source: switch (snapshot['source']) {
        null => null,
        'cache' => CatalogDataSource.cache,
        'server' => CatalogDataSource.server,
        _ => throw const FormatException('invalid catalog data source'),
      },
      cacheError: snapshot['cache_error'] as String?,
      isRefreshing: snapshot['is_refreshing'] == true,
      isServerComplete: snapshot['is_server_complete'] == true,
      isPersisting: snapshot['is_persisting'] == true,
      isPersistenceComplete: snapshot['is_persistence_complete'] == true,
      searchQuery: arguments['query'] as String?,
      mediaType: MediaType.values
          .where((type) => type.name == arguments['media_type'])
          .firstOrNull,
    );
  }

  bool matches(CatalogQueryKind expected, String itemId, String provider) =>
      kind == expected && this.itemId == itemId && this.provider == provider;
}

class CatalogUpdate {
  const CatalogUpdate({
    required this.kind,
    this.itemId,
    this.provider,
    this.searchQuery,
    this.mediaType,
    this.limit,
    this.allowDynamicTracks,
    this.allowLookup,
    this.item,
    this.tracks = const <Track>[],
    this.albums = const <Album>[],
    this.artists = const <Artist>[],
    this.searchResults,
    this.providerManifests = const <ProviderManifest>[],
  });

  final CatalogQueryKind kind;
  final String? itemId;
  final String? provider;
  final String? searchQuery;
  final MediaType? mediaType;
  final int? limit;
  final bool? allowDynamicTracks;
  final bool? allowLookup;
  final MediaItem? item;
  final List<Track> tracks;
  final List<Album> albums;
  final List<Artist> artists;
  final SearchResults? searchResults;
  final List<ProviderManifest> providerManifests;

  // Native query identities are independent of the canonical identities in results.
  factory CatalogUpdate.fromJson(Map<String, dynamic> json) {
    final rawQuery = json['query'];
    final query = rawQuery is String
        ? <String, dynamic>{rawQuery: const <String, dynamic>{}}
        : Map<String, dynamic>.from(rawQuery as Map);
    final value = Map<String, dynamic>.from(json['value'] as Map);
    if (query.length != 1 || value.length != 1) {
      throw const FormatException('invalid catalog update');
    }
    final queryName = query.keys.single;
    final arguments = Map<String, dynamic>.from(query.values.single as Map);
    final kind = CatalogQueryKind.values.firstWhere(
      (kind) => kind.name.toLowerCase() == queryName.toLowerCase(),
      orElse: () => CatalogQueryKind.other,
    );
    final resultKind = value.keys.single;
    final result = value.values.single;
    List<T> decodeList<T>(T Function(Map<String, dynamic>) decode) =>
        (result as List)
            .map((entry) => decode(Map<String, dynamic>.from(entry as Map)))
            .toList(growable: false);
    return CatalogUpdate(
      kind: kind,
      itemId: arguments['item_id'] as String?,
      provider: arguments['provider'] as String?,
      searchQuery: arguments['query'] as String?,
      limit: arguments['limit'] as int?,
      allowDynamicTracks: arguments['allow_dynamic_tracks'] as bool?,
      allowLookup: arguments['allow_lookup'] as bool?,
      mediaType: MediaType.values
          .where((type) => type.name == arguments['media_type'])
          .firstOrNull,
      item: switch (resultKind) {
        'Item' => mediaItemFromJson(Map<String, dynamic>.from(result as Map)),
        'Artist' => Artist.fromJson(Map<String, dynamic>.from(result as Map)),
        'Album' => Album.fromJson(Map<String, dynamic>.from(result as Map)),
        'Playlist' => Playlist.fromJson(
          Map<String, dynamic>.from(result as Map),
        ),
        _ => null,
      },
      tracks: resultKind == 'Tracks'
          ? decodeList(Track.fromJson)
          : const <Track>[],
      albums: resultKind == 'Albums'
          ? decodeList(Album.fromJson)
          : const <Album>[],
      artists: resultKind == 'Artists'
          ? decodeList(Artist.fromJson)
          : const <Artist>[],
      searchResults: resultKind == 'Search'
          ? SearchResults.fromJson(Map<String, dynamic>.from(result as Map))
          : null,
      providerManifests: resultKind == 'ProviderManifests'
          ? decodeList(ProviderManifest.fromJson)
          : const <ProviderManifest>[],
    );
  }

  bool matches(CatalogQueryKind expected, String itemId, String provider) =>
      kind == expected && this.itemId == itemId && this.provider == provider;
}

enum ContentType { pcm, opus, flac, mp3, aac, wav, ogg, unknown }

enum QueueOption { play, replace, next, replaceNext, add }

enum RepeatMode { off, one, all }

enum LogLevelPreference {
  trace,
  debug,
  info,
  warn,
  error;

  static LogLevelPreference parse(String value) {
    return switch (value.trim().toLowerCase()) {
      'trace' => LogLevelPreference.trace,
      'debug' => LogLevelPreference.debug,
      'info' => LogLevelPreference.info,
      'warn' || 'warning' => LogLevelPreference.warn,
      'error' => LogLevelPreference.error,
      _ => LogLevelPreference.info,
    };
  }
}

enum PlayState {
  uninitialized,
  idle,
  buffering,
  playing,
  paused,
  seeking,
  error,
  unknown,
}

// Media JSON conversion and Music Assistant command serialization.

MediaType mediaTypeFromJson(String? value) {
  switch ((value ?? '').trim().toLowerCase()) {
    case 'artist':
      return MediaType.artist;
    case 'album':
      return MediaType.album;
    case 'track':
      return MediaType.track;
    case 'playlist':
      return MediaType.playlist;
    case 'radio':
      return MediaType.radio;
    case 'audiobook':
      return MediaType.audiobook;
    case 'podcast':
      return MediaType.podcast;
    case 'podcast_episode':
      return MediaType.podcastEpisode;
    case 'folder':
      return MediaType.folder;
    case 'collection':
      return MediaType.collection;
    case 'announcement':
      return MediaType.announcement;
    case 'flow_stream':
      return MediaType.flowStream;
    case 'plugin_source':
      return MediaType.pluginSource;
    case 'audio_source':
      return MediaType.audioSource;
    case 'sound_effect':
      return MediaType.soundEffect;
    case 'genre':
      return MediaType.genre;
    default:
      return MediaType.unknown;
  }
}

String mediaTypeToJson(MediaType value) {
  switch (value) {
    case MediaType.podcastEpisode:
      return 'podcast_episode';
    case MediaType.flowStream:
      return 'flow_stream';
    case MediaType.pluginSource:
      return 'plugin_source';
    case MediaType.audioSource:
      return 'audio_source';
    case MediaType.soundEffect:
      return 'sound_effect';
    default:
      return value.name;
  }
}

RepeatMode? repeatModeFromJson(String? value) {
  switch ((value ?? '').trim().toLowerCase()) {
    case 'off':
      return RepeatMode.off;
    case 'one':
      return RepeatMode.one;
    case 'all':
      return RepeatMode.all;
    default:
      return null;
  }
}

ContentType _contentTypeFromJson(String? value) {
  return ContentType.values.firstWhere(
    (ContentType type) => type.name == (value ?? '').trim().toLowerCase(),
    orElse: () => ContentType.unknown,
  );
}

AlbumType _albumTypeFromJson(String? value) {
  return AlbumType.values.firstWhere(
    (AlbumType type) => type.name == (value ?? '').trim().toLowerCase(),
    orElse: () => AlbumType.unknown,
  );
}

List<List<String>> _stringPairsFromJson(Object? value) {
  return (value as List?)
          ?.whereType<List>()
          .map((List pair) => pair.whereType<String>().toList(growable: false))
          .toList(growable: false) ??
      const <List<String>>[];
}

List<Track> tracksFromJson(Object? decoded) {
  if (decoded is! List) {
    throw const FormatException('tracks must be a list');
  }
  return decoded
      .whereType<Map<String, dynamic>>()
      .map(Track.fromJson)
      .toList(growable: false);
}

MediaItem mediaItemFromJson(Map<String, dynamic> json) {
  switch (mediaTypeFromJson(json['media_type'] as String?)) {
    case MediaType.artist:
      return Artist.fromJson(json);
    case MediaType.album:
      return Album.fromJson(json);
    case MediaType.track:
      return Track.fromJson(json);
    case MediaType.playlist:
      return Playlist.fromJson(json);
    case MediaType.radio:
      return Radio.fromJson(json);
    case MediaType.audiobook:
      return Audiobook.fromJson(json);
    case MediaType.podcast:
      return Podcast.fromJson(json);
    case MediaType.podcastEpisode:
      return PodcastEpisode.fromJson(json);
    case MediaType.folder:
    case MediaType.collection:
    case MediaType.announcement:
    case MediaType.flowStream:
    case MediaType.pluginSource:
    case MediaType.audioSource:
    case MediaType.soundEffect:
    case MediaType.genre:
      return GenericMediaItem.fromJson(json);
    default:
      throw FormatException(
        'Unknown Music Assistant media type: ${json['media_type']}',
      );
  }
}

// Compare normalized model fields, not object identity or raw response shape.
bool hasSameMediaContent(MediaItem? previous, MediaItem? incoming) {
  if (identical(previous, incoming)) return true;
  if (previous == null || incoming == null) return false;
  if ((
        previous.runtimeType,
        previous.itemId,
        previous.provider,
        previous.name.trim().isEmpty ? previous.itemId : previous.name,
        previous.version,
        previous.sortName,
        previous.uri,
        previous.isPlayable,
        previous.available,
        previous.mediaType,
        previous.favorite,
        previous.position,
        previous.dateAdded,
      ) !=
      (
        incoming.runtimeType,
        incoming.itemId,
        incoming.provider,
        incoming.name.trim().isEmpty ? incoming.itemId : incoming.name,
        incoming.version,
        incoming.sortName,
        incoming.uri,
        incoming.isPlayable,
        incoming.available,
        incoming.mediaType,
        incoming.favorite,
        incoming.position,
        incoming.dateAdded,
      )) {
    return false;
  }
  if (!_hasSameModelValue(previous.externalIds, incoming.externalIds) ||
      !_hasSameModelValue(
        previous.providerMappings,
        incoming.providerMappings,
      ) ||
      !_hasSameModelValue(previous.metadata, incoming.metadata)) {
    return false;
  }
  return switch ((previous, incoming)) {
    (Track previous, Track incoming) =>
      (previous.duration, previous.discNumber, previous.trackNumber) ==
              (incoming.duration, incoming.discNumber, incoming.trackNumber) &&
          hasSameMediaListContent(previous.artists, incoming.artists) &&
          hasSameMediaContent(previous.album, incoming.album) &&
          _hasSameModelValue(previous.image, incoming.image),
    (Album previous, Album incoming) =>
      (previous.isYearKnown, previous.year, previous.albumType) ==
              (incoming.isYearKnown, incoming.year, incoming.albumType) &&
          hasSameMediaListContent(previous.artists, incoming.artists),
    (Artist previous, Artist incoming) =>
      previous.artistType == incoming.artistType,
    (Playlist previous, Playlist incoming) =>
      (previous.owner, previous.isEditable, previous.isDynamic) ==
              (incoming.owner, incoming.isEditable, incoming.isDynamic) &&
          _hasSameModelValue(previous.access, incoming.access),
    (PodcastEpisode previous, PodcastEpisode incoming) =>
      (previous.duration, previous.resumePositionMs) ==
              (incoming.duration, incoming.resumePositionMs) &&
          hasSameMediaContent(previous.podcast, incoming.podcast),
    (Podcast previous, Podcast incoming) =>
      (previous.publisher, previous.totalEpisodes) ==
          (incoming.publisher, incoming.totalEpisodes),
    _ => true,
  };
}

bool hasSameMediaListContent(
  List<MediaItem> previous,
  List<MediaItem> incoming,
) {
  if (identical(previous, incoming)) return true;
  if (previous.length != incoming.length) return false;
  for (var index = 0; index < previous.length; index++) {
    if (!hasSameMediaContent(previous[index], incoming[index])) return false;
  }
  return true;
}

bool _hasSameModelValue(Object? previous, Object? incoming) {
  if (identical(previous, incoming) || previous == incoming) return true;
  if (previous is ProviderMapping && incoming is ProviderMapping) {
    return (
              previous.itemId,
              previous.providerDomain,
              previous.providerInstance,
              previous.available,
              previous.inLibrary,
              previous.isUnique,
              previous.url,
              previous.details,
            ) ==
            (
              incoming.itemId,
              incoming.providerDomain,
              incoming.providerInstance,
              incoming.available,
              incoming.inLibrary,
              incoming.isUnique,
              incoming.url,
              incoming.details,
            ) &&
        _hasSameModelValue(previous.audioFormat, incoming.audioFormat);
  }
  if (previous is AudioFormat && incoming is AudioFormat) {
    return (
          previous.contentType,
          previous.codecType,
          previous.sampleRate,
          previous.bitDepth,
          previous.channels,
          previous.outputFormatStr,
          previous.bitRate,
        ) ==
        (
          incoming.contentType,
          incoming.codecType,
          incoming.sampleRate,
          incoming.bitDepth,
          incoming.channels,
          incoming.outputFormatStr,
          incoming.bitRate,
        );
  }
  if (previous is MediaItemMetadata && incoming is MediaItemMetadata) {
    return (
              previous.description,
              previous.descriptionLanguage,
              previous.label,
              previous.popularity,
              previous.cacheChecksum,
              previous.explicit,
              previous.lyrics,
              previous.transcript,
            ) ==
            (
              incoming.description,
              incoming.descriptionLanguage,
              incoming.label,
              incoming.popularity,
              incoming.cacheChecksum,
              incoming.explicit,
              incoming.lyrics,
              incoming.transcript,
            ) &&
        _hasSameModelValue(previous.images, incoming.images) &&
        _hasSameModelValue(previous.genres, incoming.genres);
  }
  if (previous is MediaItemImage && incoming is MediaItemImage) {
    return (
          previous.type,
          previous.path,
          previous.provider,
          previous.remotelyAccessible,
          previous.proxyId,
          previous.cachedInline?.ownerUri,
          previous.cachedInline?.position,
          previous.cachedInline?.contentHash,
        ) ==
        (
          incoming.type,
          incoming.path,
          incoming.provider,
          incoming.remotelyAccessible,
          incoming.proxyId,
          incoming.cachedInline?.ownerUri,
          incoming.cachedInline?.position,
          incoming.cachedInline?.contentHash,
        );
  }
  if (previous is PlaylistAccess && incoming is PlaylistAccess) {
    return (previous.owner, previous.sharing, previous.collaborative) ==
            (incoming.owner, incoming.sharing, incoming.collaborative) &&
        _hasSameModelValue(previous.sharedUsers, incoming.sharedUsers);
  }
  if (previous is Map && incoming is Map) {
    return previous.length == incoming.length &&
        previous.keys.every(
          (key) =>
              incoming.containsKey(key) &&
              _hasSameModelValue(previous[key], incoming[key]),
        );
  }
  if (previous is List && incoming is List) {
    if (previous.length != incoming.length) return false;
    for (var index = 0; index < previous.length; index++) {
      if (!_hasSameModelValue(previous[index], incoming[index])) return false;
    }
    return true;
  }
  return false;
}

// Serialize in the chosen provider order without rebuilding the mapping payload.
Map<String, dynamic> createMusicAssistantMediaItemPayload(
  MediaItem mediaItem, {
  List<ProviderMapping>? providerMappings,
}) {
  final payload = <String, dynamic>{
    'item_id': mediaItem.itemId,
    'provider': mediaItem.provider,
    'name': mediaItem.name.trim().isEmpty ? mediaItem.itemId : mediaItem.name,
    'version': mediaItem.version,
    'sort_name': mediaItem.sortName,
    'uri': mediaItem.uri,
    'external_ids': mediaItem.externalIds,
    'is_playable': mediaItem.isPlayable,
    'available': mediaItem.available,
    'media_type': mediaTypeToJson(mediaItem.mediaType),
    'provider_mappings': (providerMappings ?? mediaItem.providerMappings)
        .map(
          (mapping) => <String, dynamic>{
            'item_id': mapping.itemId,
            'provider_domain': mapping.providerDomain,
            'provider_instance': mapping.providerInstance,
            'available': mapping.available,
            'in_library': mapping.inLibrary,
            'is_unique': mapping.isUnique,
            'audio_format': _createAudioFormatPayload(mapping.audioFormat),
            'url': mapping.url,
            'details': mapping.details,
          },
        )
        .toList(growable: false),
    'metadata': _createMusicAssistantMediaItemMetadataPayload(
      mediaItem.metadata,
    ),
    'favorite': mediaItem.favorite,
    'position': mediaItem.position,
    'date_added': mediaItem.dateAdded,
  };

  if (mediaItem is Track) {
    payload['duration'] = mediaItem.duration;
    payload['artists'] = mediaItem.artists
        .map(createMusicAssistantMediaItemPayload)
        .toList(growable: false);
    payload['album'] = mediaItem.album == null
        ? null
        : createMusicAssistantMediaItemPayload(mediaItem.album!);
    payload['image'] = _createMusicAssistantMediaItemImagePayload(
      mediaItem.image,
    );
    payload['disc_number'] = mediaItem.discNumber;
    payload['track_number'] = mediaItem.trackNumber;
  } else if (mediaItem is Album) {
    if (mediaItem.isYearKnown) payload['year'] = mediaItem.year;
    payload['album_type'] = mediaItem.albumType.name;
    payload['artists'] = mediaItem.artists
        .map(createMusicAssistantMediaItemPayload)
        .toList(growable: false);
  } else if (mediaItem is Artist) {
    payload['artist_type'] = mediaItem.artistType;
  } else if (mediaItem is PodcastEpisode) {
    payload['podcast'] = createMusicAssistantMediaItemPayload(
      mediaItem.podcast,
    );
    payload['duration'] = mediaItem.duration;
    payload['resume_position_ms'] = mediaItem.resumePositionMs;
  } else if (mediaItem is Podcast) {
    payload['publisher'] = mediaItem.publisher;
    payload['total_episodes'] = mediaItem.totalEpisodes;
  } else if (mediaItem is Playlist) {
    payload['owner'] = mediaItem.owner;
    payload['is_editable'] = mediaItem.isEditable;
    payload['is_dynamic'] = mediaItem.isDynamic;
    if (mediaItem.access != null) {
      payload['access'] = mediaItem.access!.toJson();
    }
  }

  return payload;
}

Map<String, dynamic>? _createMusicAssistantMediaItemImagePayload(
  MediaItemImage? image,
) {
  if (image == null) {
    return null;
  }

  return <String, dynamic>{
    'type': image.type,
    'path': image.path,
    'provider': image.provider,
    'remotely_accessible': image.remotelyAccessible,
    'proxy_id': image.proxyId,
  };
}

Map<String, dynamic>? _createMusicAssistantMediaItemMetadataPayload(
  MediaItemMetadata? metadata,
) {
  if (metadata == null) {
    return null;
  }

  return <String, dynamic>{
    'description': metadata.description,
    'description_language': metadata.descriptionLanguage,
    'images': metadata.images
        .map(_createMusicAssistantMediaItemImagePayload)
        .toList(growable: false),
    'genres': metadata.genres,
    'label': metadata.label,
    'popularity': metadata.popularity,
    'cache_checksum': metadata.cacheChecksum,
    'explicit': metadata.explicit,
    'lyrics': metadata.lyrics,
    'transcript': metadata.transcript,
  };
}

Map<String, dynamic>? _createAudioFormatPayload(AudioFormat? format) {
  if (format == null) {
    return null;
  }
  return <String, dynamic>{
    'content_type': format.contentType.name,
    'codec_type': format.codecType.name,
    'sample_rate': format.sampleRate,
    'bit_depth': format.bitDepth,
    'channels': format.channels,
    'output_format_str': format.outputFormatStr,
    'bit_rate': format.bitRate,
  };
}

// Canonical Music Assistant media domain models.

class MediaItem {
  final String itemId;
  final String provider;
  final String name;
  final String version;
  final String? sortName;
  final String? uri;
  final List<List<String>> externalIds;
  final bool isPlayable;
  final bool? available;
  final MediaType mediaType;
  final List<ProviderMapping> providerMappings;
  final MediaItemMetadata? metadata;
  final bool favorite;
  final int? position;
  final String? dateAdded;

  const MediaItem({
    required this.itemId,
    required this.provider,
    required this.name,
    required this.mediaType,
    required this.providerMappings,
    this.version = '',
    this.sortName,
    this.uri,
    this.externalIds = const <List<String>>[],
    this.isPlayable = true,
    this.available,
    this.metadata,
    this.favorite = false,
    this.position,
    this.dateAdded,
  });

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    return MediaItem(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Unbekannter Titel',
      version: (json['version'] as String?)?.trim() ?? '',
      sortName: (json['sort_name'] as String?)?.trim(),
      uri: (json['uri'] as String?)?.trim(),
      externalIds: _stringPairsFromJson(json['external_ids']),
      isPlayable: json['is_playable'] != false,
      available: json['available'] as bool?,
      mediaType: mediaTypeFromJson(json['media_type'] as String?),
      providerMappings:
          (json['provider_mappings'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ProviderMapping.fromJson)
              .toList() ??
          const <ProviderMapping>[],
      metadata: _metadataFromJson(json),
      favorite: json['favorite'] == true,
      position: (json['position'] as num?)?.toInt(),
      dateAdded: (json['date_added'] as String?)?.trim(),
    );
  }
}

class ProviderMapping {
  final String itemId;
  final String providerDomain;
  final String providerInstance;
  final bool available;
  final bool? inLibrary;
  final bool? isUnique;
  final AudioFormat? audioFormat;
  final String? url;
  final String? details;

  const ProviderMapping({
    required this.itemId,
    required this.providerDomain,
    required this.providerInstance,
    required this.available,
    this.inLibrary,
    this.isUnique,
    this.audioFormat,
    this.url,
    this.details,
  });

  factory ProviderMapping.fromJson(Map<String, dynamic> json) {
    return ProviderMapping(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      providerDomain: (json['provider_domain'] as String?)?.trim() ?? '',
      providerInstance: (json['provider_instance'] as String?)?.trim() ?? '',
      available: json['available'] != false,
      inLibrary: json['in_library'] as bool?,
      isUnique: json['is_unique'] as bool?,
      audioFormat: json['audio_format'] is Map<String, dynamic>
          ? AudioFormat.fromJson(json['audio_format'] as Map<String, dynamic>)
          : null,
      url: (json['url'] as String?)?.trim(),
      details: (json['details'] as String?)?.trim(),
    );
  }
}

extension MediaItemAvailability on MediaItem {
  bool get isAvailable =>
      available != false &&
      (providerMappings.isEmpty ||
          providerMappings.any((mapping) => mapping.available));

  bool get canPlay => isPlayable && isAvailable;
}

class AudioFormat {
  final ContentType contentType;
  final ContentType codecType;
  final int sampleRate;
  final int bitDepth;
  final int channels;
  final String outputFormatStr;
  final int? bitRate;

  const AudioFormat({
    this.contentType = ContentType.unknown,
    this.codecType = ContentType.unknown,
    this.sampleRate = 44100,
    this.bitDepth = 16,
    this.channels = 2,
    this.outputFormatStr = '',
    this.bitRate,
  });

  factory AudioFormat.fromJson(Map<String, dynamic> json) => AudioFormat(
    contentType: _contentTypeFromJson(json['content_type'] as String?),
    codecType: _contentTypeFromJson(json['codec_type'] as String?),
    sampleRate: (json['sample_rate'] as num?)?.toInt() ?? 44100,
    bitDepth: (json['bit_depth'] as num?)?.toInt() ?? 16,
    channels: (json['channels'] as num?)?.toInt() ?? 2,
    outputFormatStr: (json['output_format_str'] as String?)?.trim() ?? '',
    bitRate: (json['bit_rate'] as num?)?.toInt(),
  );
}

class ImageRequest {
  const ImageRequest({
    required this.image,
    this.ownerUri,
    this.position = 0,
    this.size = 512,
    this.providerIconRole,
    this.isBackground = false,
  });

  final MediaItemImage image;
  final String? ownerUri;
  final int position;
  final int size;
  final String? providerIconRole;
  final bool isBackground;

  factory ImageRequest.fromJson(Map<String, dynamic> json) => ImageRequest(
    image: MediaItemImage.fromJson(json['image'] as Map<String, dynamic>),
    ownerUri: json['ownerUri'] as String?,
    position: json['position'] as int,
    size: json['size'] as int,
    providerIconRole: json['providerIconRole'] as String?,
  );

  Map<String, Object?> toJson() {
    final path = _normalizedImagePath();
    return {
      'image': {
        'type': image.type,
        'path': path,
        'provider': image.provider,
        'remotely_accessible': image.remotelyAccessible,
        'proxy_id': image.proxyId,
        if (image.cachedInline != null)
          'cached_inline': image.cachedInline!.toJson(),
      },
      'ownerUri': ownerUri,
      'position': position,
      'size': size,
      'providerIconRole': providerIconRole,
    };
  }

  // Base64 payloads already match the native format. Inspect only the header
  // so serializing an embedded cover does not parse the entire image again.
  String _normalizedImagePath() {
    if (!image.path.startsWith('data:image/')) return image.path;
    const marker = ';base64';
    final comma = image.path.indexOf(',');
    if (comma >= marker.length &&
        image.path.startsWith(marker, comma - marker.length)) {
      return image.path;
    }
    try {
      final data = UriData.parse(image.path);
      return data.isBase64
          ? image.path
          : Uri.dataFromBytes(
              data.contentAsBytes(),
              mimeType: data.mimeType,
            ).toString();
    } on FormatException {
      return image.path;
    }
  }
}

class ImageReadSnapshot {
  const ImageReadSnapshot({
    this.bytes,
    this.cacheError,
    this.hasRefresh = false,
  });

  final Uint8List? bytes;
  final String? cacheError;
  final bool hasRefresh;

  factory ImageReadSnapshot.fromJson(Map<String, dynamic> json) =>
      ImageReadSnapshot(
        bytes: json['bytes'] == null
            ? null
            : json['bytes'] is Uint8List
            ? json['bytes'] as Uint8List
            : base64Decode(json['bytes'] as String),
        cacheError: json['cacheError'] as String?,
        hasRefresh: json['hasRefresh'] as bool,
      );
}

class CachedInlineImage {
  const CachedInlineImage({
    this.ownerUri,
    required this.position,
    this.contentHash,
  });

  final String? ownerUri;
  final int position;
  final String? contentHash;

  factory CachedInlineImage.fromJson(Map<String, dynamic> json) =>
      CachedInlineImage(
        ownerUri: json['owner_uri'] as String?,
        position: json['position'] as int,
        contentHash: json['content_hash'] as String?,
      );

  Map<String, Object?> toJson() => {
    'owner_uri': ownerUri,
    'position': position,
    if (contentHash != null) 'content_hash': contentHash,
  };
}

class MediaItemImage {
  static const List<int> _allowedSizes = <int>[0, 80, 160, 256, 512, 1024];
  static String _proxyBaseUrl = '';

  static String get currentBaseUrl => _proxyBaseUrl;
  static String? Function(MediaItem, int)? missingArtworkSource;
  static String? Function(ImageRequest)? cachedImageSource;

  final String type;
  final String path;
  final String provider;
  final bool remotelyAccessible;
  final String? proxyId;
  final CachedInlineImage? cachedInline;

  const MediaItemImage({
    required this.type,
    required this.path,
    required this.provider,
    required this.remotelyAccessible,
    this.proxyId,
    this.cachedInline,
  });

  factory MediaItemImage.fromJson(Map<String, dynamic> json) {
    return MediaItemImage(
      type: (json['type'] as String?)?.trim() ?? 'thumb',
      path: (json['path'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      remotelyAccessible: json['remotely_accessible'] == true,
      proxyId: (json['proxy_id'] as String?)?.trim(),
      cachedInline: json['cached_inline'] == null
          ? null
          : CachedInlineImage.fromJson(
              json['cached_inline'] as Map<String, dynamic>,
            ),
    );
  }

  static void configureProxyBaseUrl(String? baseUrl) {
    _proxyBaseUrl = (baseUrl ?? '').trim().replaceAll(RegExp(r'/+$'), '');
  }

  static int mapToAllowedSize(int requestedSize) {
    if (requestedSize <= 0) {
      return 0;
    }

    for (final allowed in _allowedSizes) {
      if (allowed > 0 && requestedSize <= allowed) {
        return allowed;
      }
    }

    return _allowedSizes.last;
  }

  String? getProxyPath({
    String? checksum,
    int? size,
    String? ownerUri,
    int position = 0,
  }) {
    final cachedSource = cachedImageSource;
    if (cachedSource != null) {
      return cachedSource(
        ImageRequest(
          image: this,
          ownerUri: ownerUri,
          position: position,
          size: mapToAllowedSize(size ?? 512),
        ),
      );
    }
    final id = proxyId?.trim() ?? '';
    final originalPath = path.trim();

    if (id.isEmpty || _proxyBaseUrl.isEmpty) {
      return originalPath.toLowerCase().startsWith('data:image/') ||
              originalPath.startsWith('<svg') ||
              originalPath.startsWith('<?xml')
          ? originalPath
          : null;
    }

    final query = <String>[];
    final normalizedChecksum = checksum?.trim() ?? '';
    if (normalizedChecksum.isNotEmpty) {
      query.add('checksum=${Uri.encodeQueryComponent(normalizedChecksum)}');
    }

    if (size != null && size > 0) {
      final mappedSize = mapToAllowedSize(size);
      if (mappedSize > 0) {
        query.add('size=$mappedSize');
      }
    }

    final qs = query.isEmpty ? '' : '?${query.join('&')}';
    return '$_proxyBaseUrl/imageproxy/${Uri.encodeComponent(id)}$qs';
  }

  // Only the configured server's proxy references may reach network image widgets.
  static bool isProxyUrl(String source) {
    if (_proxyBaseUrl.isEmpty) return false;
    final base = Uri.tryParse('$_proxyBaseUrl/imageproxy/');
    final uri = Uri.tryParse(source);
    if (base == null ||
        uri == null ||
        (base.scheme != 'http' && base.scheme != 'https') ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.origin != base.origin ||
        uri.userInfo != base.userInfo ||
        !uri.path.startsWith(base.path)) {
      return false;
    }
    final id = uri.path.substring(base.path.length);
    return id.isNotEmpty && !id.contains('/') && !uri.hasFragment;
  }
}

class MediaItemMetadata {
  final String? description;
  final String? descriptionLanguage;
  final List<MediaItemImage> images;
  final List<String> genres;
  final String? label;
  final int? popularity;
  final String? cacheChecksum;
  final bool? explicit;
  final String? lyrics;
  final String? transcript;

  const MediaItemMetadata({
    this.description,
    this.descriptionLanguage,
    required this.images,
    required this.genres,
    this.label,
    this.popularity,
    this.cacheChecksum,
    this.explicit,
    this.lyrics,
    this.transcript,
  });

  factory MediaItemMetadata.fromJson(Map<String, dynamic> json) {
    return MediaItemMetadata(
      description: (json['description'] as String?)?.trim(),
      descriptionLanguage: (json['description_language'] as String?)?.trim(),
      images:
          (json['images'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(MediaItemImage.fromJson)
              .toList() ??
          const <MediaItemImage>[],
      genres:
          (json['genres'] as List?)?.whereType<String>().toList() ??
          const <String>[],
      label: (json['label'] as String?)?.trim(),
      popularity: (json['popularity'] as num?)?.toInt(),
      cacheChecksum: (json['cache_checksum'] as String?)?.trim(),
      explicit: json['explicit'] as bool?,
      lyrics: (json['lyrics'] as String?)?.trim(),
      transcript: (json['transcript'] as String?)?.trim(),
    );
  }
}

MediaItemMetadata? _metadataFromJson(Map<String, dynamic> json) {
  final metadataJson = json['metadata'];
  final imageJson = json['image'];
  if (metadataJson is! Map<String, dynamic> &&
      imageJson is! Map<String, dynamic>) {
    return null;
  }
  final metadata = metadataJson is Map<String, dynamic>
      ? Map<String, dynamic>.from(metadataJson)
      : <String, dynamic>{};
  if ((metadata['images'] is! List || (metadata['images'] as List).isEmpty) &&
      imageJson is Map<String, dynamic>) {
    metadata['images'] = <Map<String, dynamic>>[imageJson];
  }
  return MediaItemMetadata.fromJson(metadata);
}

class Artist implements MediaItem {
  @override
  final String itemId;
  @override
  final String provider;
  @override
  final String name;
  @override
  final String version;
  @override
  final String? sortName;
  @override
  final String? uri;
  @override
  final List<List<String>> externalIds;
  @override
  final bool isPlayable;
  @override
  final bool? available;
  @override
  final List<ProviderMapping> providerMappings;
  @override
  final MediaItemMetadata? metadata;
  @override
  final bool favorite;
  @override
  final int? position;
  @override
  final String? dateAdded;
  final String? artistType;

  const Artist({
    required this.itemId,
    required this.provider,
    required this.name,
    this.version = '',
    this.sortName,
    this.uri,
    this.externalIds = const <List<String>>[],
    this.isPlayable = true,
    this.available,
    this.providerMappings = const <ProviderMapping>[],
    this.metadata,
    this.favorite = false,
    this.position,
    this.dateAdded,
    this.artistType,
  });

  @override
  MediaType get mediaType => MediaType.artist;

  MediaItemImage? get primaryImage {
    if (metadata == null || metadata!.images.isEmpty) {
      return null;
    }
    return metadata!.images.first;
  }

  String? get imageUri {
    final image = primaryImage;
    if (image == null) {
      return null;
    }
    return image.getProxyPath(checksum: metadata?.cacheChecksum, ownerUri: uri);
  }

  factory Artist.fromJson(Map<String, dynamic> json) {
    return Artist(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Unknown Artist',
      version: (json['version'] as String?)?.trim() ?? '',
      sortName: (json['sort_name'] as String?)?.trim(),
      uri: (json['uri'] as String?)?.trim(),
      externalIds: _stringPairsFromJson(json['external_ids']),
      isPlayable: json['is_playable'] != false,
      available: json['available'] as bool?,
      providerMappings:
          (json['provider_mappings'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ProviderMapping.fromJson)
              .toList() ??
          const <ProviderMapping>[],
      metadata: _metadataFromJson(json),
      favorite: json['favorite'] == true,
      position: (json['position'] as num?)?.toInt(),
      dateAdded: (json['date_added'] as String?)?.trim(),
      artistType: (json['artist_type'] as String?)?.trim(),
    );
  }
}

class Album implements MediaItem {
  @override
  final String itemId;
  @override
  final String provider;
  @override
  final String name;
  @override
  final String version;
  @override
  final String? sortName;
  @override
  final String? uri;
  @override
  final List<List<String>> externalIds;
  @override
  final bool isPlayable;
  @override
  final bool? available;
  final int? year;
  final bool isYearKnown;
  final AlbumType albumType;
  final List<Artist> artists;
  @override
  final List<ProviderMapping> providerMappings;
  @override
  final MediaItemMetadata? metadata;
  @override
  final bool favorite;
  @override
  final int? position;
  @override
  final String? dateAdded;

  const Album({
    required this.itemId,
    required this.provider,
    required this.name,
    required this.artists,
    this.version = '',
    this.sortName,
    this.uri,
    this.externalIds = const <List<String>>[],
    this.isPlayable = true,
    this.available,
    this.year,
    bool isYearKnown = false,
    this.albumType = AlbumType.unknown,
    this.providerMappings = const <ProviderMapping>[],
    this.metadata,
    this.favorite = false,
    this.position,
    this.dateAdded,
  }) : isYearKnown = isYearKnown || year != null;

  @override
  MediaType get mediaType => MediaType.album;

  MediaItemImage? get primaryImage {
    if (metadata == null || metadata!.images.isEmpty) {
      return null;
    }
    return metadata!.images.first;
  }

  String? get imageUri {
    final image = primaryImage;
    if (image == null) {
      return null;
    }
    return image.getProxyPath(checksum: metadata?.cacheChecksum, ownerUri: uri);
  }

  factory Album.fromJson(Map<String, dynamic> json) {
    return Album(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Unknown Album',
      version: (json['version'] as String?)?.trim() ?? '',
      sortName: (json['sort_name'] as String?)?.trim(),
      uri: (json['uri'] as String?)?.trim(),
      externalIds: _stringPairsFromJson(json['external_ids']),
      isPlayable: json['is_playable'] != false,
      available: json['available'] as bool?,
      year: (json['year'] as num?)?.toInt(),
      isYearKnown: json.containsKey('year'),
      albumType: _albumTypeFromJson(json['album_type'] as String?),
      artists:
          (json['artists'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Artist.fromJson)
              .toList() ??
          const <Artist>[],
      providerMappings:
          (json['provider_mappings'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ProviderMapping.fromJson)
              .toList() ??
          const <ProviderMapping>[],
      metadata: _metadataFromJson(json),
      favorite: json['favorite'] == true,
      position: (json['position'] as num?)?.toInt(),
      dateAdded: (json['date_added'] as String?)?.trim(),
    );
  }
}

class Track implements MediaItem {
  @override
  final String itemId;
  @override
  final String provider;
  @override
  final String name;
  @override
  final String version;
  @override
  final String? sortName;
  @override
  final String? uri;
  @override
  final List<List<String>> externalIds;
  @override
  final bool isPlayable;
  @override
  final bool? available;
  final int duration;
  final List<Artist> artists;
  final Album? album;
  final MediaItemImage? image;
  @override
  final List<ProviderMapping> providerMappings;
  @override
  final MediaItemMetadata? metadata;
  @override
  final bool favorite;
  @override
  final int? position;
  @override
  final String? dateAdded;
  final int discNumber;
  final int trackNumber;

  const Track({
    required this.itemId,
    required this.provider,
    required this.name,
    required this.duration,
    required this.artists,
    this.version = '',
    this.sortName,
    this.uri,
    this.externalIds = const <List<String>>[],
    this.isPlayable = true,
    this.available,
    this.album,
    this.image,
    this.providerMappings = const <ProviderMapping>[],
    this.metadata,
    this.favorite = false,
    this.position,
    this.dateAdded,
    this.discNumber = 0,
    this.trackNumber = 0,
  });

  @override
  MediaType get mediaType => MediaType.track;

  MediaItemImage? get primaryImage {
    final albumImage = album?.primaryImage;
    if (albumImage != null) {
      return albumImage;
    }

    final MediaItemImage? trackImage = image;
    if (trackImage != null) {
      return trackImage;
    }

    if (metadata == null || metadata!.images.isEmpty) {
      return null;
    }

    return metadata!.images.first;
  }

  String? get imageUri {
    final albumImage = album?.primaryImage;
    if (albumImage != null) {
      return albumImage.getProxyPath(
        checksum: album?.metadata?.cacheChecksum,
        ownerUri: album?.uri,
      );
    }

    final MediaItemImage? trackImage = image;
    if (trackImage != null) {
      return trackImage.getProxyPath(ownerUri: uri);
    }

    final MediaItemImage? metadataImage = primaryImage;
    if (metadataImage == null) {
      return null;
    }

    return metadataImage.getProxyPath(
      checksum: metadata?.cacheChecksum,
      ownerUri: uri,
    );
  }

  factory Track.fromJson(Map<String, dynamic> json) {
    final albumJson = json['album'];
    return Track(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Unknown Track',
      version: (json['version'] as String?)?.trim() ?? '',
      sortName: (json['sort_name'] as String?)?.trim(),
      uri: (json['uri'] as String?)?.trim(),
      externalIds: _stringPairsFromJson(json['external_ids']),
      isPlayable: json['is_playable'] != false,
      available: json['available'] as bool?,
      duration: (json['duration'] as num?)?.toInt() ?? 0,
      artists:
          (json['artists'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Artist.fromJson)
              .toList() ??
          const <Artist>[],
      album: albumJson is Map<String, dynamic>
          ? Album.fromJson(albumJson)
          : null,
      image: json['image'] is Map<String, dynamic>
          ? MediaItemImage.fromJson(json['image'] as Map<String, dynamic>)
          : null,
      providerMappings:
          (json['provider_mappings'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ProviderMapping.fromJson)
              .toList() ??
          const <ProviderMapping>[],
      metadata: _metadataFromJson(json),
      favorite: json['favorite'] == true,
      position: (json['position'] as num?)?.toInt(),
      dateAdded: (json['date_added'] as String?)?.trim(),
      discNumber: (json['disc_number'] as num?)?.toInt() ?? 0,
      trackNumber: (json['track_number'] as num?)?.toInt() ?? 0,
    );
  }
}

class Radio extends MediaItem {
  final int? duration;
  final bool isDynamic;

  Radio._(MediaItem media, {this.duration, this.isDynamic = false})
    : super(
        itemId: media.itemId,
        provider: media.provider,
        name: media.name,
        mediaType: MediaType.radio,
        providerMappings: media.providerMappings,
        version: media.version,
        sortName: media.sortName,
        uri: media.uri,
        externalIds: media.externalIds,
        isPlayable: media.isPlayable,
        available: media.available,
        metadata: media.metadata,
        favorite: media.favorite,
        position: media.position,
        dateAdded: media.dateAdded,
      );

  factory Radio.fromJson(Map<String, dynamic> json) => Radio._(
    MediaItem.fromJson(json),
    duration: (json['duration'] as num?)?.toInt(),
    isDynamic: json['is_dynamic'] == true,
  );
}

class Audiobook extends MediaItem {
  final int duration;
  final int? resumePositionMs;

  Audiobook._(MediaItem media, {required this.duration, this.resumePositionMs})
    : super(
        itemId: media.itemId,
        provider: media.provider,
        name: media.name,
        mediaType: MediaType.audiobook,
        providerMappings: media.providerMappings,
        version: media.version,
        sortName: media.sortName,
        uri: media.uri,
        externalIds: media.externalIds,
        isPlayable: media.isPlayable,
        available: media.available,
        metadata: media.metadata,
        favorite: media.favorite,
        position: media.position,
        dateAdded: media.dateAdded,
      );

  factory Audiobook.fromJson(Map<String, dynamic> json) => Audiobook._(
    MediaItem.fromJson(json),
    duration: (json['duration'] as num?)?.toInt() ?? 0,
    resumePositionMs: (json['resume_position_ms'] as num?)?.toInt(),
  );
}

class Podcast extends MediaItem {
  final String? publisher;
  final int? totalEpisodes;

  Podcast._(MediaItem media, {this.publisher, this.totalEpisodes})
    : super(
        itemId: media.itemId,
        provider: media.provider,
        name: media.name,
        mediaType: MediaType.podcast,
        providerMappings: media.providerMappings,
        version: media.version,
        sortName: media.sortName,
        uri: media.uri,
        externalIds: media.externalIds,
        isPlayable: media.isPlayable,
        available: media.available,
        metadata: media.metadata,
        favorite: media.favorite,
        position: media.position,
        dateAdded: media.dateAdded,
      );

  factory Podcast.fromJson(Map<String, dynamic> json) => Podcast._(
    MediaItem.fromJson(json),
    publisher: (json['publisher'] as String?)?.trim(),
    totalEpisodes: (json['total_episodes'] as num?)?.toInt(),
  );
}

class PodcastEpisode extends MediaItem {
  final Podcast podcast;
  final int duration;
  final int? resumePositionMs;

  PodcastEpisode._(
    MediaItem media, {
    required this.podcast,
    required this.duration,
    this.resumePositionMs,
  }) : super(
         itemId: media.itemId,
         provider: media.provider,
         name: media.name,
         mediaType: MediaType.podcastEpisode,
         providerMappings: media.providerMappings,
         version: media.version,
         sortName: media.sortName,
         uri: media.uri,
         externalIds: media.externalIds,
         isPlayable: media.isPlayable,
         available: media.available,
         metadata: media.metadata,
         favorite: media.favorite,
         position: media.position,
         dateAdded: media.dateAdded,
       );

  factory PodcastEpisode.fromJson(Map<String, dynamic> json) {
    final podcastJson = json['podcast'];
    if (podcastJson is! Map<String, dynamic>) {
      throw const FormatException(
        'Music Assistant podcast episode requires podcast',
      );
    }
    return PodcastEpisode._(
      MediaItem.fromJson(json),
      podcast: Podcast.fromJson(podcastJson),
      duration: (json['duration'] as num?)?.toInt() ?? 0,
      resumePositionMs: (json['resume_position_ms'] as num?)?.toInt(),
    );
  }
}

class GenericMediaItem extends MediaItem {
  final int? duration;

  GenericMediaItem._(MediaItem media, {this.duration})
    : super(
        itemId: media.itemId,
        provider: media.provider,
        name: media.name,
        mediaType: media.mediaType,
        providerMappings: media.providerMappings,
        version: media.version,
        sortName: media.sortName,
        uri: media.uri,
        externalIds: media.externalIds,
        isPlayable: media.isPlayable,
        available: media.available,
        metadata: media.metadata,
        favorite: media.favorite,
        position: media.position,
        dateAdded: media.dateAdded,
      );

  factory GenericMediaItem.fromJson(Map<String, dynamic> json) =>
      GenericMediaItem._(
        MediaItem.fromJson(json),
        duration: (json['duration'] as num?)?.toInt(),
      );
}

class BrowseFolder {
  final String itemId;
  final String provider;
  final String name;
  final String path;
  final MediaItemImage? image;

  const BrowseFolder({
    required this.itemId,
    required this.provider,
    required this.name,
    this.path = '',
    this.image,
  });

  factory BrowseFolder.fromJson(Map<String, dynamic> json) => BrowseFolder(
    itemId: (json['item_id'] as String?)?.trim() ?? '',
    provider: (json['provider'] as String?)?.trim() ?? '',
    name: (json['name'] as String?)?.trim() ?? '',
    path: (json['path'] as String?)?.trim() ?? '',
    image: json['image'] is Map<String, dynamic>
        ? MediaItemImage.fromJson(json['image'] as Map<String, dynamic>)
        : null,
  );
}

enum PlaylistSortField { title, artist, album, year, duration, random }

class PlaylistSort {
  const PlaylistSort({required this.field, this.isDescending = false});

  final PlaylistSortField field;
  final bool isDescending;

  Map<String, Object?> toJson() => <String, Object?>{
    'field': field.name,
    'isDescending': isDescending,
  };
}

class PlaylistAccess {
  final String? owner;
  final String sharing;
  final List<String> sharedUsers;
  final bool collaborative;

  const PlaylistAccess({
    required this.owner,
    required this.sharing,
    this.sharedUsers = const <String>[],
    this.collaborative = false,
  });

  factory PlaylistAccess.fromJson(Map<String, dynamic> json) => PlaylistAccess(
    owner: json['owner'] as String?,
    sharing: json['sharing'] as String,
    sharedUsers:
        (json['shared_users'] as List?)?.cast<String>() ?? const <String>[],
    collaborative: json['collaborative'] == true,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'owner': owner,
    'sharing': sharing,
    'shared_users': sharedUsers,
    'collaborative': collaborative,
  };
}

class Playlist implements MediaItem {
  @override
  final String itemId;
  @override
  final String provider;
  @override
  final String name;
  @override
  final String version;
  @override
  final String? sortName;
  @override
  final String? uri;
  @override
  final List<List<String>> externalIds;
  @override
  final bool isPlayable;
  @override
  final bool? available;
  final String? owner;
  final bool isEditable;
  final bool isDynamic;
  final PlaylistAccess? access;
  @override
  final List<ProviderMapping> providerMappings;
  @override
  final MediaItemMetadata? metadata;
  @override
  final bool favorite;
  @override
  final int? position;
  @override
  final String? dateAdded;

  const Playlist({
    required this.itemId,
    required this.provider,
    required this.name,
    required this.isEditable,
    this.version = '',
    this.sortName,
    this.uri,
    this.externalIds = const <List<String>>[],
    this.isPlayable = true,
    this.available,
    this.owner,
    this.isDynamic = false,
    this.access,
    this.providerMappings = const <ProviderMapping>[],
    this.metadata,
    this.favorite = false,
    this.position,
    this.dateAdded,
  });

  @override
  MediaType get mediaType => MediaType.playlist;

  static final _themedCoverPath = RegExp(r'^theme-v1-[a-f0-9]{64}\.png$');

  MediaItemImage? get primaryImage {
    if (metadata == null || metadata!.images.isEmpty) {
      return null;
    }
    return metadata!.images.first;
  }

  String? get imageUri => _imageSource();

  String? _imageSource({int? size}) {
    final image = primaryImage;
    if (image == null) return null;
    final source = image.getProxyPath(
      checksum: metadata?.cacheChecksum,
      size: size,
      ownerUri: uri,
    );
    if (source == null ||
        !source.startsWith('mashin-image:') ||
        image.remotelyAccessible ||
        !_themedCoverPath.hasMatch(image.path)) {
      return source;
    }
    final darkPath =
        '${image.path.substring(0, image.path.length - 4)}-dark.png';
    for (final (position, variant) in metadata!.images.indexed) {
      if (variant.path != darkPath ||
          variant.type != image.type ||
          variant.provider != image.provider ||
          variant.remotelyAccessible ||
          variant.proxyId?.isNotEmpty != true ||
          variant.proxyId == image.proxyId) {
        continue;
      }
      final darkSource = variant.getProxyPath(
        size: size,
        ownerUri: uri,
        position: position,
      );
      if (darkSource == null) return source;
      final lightUri = Uri.parse(source);
      return lightUri
          .replace(
            queryParameters: {
              ...lightUri.queryParameters,
              'theme-dark': darkSource,
            },
          )
          .toString();
    }
    return source;
  }

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final metadata = _metadataFromJson(json);

    return Playlist(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Unknown Playlist',
      version: (json['version'] as String?)?.trim() ?? '',
      sortName: (json['sort_name'] as String?)?.trim(),
      uri: (json['uri'] as String?)?.trim(),
      externalIds: _stringPairsFromJson(json['external_ids']),
      isPlayable: json['is_playable'] != false,
      available: json['available'] as bool?,
      owner: (json['owner'] as String?)?.trim(),
      isEditable: json['is_editable'] == true,
      isDynamic: json['is_dynamic'] == true,
      access: json['access'] is Map<String, dynamic>
          ? PlaylistAccess.fromJson(json['access'] as Map<String, dynamic>)
          : null,
      providerMappings:
          (json['provider_mappings'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ProviderMapping.fromJson)
              .toList() ??
          const <ProviderMapping>[],
      metadata: metadata,
      favorite: json['favorite'] == true,
      position: (json['position'] as num?)?.toInt(),
      dateAdded: (json['date_added'] as String?)?.trim(),
    );
  }
}

extension MediaItemImageSizing on MediaItem {
  String? imageUriForSize(int requestedSize) {
    final int normalizedSize = MediaItemImage.mapToAllowedSize(requestedSize);

    if (this is Track) {
      final Track track = this as Track;
      final MediaItemImage? albumImage = track.album?.primaryImage;
      if (albumImage != null) {
        return albumImage.getProxyPath(
          checksum: track.album?.metadata?.cacheChecksum,
          size: normalizedSize,
          ownerUri: track.album?.uri,
        );
      }

      final MediaItemImage? trackImage = track.image;
      if (trackImage != null) {
        return trackImage.getProxyPath(
          size: normalizedSize,
          ownerUri: track.uri,
        );
      }

      final MediaItemImage? metadataImage = track.primaryImage;
      if (metadataImage == null) {
        return MediaItemImage.missingArtworkSource?.call(this, normalizedSize);
      }

      return metadataImage.getProxyPath(
        checksum: track.metadata?.cacheChecksum,
        size: normalizedSize,
        ownerUri: track.uri,
      );
    }

    if (this is Album) {
      final Album album = this as Album;
      final MediaItemImage? image = album.primaryImage;
      if (image == null) {
        return MediaItemImage.missingArtworkSource?.call(this, normalizedSize);
      }

      return image.getProxyPath(
        checksum: album.metadata?.cacheChecksum,
        size: normalizedSize,
        ownerUri: album.uri,
      );
    }

    if (this is Artist) {
      final Artist artist = this as Artist;
      final MediaItemImage? image = artist.primaryImage;
      if (image == null) {
        return MediaItemImage.missingArtworkSource?.call(this, normalizedSize);
      }

      return image.getProxyPath(
        checksum: artist.metadata?.cacheChecksum,
        size: normalizedSize,
        ownerUri: artist.uri,
      );
    }

    if (this is Playlist) {
      final Playlist playlist = this as Playlist;
      if (playlist.primaryImage == null) {
        return MediaItemImage.missingArtworkSource?.call(this, normalizedSize);
      }
      return playlist._imageSource(size: normalizedSize);
    }

    final MediaItemMetadata? meta = metadata;
    final MediaItemImage? image = (meta == null || meta.images.isEmpty)
        ? null
        : meta.images.first;
    if (image == null) {
      return null;
    }

    return image.getProxyPath(
      checksum: meta?.cacheChecksum,
      size: normalizedSize,
      ownerUri: uri,
    );
  }
}

// Music Assistant queue and remote player domain models.

class QueueItem {
  final String queueId;
  final String queueItemId;
  final String name;
  final int? duration;
  final int? sortIndex;
  final bool? available;
  final MediaItem mediaItem;
  final int? originalIndex;
  final MediaItemImage? image;
  final String? streamProvider;

  const QueueItem({
    required this.queueItemId,
    required this.mediaItem,
    this.queueId = '',
    this.name = '',
    this.duration,
    this.sortIndex,
    this.available,
    this.originalIndex,
    this.image,
    this.streamProvider,
  });

  factory QueueItem.fromJson(Map<String, dynamic> json) {
    final mediaItemJson = json['media_item'];
    if (mediaItemJson is! Map<String, dynamic>) {
      throw const FormatException(
        'Music Assistant queue item requires media_item',
      );
    }
    return QueueItem(
      queueId: (json['queue_id'] as String?)?.trim() ?? '',
      queueItemId: (json['queue_item_id'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
      duration: (json['duration'] as num?)?.toInt(),
      sortIndex: (json['sort_index'] as num?)?.toInt(),
      available: json['available'] as bool?,
      mediaItem: mediaItemFromJson(mediaItemJson),
      originalIndex: (json['index'] as num?)?.toInt(),
      image: json['image'] is Map<String, dynamic>
          ? MediaItemImage.fromJson(json['image'] as Map<String, dynamic>)
          : null,
      streamProvider: json['streamdetails'] is Map<String, dynamic>
          ? (json['streamdetails']['provider'] as String?)?.trim()
          : null,
    );
  }

  // Resolve the playback source without changing the media item's identity.
  String get playbackProvider {
    final stream = streamProvider?.trim() ?? '';
    if (stream.isNotEmpty && stream != 'library') return stream;
    final direct = mediaItem.provider.trim();
    if (direct.isNotEmpty && direct != 'library') return direct;
    for (final mapping in mediaItem.providerMappings) {
      if (!mapping.available) continue;
      final instance = mapping.providerInstance.trim();
      if (instance.isNotEmpty && instance != 'library') return instance;
      final domain = mapping.providerDomain.trim();
      if (domain.isNotEmpty && domain != 'library') return domain;
    }
    return direct;
  }

  // Queue artwork is also supplied for media items without full metadata.
  String? imageUriForSize(int requestedSize) {
    return image?.getProxyPath(
          size: MediaItemImage.mapToAllowedSize(requestedSize),
          ownerUri: mediaItem.uri,
        ) ??
        mediaItem.imageUriForSize(requestedSize);
  }
}

/// Native snapshots own their items. A mode change can share the snapshot
/// across overlays without scanning it again or retaining an older queue.
final class _QueueSnapshotItems extends UnmodifiableListView<QueueItem> {
  _QueueSnapshotItems(Iterable<QueueItem> items)
    : super(items.toList(growable: false));

  late final int totalDurationSeconds = _queueDurationSeconds(this);
  List<int>? itemNumbers;
}

int _queueDurationSeconds(List<QueueItem> items) {
  var total = 0;
  for (final item in items) {
    final duration = item.duration ?? 0;
    if (duration > 0) total += duration;
  }
  return total;
}

extension QueueItemNumbering on List<QueueItem> {
  // Derive labels from this snapshot without changing its playback order.
  List<int> get normalizedItemNumbers {
    if (_isInPlaybackOrder) {
      return List<int>.generate(length, (index) => index + 1);
    }
    final orderedIndexes = List<int>.generate(length, (index) => index);
    orderedIndexes.sort((firstIndex, secondIndex) {
      final comparison = (this[firstIndex].sortIndex ?? firstIndex).compareTo(
        this[secondIndex].sortIndex ?? secondIndex,
      );
      return comparison != 0 ? comparison : firstIndex.compareTo(secondIndex);
    });
    final numbers = List<int>.filled(length, 0);
    for (var rank = 0; rank < orderedIndexes.length; rank++) {
      numbers[orderedIndexes[rank]] = rank + 1;
    }
    return numbers;
  }

  // Equal sort keys already have the required snapshot order.
  bool get _isInPlaybackOrder {
    if (length < 2) return true;
    var previous = first.sortIndex ?? 0;
    for (var index = 1; index < length; index++) {
      final current = this[index].sortIndex ?? index;
      if (current < previous) return false;
      previous = current;
    }
    return true;
  }
}

class QueueItemNumberCache {
  List<int> _sortKeys = const [];
  List<int> _numbers = const [];

  // Only owned snapshots can bypass comparison. Other lists may change in place.
  List<int> numbersFor(List<QueueItem> items) {
    if (items is _QueueSnapshotItems && items.itemNumbers != null) {
      return items.itemNumbers!;
    }
    if (!_hasSameOrder(items)) {
      _sortKeys = List<int>.generate(
        items.length,
        (index) => items[index].sortIndex ?? index,
        growable: false,
      );
      _numbers = List<int>.unmodifiable(items.normalizedItemNumbers);
    }
    if (items is _QueueSnapshotItems) items.itemNumbers = _numbers;
    return _numbers;
  }

  bool _hasSameOrder(List<QueueItem> items) {
    if (_sortKeys.length != items.length) return false;
    for (var index = 0; index < items.length; index++) {
      if (_sortKeys[index] != (items[index].sortIndex ?? index)) return false;
    }
    return true;
  }
}

extension QueueItemAvailability on QueueItem {
  bool get isAvailable => available ?? mediaItem.isAvailable;

  bool get canPlay => available ?? mediaItem.canPlay;
}

PlayState? _playbackStateFromJson(String? value) {
  switch ((value ?? '').trim().toLowerCase()) {
    case 'idle':
      return PlayState.idle;
    case 'playing':
      return PlayState.playing;
    case 'paused':
      return PlayState.paused;
    case 'buffering':
      return PlayState.buffering;
    case 'unknown':
      return PlayState.unknown;
    default:
      return null;
  }
}

class DeviceInfo {
  final String model;
  final String manufacturer;
  final String? softwareVersion;
  final String? modelId;
  final String? manufacturerId;

  const DeviceInfo({
    required this.model,
    required this.manufacturer,
    this.softwareVersion,
    this.modelId,
    this.manufacturerId,
  });

  factory DeviceInfo.fromJson(Map<String, dynamic> json) => DeviceInfo(
    model: (json['model'] as String?)?.trim() ?? '',
    manufacturer: (json['manufacturer'] as String?)?.trim() ?? '',
    softwareVersion: (json['software_version'] as String?)?.trim(),
    modelId: (json['model_id'] as String?)?.trim(),
    manufacturerId: (json['manufacturer_id'] as String?)?.trim(),
  );
}

class PlayerMedia {
  final String uri;
  final MediaType? mediaType;
  final String? title;
  final String? artist;
  final String? album;
  final String? imageUrl;
  final int? duration;
  final String? queueItemId;

  const PlayerMedia({
    required this.uri,
    this.mediaType,
    this.title,
    this.artist,
    this.album,
    this.imageUrl,
    this.duration,
    this.queueItemId,
  });

  factory PlayerMedia.fromJson(Map<String, dynamic> json) => PlayerMedia(
    uri: (json['uri'] as String?)?.trim() ?? '',
    mediaType: json['media_type'] is String
        ? mediaTypeFromJson(json['media_type'] as String)
        : null,
    title: (json['title'] as String?)?.trim(),
    artist: (json['artist'] as String?)?.trim(),
    album: (json['album'] as String?)?.trim(),
    imageUrl: (json['image_url'] as String?)?.trim(),
    duration: (json['duration'] as num?)?.toInt(),
    queueItemId: (json['queue_item_id'] as String?)?.trim(),
  );
}

class MusicAssistantOutputProtocol {
  final String outputProtocolId;
  final String name;
  final String protocolDomain;

  const MusicAssistantOutputProtocol({
    required this.outputProtocolId,
    this.name = '',
    this.protocolDomain = '',
  });

  factory MusicAssistantOutputProtocol.fromJson(Map<String, dynamic> json) =>
      MusicAssistantOutputProtocol(
        outputProtocolId: (json['output_protocol_id'] as String?)?.trim() ?? '',
        name: (json['name'] as String?)?.trim() ?? '',
        protocolDomain: (json['protocol_domain'] as String?)?.trim() ?? '',
      );
}

class MusicAssistantPlayer {
  final String playerId;
  final String provider;
  final String playerType;
  final String name;
  final bool available;
  final DeviceInfo deviceInfo;
  final PlayState playbackState;
  final double? elapsedTime;
  final bool? powered;
  final int? volumeLevel;
  final bool? volumeMuted;
  final String? activeSource;
  final PlayerMedia? currentMedia;
  final List<MusicAssistantOutputProtocol> outputProtocols;

  const MusicAssistantPlayer({
    required this.playerId,
    required this.provider,
    required this.playerType,
    required this.name,
    required this.available,
    required this.deviceInfo,
    this.playbackState = PlayState.idle,
    this.elapsedTime,
    this.volumeLevel,
    this.volumeMuted,
    this.powered,
    this.activeSource,
    this.currentMedia,
    this.outputProtocols = const <MusicAssistantOutputProtocol>[],
  });

  factory MusicAssistantPlayer.fromJson(Map<String, dynamic> json) {
    final deviceInfoJson = json['device_info'];
    return MusicAssistantPlayer(
      playerId: (json['player_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      playerType: (json['type'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? 'Unbekannter Player',
      available: json['available'] == true,
      deviceInfo: deviceInfoJson is Map<String, dynamic>
          ? DeviceInfo.fromJson(deviceInfoJson)
          : const DeviceInfo(model: '', manufacturer: ''),
      playbackState:
          _playbackStateFromJson(json['playback_state'] as String?) ??
          PlayState.idle,
      elapsedTime: (json['elapsed_time'] as num?)?.toDouble(),
      volumeLevel: (json['volume_level'] as num?)?.toInt(),
      volumeMuted: json['volume_muted'] as bool?,
      powered: json['powered'] as bool?,
      activeSource: (json['active_source'] as String?)?.trim(),
      currentMedia: json['current_media'] is Map<String, dynamic>
          ? PlayerMedia.fromJson(json['current_media'] as Map<String, dynamic>)
          : null,
      outputProtocols:
          (json['output_protocols'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(MusicAssistantOutputProtocol.fromJson)
              .toList(growable: false) ??
          const <MusicAssistantOutputProtocol>[],
    );
  }
}

// Music Assistant session, server, provider, and discovery models.

class MusicAssistantUser {
  final String userId;
  final String username;
  final String role;
  final bool enabled;
  final String? displayName;
  final String? avatarUrl;
  final List<String> providerFilter;
  final List<String> playerFilter;

  const MusicAssistantUser({
    required this.userId,
    required this.username,
    required this.role,
    this.enabled = false,
    this.displayName,
    this.avatarUrl,
    this.providerFilter = const <String>[],
    this.playerFilter = const <String>[],
  });

  factory MusicAssistantUser.fromJson(Map<String, dynamic> json) {
    return MusicAssistantUser(
      userId: (json['user_id'] as String?)?.trim() ?? '',
      username: (json['username'] as String?)?.trim() ?? '',
      role: (json['role'] as String?)?.trim() ?? '',
      enabled: json['enabled'] == true,
      displayName: (json['display_name'] as String?)?.trim(),
      avatarUrl: (json['avatar_url'] as String?)?.trim(),
      providerFilter:
          (json['provider_filter'] as List?)?.whereType<String>().toList() ??
          const <String>[],
      playerFilter:
          (json['player_filter'] as List?)?.whereType<String>().toList() ??
          const <String>[],
    );
  }
}

class MusicAssistantSession {
  final String serverUrl;
  final String accessToken;
  final String userId;
  final String username;

  const MusicAssistantSession({
    required this.serverUrl,
    required this.accessToken,
    required this.userId,
    required this.username,
  });

  factory MusicAssistantSession.fromJson(Map<String, dynamic> json) =>
      MusicAssistantSession(
        serverUrl: (json['server_url'] as String?)?.trim() ?? '',
        accessToken: (json['access_token'] as String?)?.trim() ?? '',
        userId: (json['user_id'] as String?)?.trim() ?? '',
        username: (json['username'] as String?)?.trim() ?? '',
      );
}

class ServerInfo {
  final String serverId;
  final String serverVersion;
  final int schemaVersion;
  final int minSupportedSchemaVersion;
  final String? name;
  final bool homeAssistantAddon;
  final bool onboardDone;

  const ServerInfo({
    required this.serverId,
    required this.serverVersion,
    required this.schemaVersion,
    required this.minSupportedSchemaVersion,
    this.name,
    this.homeAssistantAddon = false,
    this.onboardDone = false,
  });

  factory ServerInfo.fromJson(Map<String, dynamic> json) {
    return ServerInfo(
      serverId: (json['server_id'] as String?)?.trim() ?? '',
      serverVersion: (json['server_version'] as String?)?.trim() ?? '',
      schemaVersion: (json['schema_version'] as num?)?.toInt() ?? 0,
      minSupportedSchemaVersion:
          (json['min_supported_schema_version'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?)?.trim(),
      homeAssistantAddon: json['homeassistant_addon'] == true,
      onboardDone: json['onboard_done'] == true,
    );
  }
}

class ProviderManifest {
  final String domain;
  final String? name;
  final String? description;
  final String? icon;
  final String? iconSvg;
  final String? iconSvgDark;
  final String? iconSvgMonochrome;
  final List<String> iconImages;
  final String? type;
  final bool? builtin;
  final Map<String, dynamic> raw;

  const ProviderManifest({
    required this.domain,
    this.name,
    this.description,
    this.icon,
    this.iconSvg,
    this.iconSvgDark,
    this.iconSvgMonochrome,
    this.iconImages = const <String>[],
    this.type,
    this.builtin,
    required this.raw,
  });

  factory ProviderManifest.fromJson(Map<String, dynamic> json) {
    return ProviderManifest(
      domain: (json['domain'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim(),
      description: (json['description'] as String?)?.trim(),
      icon: (json['icon'] as String?)?.trim(),
      iconSvg: (json['icon_svg'] as String?)?.trim(),
      iconSvgDark: (json['icon_svg_dark'] as String?)?.trim(),
      iconSvgMonochrome: (json['icon_svg_monochrome'] as String?)?.trim(),
      iconImages:
          (json['icon_images'] as List?)
              ?.whereType<String>()
              .map((String value) => value.trim().toLowerCase())
              .where((String value) => value.isNotEmpty)
              .toList(growable: false) ??
          const <String>[],
      type: (json['type'] as String?)?.trim(),
      builtin: json['builtin'] as bool?,
      raw: Map<String, dynamic>.from(json),
    );
  }

  String? get preferredIconData => iconSvg?.trim() ?? icon?.trim();

  bool get hasDefaultIcon => iconImages.contains('default');
}

class ProviderManifestRegistry {
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static Future<String?> Function(String)? _loadIcon;
  static String Function(ImageRequest)? _createIconSource;
  static Expando<String> _iconSources = Expando<String>();
  static final Map<String, ProviderManifest> _byDomain =
      <String, ProviderManifest>{};

  // Session metadata lifecycle and registration.
  static void clear() {
    _loadIcon = null;
    _iconSources = Expando<String>();
    _byDomain.clear();
    changes.value++;
  }

  // Encoded image sources carry a session ID, even for unchanged manifests.
  static void configureIconSource(String Function(ImageRequest)? createSource) {
    _createIconSource = createSource;
    _iconSources = Expando<String>();
  }

  static void configureIconLoader(Future<String?> Function(String) loadIcon) {
    _loadIcon = loadIcon;
    changes.value++;
  }

  static void registerAll(Iterable<ProviderManifest> manifests) {
    var hasChanges = false;
    for (final manifest in manifests) {
      final key = manifest.domain.trim().toLowerCase();
      if (key.isEmpty) {
        continue;
      }
      if (!_sameManifest(_byDomain[key], manifest)) {
        _byDomain[key] = manifest;
        hasChanges = true;
      }
    }
    if (hasChanges) changes.value++;
  }

  static void replaceAll(Iterable<ProviderManifest> manifests) {
    final next = <String, ProviderManifest>{
      for (final manifest in manifests)
        if (manifest.domain.trim().isNotEmpty)
          manifest.domain.trim().toLowerCase(): manifest,
    };
    if (next.length == _byDomain.length &&
        next.entries.every(
          (entry) => _sameManifest(_byDomain[entry.key], entry.value),
        )) {
      return;
    }
    _byDomain
      ..clear()
      ..addAll(next);
    changes.value++;
  }

  static bool _sameManifest(
    ProviderManifest? previous,
    ProviderManifest incoming,
  ) =>
      previous != null &&
      (
            previous.domain,
            previous.name,
            previous.description,
            previous.icon,
            previous.iconSvg,
            previous.iconSvgDark,
            previous.iconSvgMonochrome,
            previous.type,
            previous.builtin,
          ) ==
          (
            incoming.domain,
            incoming.name,
            incoming.description,
            incoming.icon,
            incoming.iconSvg,
            incoming.iconSvgDark,
            incoming.iconSvgMonochrome,
            incoming.type,
            incoming.builtin,
          ) &&
      listEquals(previous.iconImages, incoming.iconImages);

  static void registerOne(ProviderManifest manifest) {
    registerAll(<ProviderManifest>[manifest]);
  }

  // Metadata queries and visible consumers' online icon reads.
  static ProviderManifest? getByProvider(String providerOrDomain) {
    final domain = _providerDomain(providerOrDomain);
    if (domain.isEmpty) {
      return null;
    }
    return _byDomain[domain];
  }

  static String? iconSourceForProvider(String providerOrDomain) {
    final manifest = getByProvider(providerOrDomain);
    if (manifest == null) return null;
    final source = _iconSources[manifest];
    if (source != null) return source;
    final data = manifest.preferredIconData;
    if (data == null || data.trim().isEmpty) {
      if (!manifest.hasDefaultIcon || _createIconSource == null) return null;
      return _iconSources[manifest] = _iconSource(
        manifest.domain,
        'default',
        '',
      );
    }
    return _iconSources[manifest] = _iconSource(
      manifest.domain,
      manifest.iconSvg != null ? 'icon_svg' : 'icon',
      data,
    );
  }

  static Future<String?> getProviderIconData(String providerOrDomain) async {
    final source = iconSourceForProvider(providerOrDomain);
    if (source != null) return source;
    final manifest = getByProvider(providerOrDomain);
    if (manifest == null || !manifest.hasDefaultIcon) return null;
    final data = await _loadIcon?.call(_providerDomain(providerOrDomain));
    return data == null ? null : _iconSource(manifest.domain, 'default', data);
  }

  // Provider icon requests use the same size and role for every visible row.
  static String _iconSource(String provider, String role, String data) =>
      _createIconSource?.call(
        ImageRequest(
          image: MediaItemImage(
            type: role,
            path: data,
            provider: provider,
            remotelyAccessible: false,
          ),
          providerIconRole: role,
          size: 80,
        ),
      ) ??
      data;

  static String _providerDomain(String providerOrDomain) {
    final value = providerOrDomain.trim().toLowerCase();
    if (value.isEmpty) {
      return '';
    }

    final domain = value.split('--').first.trim();
    return domain;
  }
}

class RecommendationSnapshot {
  const RecommendationSnapshot({
    this.revision = 0,
    this.folders = const [],
    this.isLoading = false,
    this.hasLoadError = false,
    this.delta,
  });

  final int revision;
  final List<RecommendationFolder> folders;
  final bool isLoading;

  final bool hasLoadError;
  final RecommendationDelta? delta;

  factory RecommendationSnapshot.fromJson(Map<String, dynamic> json) =>
      RecommendationSnapshot(
        revision: (json['revision'] as int?) ?? 0,
        folders: (json['folders'] as List)
            .map(
              (value) =>
                  RecommendationFolder.fromJson(value as Map<String, dynamic>),
            )
            .toList(growable: false),
        isLoading: json['is_loading'] as bool,
        hasLoadError: json['has_load_error'] as bool,
        delta: json['delta'] == null
            ? null
            : RecommendationDelta.fromJson(
                json['delta'] as Map<String, dynamic>,
              ),
      );

  RecommendationSnapshot applyTo(RecommendationSnapshot previous) {
    final update = delta;
    if (update == null) return this;
    if (update.revision != revision) {
      throw StateError(
        'Recommendation delta revision does not match its snapshot.',
      );
    }
    final byIdentity = <(String, String), RecommendationFolder>{
      for (final folder in previous.folders)
        (folder.provider, folder.itemId): folder,
      for (final folder in folders) (folder.provider, folder.itemId): folder,
    };
    if (update.order.toSet().length != update.order.length ||
        update.order.any((identity) => !byIdentity.containsKey(identity))) {
      throw StateError(
        'Recommendation delta has an incomplete folder inventory.',
      );
    }
    return RecommendationSnapshot(
      revision: revision,
      folders: [for (final identity in update.order) byIdentity[identity]!],
      isLoading: isLoading,
      hasLoadError: hasLoadError,
    );
  }

  bool isFolderLoading(String itemId) {
    final matches = folders.where((folder) => folder.itemId == itemId);
    return matches.isEmpty
        ? isLoading
        : matches.any((folder) => folder.isLoading);
  }

  bool hasFolderLoadError(String itemId) {
    final matches = folders.where((folder) => folder.itemId == itemId);
    return matches.isEmpty
        ? hasLoadError
        : matches.any((folder) => folder.hasLoadError);
  }
}

class RecommendationDelta {
  const RecommendationDelta({
    required this.revision,
    required this.sequence,
    required this.order,
  });

  final int revision;
  final int sequence;
  final List<(String, String)> order;

  factory RecommendationDelta.fromJson(Map<String, dynamic> json) =>
      RecommendationDelta(
        revision: json['revision'] as int,
        sequence: json['sequence'] as int,
        order: [
          for (final identity
              in (json['order'] as List).cast<Map<String, dynamic>>())
            (identity['provider'] as String, identity['item_id'] as String),
        ],
      );
}

/// A folder inventory read can refresh embedded items independently of item reads.
class RecommendationReadStatus {
  final _activeItems = <(String, String)>{};
  bool _isRefreshingInventory = false;

  // Only the current view's folder identities participate in its progress.
  bool get isRefreshing => _isRefreshingInventory || _activeItems.isNotEmpty;

  bool isFolderRefreshing(RecommendationSnapshot snapshot, String itemId) =>
      snapshot.folders.any(
        (folder) =>
            folder.itemId == itemId &&
            (_isRefreshingInventory ||
                _activeItems.contains((folder.provider, itemId))),
      );

  bool update(CatalogReadChange change, RecommendationSnapshot snapshot) {
    if (change.kind == CatalogQueryKind.recommendationFolders) {
      if (_isRefreshingInventory == change.isRefreshing) return false;
      _isRefreshingInventory = change.isRefreshing;
      return true;
    }
    if (change.kind != CatalogQueryKind.recommendationItems) return false;
    final identity = (change.provider ?? '', change.itemId ?? '');
    if (!change.isRefreshing) return _activeItems.remove(identity);
    return snapshot.folders.any(
          (folder) => (folder.provider, folder.itemId) == identity,
        ) &&
        _activeItems.add(identity);
  }

  // Replaced folders can cancel an item stream without a terminal event.
  bool clear() {
    if (!_isRefreshingInventory && _activeItems.isEmpty) return false;
    _isRefreshingInventory = false;
    _activeItems.clear();
    return true;
  }
}

class RecommendationFolder {
  final String itemId;
  final String provider;
  final String title;
  final String? subtitle;
  final List<MediaItem> items;
  final bool isLoading;
  final bool hasLoadError;
  final List<Track> playlistTracks;

  const RecommendationFolder({
    required this.itemId,
    required this.provider,
    required this.title,
    this.subtitle,
    required this.items,
    this.isLoading = false,
    this.hasLoadError = false,
    this.playlistTracks = const [],
  });

  factory RecommendationFolder.fromJson(Map<String, dynamic> json) {
    return RecommendationFolder(
      itemId: (json['item_id'] as String?)?.trim() ?? '',
      provider: (json['provider'] as String?)?.trim() ?? '',
      title:
          (json['title'] as String?)?.trim() ??
          (json['name'] as String?)?.trim() ??
          'Empfehlungen',
      subtitle:
          (json['subtitle'] as String?)?.trim() ??
          (json['description'] as String?)?.trim(),
      items:
          (json['items'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(mediaItemFromJson)
              .toList() ??
          const <MediaItem>[],
      isLoading: json['is_loading'] == true,
      hasLoadError: json['has_load_error'] == true,
      playlistTracks: (json['playlist_tracks'] as List? ?? const [])
          .map((value) => Track.fromJson(value as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}

class SearchResults {
  final List<Artist> artists;
  final List<Album> albums;
  final List<Track> tracks;
  final List<Playlist> playlists;
  final List<MediaItem> radio;

  const SearchResults({
    required this.artists,
    required this.albums,
    required this.tracks,
    required this.playlists,
    required this.radio,
  });

  factory SearchResults.fromJson(Map<String, dynamic> json) {
    return SearchResults(
      artists:
          (json['artists'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Artist.fromJson)
              .toList() ??
          const <Artist>[],
      albums:
          (json['albums'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Album.fromJson)
              .toList() ??
          const <Album>[],
      tracks:
          (json['tracks'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Track.fromJson)
              .toList() ??
          const <Track>[],
      playlists:
          (json['playlists'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Playlist.fromJson)
              .toList() ??
          const <Playlist>[],
      radio:
          (json['radio'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(mediaItemFromJson)
              .toList() ??
          const <MediaItem>[],
    );
  }
}

class BootstrapData {
  final ServerInfo serverInfo;
  final List<MusicAssistantPlayer> players;
  final List<MediaItem> recentlyPlayed;

  const BootstrapData({
    required this.serverInfo,
    required this.players,
    required this.recentlyPlayed,
  });
}

// Immutable Flutter contracts for versioned Rust media-session events and queries.
enum CoreConnectionState { offline, connecting, online, reconnecting }

enum PlaybackMode { local, remote }

// Media-session state contracts.

class MusicAssistantQueue {
  final String queueId;
  final bool active;
  final String displayName;
  final bool available;
  final List<QueueItem> items;
  final int itemCount;
  final int? currentIndex;
  final bool? shuffleEnabled;
  final RepeatMode? repeatMode;
  final bool? autoplayEnabled;
  final double? elapsedTime;
  final PlayState? state;
  final QueueItem? currentItem;
  final QueueItem? nextItem;
  final bool isDynamic;

  const MusicAssistantQueue({
    this.queueId = '',
    this.active = false,
    this.displayName = '',
    this.available = true,
    this.items = const <QueueItem>[],
    this.itemCount = 0,
    this.currentIndex,
    this.shuffleEnabled,
    this.repeatMode,
    this.autoplayEnabled,
    this.elapsedTime,
    this.state,
    this.currentItem,
    this.nextItem,
    this.isDynamic = false,
  });

  factory MusicAssistantQueue.fromJson(Map<String, dynamic> json) {
    final Object? itemsJson = json['items'];
    final List<QueueItem> items = itemsJson is List
        ? itemsJson
              .whereType<Map<String, dynamic>>()
              .map(QueueItem.fromJson)
              .toList(growable: false)
        : const <QueueItem>[];
    final currentItemJson = json['current_item'];
    final nextItemJson = json['next_item'];
    return MusicAssistantQueue(
      queueId: (json['queue_id'] as String?)?.trim() ?? '',
      active: json['active'] == true,
      displayName: (json['display_name'] as String?)?.trim() ?? '',
      available: json['available'] != false,
      items: items,
      itemCount: itemsJson is num ? itemsJson.toInt() : items.length,
      shuffleEnabled: json['shuffle_enabled'] as bool?,
      repeatMode: repeatModeFromJson(json['repeat_mode'] as String?),
      autoplayEnabled: json['autoplay_enabled'] as bool?,
      currentIndex: (json['current_index'] as num?)?.toInt(),
      elapsedTime: (json['elapsed_time'] as num?)?.toDouble(),
      state: _playbackStateFromJson(json['state'] as String?),
      currentItem: currentItemJson is Map<String, dynamic>
          ? QueueItem.fromJson(currentItemJson)
          : null,
      nextItem: nextItemJson is Map<String, dynamic>
          ? QueueItem.fromJson(nextItemJson)
          : null,
      isDynamic: json['is_dynamic'] == true,
    );
  }

  MusicAssistantQueue copyWith({
    String? queueId,
    bool clearQueueId = false,
    List<QueueItem>? items,
    int? currentIndex,
    bool clearCurrentIndex = false,
    bool? shuffleEnabled,
    bool clearShuffleEnabled = false,
    RepeatMode? repeatMode,
    bool clearRepeatMode = false,
    bool? autoplayEnabled,
    bool clearAutoplayEnabled = false,
  }) => MusicAssistantQueue(
    queueId: clearQueueId ? '' : (queueId ?? this.queueId),
    active: active,
    displayName: displayName,
    available: available,
    items: items ?? this.items,
    itemCount: itemCount,
    currentIndex: clearCurrentIndex
        ? null
        : (currentIndex ?? this.currentIndex),
    shuffleEnabled: clearShuffleEnabled
        ? null
        : (shuffleEnabled ?? this.shuffleEnabled),
    repeatMode: clearRepeatMode ? null : (repeatMode ?? this.repeatMode),
    autoplayEnabled: clearAutoplayEnabled
        ? null
        : (autoplayEnabled ?? this.autoplayEnabled),
    elapsedTime: elapsedTime,
    state: state,
    currentItem: currentItem,
    nextItem: nextItem,
    isDynamic: isDynamic,
  );
}

class Queue {
  final String queueId;
  final List<QueueItem> items;
  final int? currentIndex;
  final bool shuffleEnabled;
  final RepeatMode repeatMode;
  final bool autoplayEnabled;

  const Queue({
    this.queueId = '',
    this.items = const <QueueItem>[],
    this.currentIndex,
    this.shuffleEnabled = false,
    this.repeatMode = RepeatMode.off,
    this.autoplayEnabled = false,
  });

  factory Queue.fromJson(Map<String, dynamic> json) {
    final itemsJson = json['items'];
    return Queue(
      queueId: (json['queueId'] as String?)?.trim() ?? '',
      items: itemsJson is List
          ? _QueueSnapshotItems(
              itemsJson.whereType<Map<String, dynamic>>().map(
                QueueItem.fromJson,
              ),
            )
          : const <QueueItem>[],
      currentIndex: (json['currentIndex'] as num?)?.toInt(),
      shuffleEnabled: json['shuffleEnabled'] == true,
      repeatMode:
          repeatModeFromJson(
            (json['repeatMode'] as String?)?.trim() ?? 'off',
          ) ??
          RepeatMode.off,
      autoplayEnabled: json['autoplayEnabled'] == true,
    );
  }

  int get totalDurationSeconds => switch (items) {
    _QueueSnapshotItems snapshot => snapshot.totalDurationSeconds,
    _ => _queueDurationSeconds(items),
  };
}

class PlayerState {
  final PlaybackMode? activeMode;
  final CoreConnectionState connectionState;
  final PlayState playbackState;
  final String? currentQueueItemId;
  final int? currentIndex;
  final int? positionMillis;
  final int? durationMillis;
  final int? bufferedPositionMillis;
  final MediaItem? requestedMedia;
  final int volume;
  final bool muted;

  const PlayerState({
    this.activeMode,
    this.connectionState = CoreConnectionState.offline,
    this.playbackState = PlayState.uninitialized,
    this.currentQueueItemId,
    this.currentIndex,
    this.positionMillis,
    this.durationMillis,
    this.bufferedPositionMillis,
    this.requestedMedia,
    this.volume = 50,
    this.muted = false,
  });

  factory PlayerState.fromJson(Map<String, dynamic> json) {
    return PlayerState(
      activeMode: _parseOutputMode(json['activeMode']),
      connectionState: _parseConnectionState(json['connectionState']),
      playbackState: _parsePlaybackState(json['playbackState']),
      currentQueueItemId: (json['currentQueueItemId'] as String?)?.trim(),
      currentIndex: (json['currentIndex'] as num?)?.toInt(),
      positionMillis: _toClampedMillis(
        (json['positionMillis'] as num?)?.toDouble(),
      ),
      durationMillis: _toClampedMillis(
        (json['durationMillis'] as num?)?.toDouble(),
      ),
      bufferedPositionMillis: _toClampedMillis(
        (json['bufferedPositionMillis'] as num?)?.toDouble(),
      ),
      requestedMedia: json['requestedMedia'] is Map<String, dynamic>
          ? mediaItemFromJson(json['requestedMedia'] as Map<String, dynamic>)
          : null,
      volume: (json['volume'] as num?)?.toInt().clamp(0, 100) ?? 50,
      muted: json['muted'] == true,
    );
  }
}

class MediaSessionState {
  final Queue queue;
  final PlayerState playerState;

  const MediaSessionState({
    this.queue = const Queue(),
    this.playerState = const PlayerState(),
  });

  /// Displays the requested selection without changing the confirmed queue cursor.
  MediaItem? get displayedMedia {
    final requested = playerState.requestedMedia;
    if (requested != null) return requested;
    final index = queue.currentIndex;
    if (index == null || index < 0 || index >= queue.items.length) return null;
    return queue.items[index].mediaItem;
  }
}

class PreferredProvider {
  const PreferredProvider({
    required this.providerInstance,
    required this.providerDomain,
  });

  final String providerInstance;
  final String providerDomain;

  factory PreferredProvider.fromJson(Map<String, dynamic> json) =>
      PreferredProvider(
        providerInstance: json['providerInstance'] as String,
        providerDomain: json['providerDomain'] as String,
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'providerInstance': providerInstance,
    'providerDomain': providerDomain,
  };
}

class CacheUsage {
  const CacheUsage({required this.metadataBytes, required this.imageBytes});

  final int metadataBytes;
  final int imageBytes;

  factory CacheUsage.fromJson(Map<String, dynamic> json) {
    final metadataBytes = json['metadataBytes'];
    final imageBytes = json['imageBytes'];
    if (metadataBytes is! int ||
        imageBytes is! int ||
        metadataBytes < 0 ||
        imageBytes < 0) {
      throw const FormatException(
        'cache usage must contain nonnegative byte counts',
      );
    }
    return CacheUsage(metadataBytes: metadataBytes, imageBytes: imageBytes);
  }
}

enum ThemePreference { dark, light, system }

enum AccentColorMode { auto, manual }

@immutable
class AccentColorPreference {
  const AccentColorPreference({
    this.mode = AccentColorMode.auto,
    this.manualColor = 0xFFFF5A6F,
  });

  final AccentColorMode mode;
  final int manualColor;

  AccentColorPreference copyWith({AccentColorMode? mode, int? manualColor}) =>
      AccentColorPreference(
        mode: mode ?? this.mode,
        manualColor: manualColor ?? this.manualColor,
      );

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'manualColor': manualColor,
  };

  factory AccentColorPreference.fromJson(Map<String, dynamic> json) {
    final color = json['manualColor'] ?? 0xFFFF5A6F;
    if (color is! int || color < 0xFF000000 || color > 0xFFFFFFFF) {
      throw const FormatException('manual color must be opaque ARGB');
    }
    final mode = switch (json['mode']) {
      null || 'auto' => AccentColorMode.auto,
      'manual' => AccentColorMode.manual,
      _ => throw const FormatException('unknown accent color mode'),
    };
    return AccentColorPreference(mode: mode, manualColor: color);
  }

  @override
  bool operator ==(Object other) =>
      other is AccentColorPreference &&
      other.mode == mode &&
      other.manualColor == manualColor;

  @override
  int get hashCode => Object.hash(mode, manualColor);
}

class PlaybackDevice {
  const PlaybackDevice({
    required this.playerId,
    required this.name,
    required this.isAvailable,
  });

  final String playerId;
  final String name;
  final bool isAvailable;

  factory PlaybackDevice.fromJson(Map<String, dynamic> json) => PlaybackDevice(
    playerId: json['player_id'] as String,
    name: json['name'] as String,
    isAvailable: (json['available'] as bool) && json['enabled'] != false,
  );
}

class PlaybackDevices {
  const PlaybackDevices({
    required this.localName,
    required this.activeRemotePlayerId,
    required this.players,
  });

  final String localName;
  final String? activeRemotePlayerId;
  final List<PlaybackDevice> players;

  factory PlaybackDevices.fromJson(Map<String, dynamic> json) =>
      PlaybackDevices(
        localName: json['localName'] as String,
        activeRemotePlayerId: json['activeRemotePlayerId'] as String?,
        players: List<PlaybackDevice>.unmodifiable(
          (json['players'] as List).cast<Map<String, dynamic>>().map(
            PlaybackDevice.fromJson,
          ),
        ),
      );
}

class SessionSettingsUpdate {
  const SessionSettingsUpdate({
    required this.themePreference,
    required this.logLevel,
    this.selectedRemotePlayerIds = const [],
    this.accentColor = const AccentColorPreference(),
  });

  final ThemePreference? themePreference;
  final LogLevelPreference logLevel;
  final AccentColorPreference accentColor;

  final List<String> selectedRemotePlayerIds;

  SessionSettingsUpdate copyWith({
    ThemePreference? themePreference,
    LogLevelPreference? logLevel,
    List<String>? selectedRemotePlayerIds,
    AccentColorPreference? accentColor,
  }) => SessionSettingsUpdate(
    themePreference: themePreference ?? this.themePreference,
    logLevel: logLevel ?? this.logLevel,
    selectedRemotePlayerIds:
        selectedRemotePlayerIds ?? this.selectedRemotePlayerIds,
    accentColor: accentColor ?? this.accentColor,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'theme': themePreference?.name,
    'accentColor': accentColor.toJson(),
    'logLevel': logLevel.name,
    'selectedRemotePlayerIds': selectedRemotePlayerIds,
  };
}

class SessionSettings {
  const SessionSettings({
    required this.musicAssistantUrl,
    required this.username,
    required this.audioProfile,
    required this.themePreference,
    required this.logLevel,
    this.selectedRemotePlayerIds = const [],
    this.preferredProvider,
    this.accentColor = const AccentColorPreference(),
  });

  final String musicAssistantUrl;
  final String? username;
  final String audioProfile;
  final ThemePreference? themePreference;
  final LogLevelPreference logLevel;
  final PreferredProvider? preferredProvider;
  final AccentColorPreference accentColor;
  final List<String> selectedRemotePlayerIds;

  factory SessionSettings.fromJson(Map<String, dynamic> json) {
    return SessionSettings(
      musicAssistantUrl: json['musicAssistantUrl'] as String? ?? '',
      username: json['username'] as String?,
      audioProfile: json['audioProfile'] as String? ?? '',
      themePreference: switch (json['theme']) {
        'dark' => ThemePreference.dark,
        'light' => ThemePreference.light,
        'system' => ThemePreference.system,
        _ => null,
      },
      logLevel: LogLevelPreference.parse(json['logLevel'] as String? ?? 'info'),
      accentColor: json['accentColor'] == null
          ? const AccentColorPreference()
          : AccentColorPreference.fromJson(
              json['accentColor'] as Map<String, dynamic>,
            ),
      selectedRemotePlayerIds: List<String>.unmodifiable(
        json['selectedRemotePlayerIds'] as List? ?? const [],
      ),
      preferredProvider: switch (json['preferredProvider']) {
        final Map<String, dynamic> preferred => PreferredProvider.fromJson(
          preferred,
        ),
        _ => null,
      },
    );
  }
}

int? _toClampedMillis(double? value) {
  if (value == null) {
    return null;
  }
  final int millis = value.round();
  return millis < 0 ? 0 : millis;
}

PlaybackMode? _parseOutputMode(Object? value) =>
    switch ((value as String?)?.trim()) {
      'local' => PlaybackMode.local,
      'remote' => PlaybackMode.remote,
      _ => null,
    };
CoreConnectionState _parseConnectionState(Object? value) =>
    switch ((value as String?)?.trim().toLowerCase()) {
      'connecting' => CoreConnectionState.connecting,
      'online' => CoreConnectionState.online,
      'reconnecting' => CoreConnectionState.reconnecting,
      _ => CoreConnectionState.offline,
    };
PlayState _parsePlaybackState(Object? value) =>
    switch ((value as String?)?.trim().toLowerCase()) {
      'idle' => PlayState.idle,
      'buffering' => PlayState.buffering,
      'playing' => PlayState.playing,
      'paused' => PlayState.paused,
      'error' => PlayState.error,
      _ => PlayState.uninitialized,
    };
