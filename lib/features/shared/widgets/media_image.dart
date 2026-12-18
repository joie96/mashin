import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/core_models.dart';
import '../../core/core_query_scope.dart';
import '../detail_page_lifecycle.dart';

/// Blurred online artwork background with a neutral readability overlay.
class MediaArtworkBackground extends StatelessWidget {
  final String source;
  final BorderRadius borderRadius;
  final Widget child;

  const MediaArtworkBackground({
    super.key,
    required this.source,
    required this.borderRadius,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Opacity(
            opacity: 0.8,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
              child: Transform.scale(
                scale: 1.16,
                child: MediaImage(
                  source: source,
                  fit: BoxFit.cover,
                  fallback: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0x70404040), Color(0xB0000000)],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Visible subscribers own local image reads and their optional native refresh.
class MediaImage extends StatefulWidget {
  static const _maximumRetainedBytes = 128 * 1024 * 1024;
  static const _maximumImageSources = 512;
  static const _maximumArtworkSources = 128;
  static const _maximumSourceLength = 4096;
  static final _proxyIdPattern = RegExp(r'^[a-f0-9]{64}$');
  static final _imageSources =
      <(MediaItemImage, String?, int, int, String?), String>{};
  static final _imageRequests = <String, ImageRequest>{};
  static final _artworkSources = <(MediaItem, int), String>{};
  static final _retainedImages = <String, _RetainedImage>{};
  static final _retainedKeysByProxy = <String, Set<String>>{};
  static int _retainedByteCount = 0;
  static Future<MediaItemImage?> Function(MediaItem)? _loadArtwork;
  static Stream<CatalogUpdate>? _artworkUpdates;
  static Stream<CatalogReadChange>? _artworkReadChanges;
  static int _artworkGeneration = 0;
  static final ValueNotifier<int> _artworkConfigurationChanges =
      ValueNotifier<int>(0);
  static Future<ImageReadSnapshot> Function(ImageRequest, bool)? _loadImage;
  static final ValueNotifier<int> _imageChanges = ValueNotifier<int>(0);
  static final ValueNotifier<int> _cacheChanges = ValueNotifier<int>(0);
  static final Listenable _sourceConfigurationChanges = Listenable.merge([
    _imageChanges,
    _artworkConfigurationChanges,
  ]);

  /// Model source caches must be rebuilt when their loader generation changes.
  static Listenable get sourceConfigurationChanges =>
      _sourceConfigurationChanges;
  static StreamSubscription<void>? _imageInvalidationSubscription;
  static StreamSubscription<String>? _sourceChangeSubscription;
  static final ValueNotifier<(int, String)> _sourceChanges = ValueNotifier((
    0,
    '',
  ));
  static int get _imageGeneration => _imageChanges.value;

  static void configureImageLoader(
    Future<ImageReadSnapshot> Function(ImageRequest, bool)? loader, {
    Stream<void>? invalidations,
    Stream<String>? sourceChanges,
  }) {
    unawaited(_imageInvalidationSubscription?.cancel());
    _imageInvalidationSubscription = null;
    unawaited(_sourceChangeSubscription?.cancel());
    _sourceChangeSubscription = null;
    _clearRetainedImages();
    _imageSources.clear();
    _imageRequests.clear();
    _loadImage = loader;
    MediaItemImage.cachedImageSource = loader == null
        ? null
        : _createImageSource;
    ProviderManifestRegistry.configureIconSource(
      loader == null ? null : _createImageSource,
    );
    _imageChanges.value++;
    final generation = _imageGeneration;
    if (loader != null && invalidations != null) {
      _imageInvalidationSubscription = invalidations.listen((_) {
        if (generation == _imageGeneration) {
          _clearRetainedImages();
          _cacheChanges.value++;
        }
      });
    }
    if (loader != null && sourceChanges != null) {
      _sourceChangeSubscription = sourceChanges.listen((proxyId) {
        if (generation == _imageGeneration) {
          final keys = _retainedKeysByProxy.remove(proxyId);
          if (keys != null) {
            for (final key in keys) {
              _removeRetainedImage(key);
            }
          }
          _sourceChanges.value = (_sourceChanges.value.$1 + 1, proxyId);
        }
      });
    }
  }

  // Retained bytes are presentation-only; every new subscriber still validates natively.
  static Uint8List? _readRetainedImage(String source) {
    final image = _retainedImages.remove(source);
    if (image == null) return null;
    _retainedImages[source] = image;
    return image.bytes;
  }

  static Uint8List _retainImage(
    String source,
    String? proxyId,
    Uint8List bytes,
  ) {
    final previous = _retainedImages[source];
    final hasSameBytes = previous != null && listEquals(previous.bytes, bytes);
    if (hasSameBytes && previous.proxyId == proxyId) {
      return _readRetainedImage(source)!;
    }
    if (previous != null) _removeRetainedImage(source);
    final retained = hasSameBytes ? previous.bytes : bytes;
    if (retained.length > _maximumRetainedBytes) {
      return retained;
    }
    while (_retainedImages.isNotEmpty &&
        _retainedByteCount + retained.length > _maximumRetainedBytes) {
      _removeRetainedImage(_retainedImages.keys.first);
    }
    _retainedImages[source] = _RetainedImage(retained, proxyId);
    if (proxyId != null) {
      (_retainedKeysByProxy[proxyId] ??= <String>{}).add(source);
    }
    _retainedByteCount += retained.length;
    return retained;
  }

  // Replacement, byte-budget eviction and source invalidation retire the
  // same variant. An invalidation detaches the proxy's entire key set first.
  static void _removeRetainedImage(String key) {
    final image = _retainedImages.remove(key)!;
    _retainedByteCount -= image.bytes.length;
    final proxyId = image.proxyId;
    if (proxyId == null) return;
    final keys = _retainedKeysByProxy[proxyId];
    if (keys == null) return;
    keys.remove(key);
    if (keys.isEmpty) _retainedKeysByProxy.remove(proxyId);
  }

  static void _clearRetainedImages() {
    _retainedImages.clear();
    _retainedKeysByProxy.clear();
    _retainedByteCount = 0;
  }

  // Limit both the number and length of encoded sources. Large inline images
  // and artwork with extensive metadata remain owned by the requesting view.
  static void _rememberSource<K, V>(
    Map<K, V> entries,
    K key,
    V value, {
    int capacity = _maximumImageSources,
  }) {
    if (entries.length >= capacity && !entries.containsKey(key)) {
      entries.remove(entries.keys.first);
    }
    entries[key] = value;
  }

  static String _createImageSource(ImageRequest request) {
    final key = (
      request.image,
      request.ownerUri,
      request.position,
      request.size,
      request.providerIconRole,
    );
    final existing = _imageSources[key];
    if (existing != null) return existing;
    final payload = request.toJson();
    final source = Uri(
      scheme: 'mashin-image',
      host: 'model',
      queryParameters: {
        'session': '$_imageGeneration',
        'request': jsonEncode(payload),
      },
    ).toString();
    if (source.length <= _maximumSourceLength) {
      _rememberSource(_imageSources, key, source);
      // Use the canonical path and trimmed fields from the wire representation.
      _rememberSource(_imageRequests, source, ImageRequest.fromJson(payload));
    }
    return source;
  }

  /// Eviction never invalidates a URI that is still mounted in the same session.
  static ImageRequest? _imageRequestForSource(String source) {
    final existing = _imageRequests[source];
    if (existing != null) return existing;
    final parameters = Uri.parse(source).queryParameters;
    if (parameters['session'] != '$_imageGeneration') return null;
    final request = ImageRequest.fromJson(
      jsonDecode(parameters['request']!) as Map<String, dynamic>,
    );
    if (source.length <= _maximumSourceLength) {
      _rememberSource(_imageRequests, source, request);
    }
    return request;
  }

  // Presentation identity survives transport changes within a loader session.
  static String _retainedImageKey(String source, ImageRequest request) {
    final proxyId = request.image.proxyId?.trim();
    if (proxyId != null && _proxyIdPattern.hasMatch(proxyId)) {
      return jsonEncode([_imageGeneration, 'proxy', proxyId, request.size]);
    }
    final reference = request.image.cachedInline;
    if (reference != null) {
      return jsonEncode([
        _imageGeneration,
        'inline',
        request.image.provider,
        request.image.type,
        reference.ownerUri,
        reference.position,
        request.size,
      ]);
    }
    if (request.providerIconRole != null) {
      return jsonEncode([
        _imageGeneration,
        'provider-icon',
        request.image.provider,
        request.providerIconRole,
        request.size,
      ]);
    }
    return source;
  }

  static String _retainedArtworkKey(String source) {
    final uri = Uri.parse(source);
    return jsonEncode([
      _imageGeneration,
      'artwork',
      uri.queryParameters['session'],
      uri.host,
      uri.pathSegments,
      uri.queryParameters['size'],
    ]);
  }

  static bool _hasSameImageIdentity(String previous, String current) {
    try {
      if (previous.startsWith('mashin-artwork:') &&
          current.startsWith('mashin-artwork:')) {
        return _retainedArtworkKey(previous) == _retainedArtworkKey(current);
      }
      if (!previous.startsWith('mashin-image:') ||
          !current.startsWith('mashin-image:')) {
        return false;
      }
      final previousRequest = _imageRequestForSource(previous);
      final currentRequest = _imageRequestForSource(current);
      if (previousRequest == null || currentRequest == null) return false;
      return _retainedImageKey(previous, previousRequest) ==
          _retainedImageKey(current, currentRequest);
    } catch (_) {
      return false;
    }
  }

  // Model getters create requests only; visible widgets own the online reads.
  static void configureArtworkLoader(
    Future<MediaItemImage?> Function(MediaItem)? loader, {
    Stream<CatalogUpdate>? catalogUpdates,
    Stream<CatalogReadChange>? catalogReadChanges,
  }) {
    _artworkGeneration++;
    _artworkSources.clear();
    _loadArtwork = loader;
    _artworkUpdates = catalogUpdates;
    _artworkReadChanges = catalogReadChanges;
    MediaItemImage.missingArtworkSource = loader == null
        ? null
        : _createArtworkSource;
    _artworkConfigurationChanges.value++;
  }

  static String? _createArtworkSource(MediaItem item, int size) {
    final key = (item, size);
    final existing = _artworkSources[key];
    if (existing != null) return existing;
    if (item.itemId.isEmpty ||
        !item.providerMappings.any(
          (mapping) =>
              mapping.providerInstance != item.provider ||
              mapping.itemId != item.itemId,
        )) {
      return null;
    }
    final source = Uri(
      scheme: 'mashin-artwork',
      host: item.mediaType.name,
      pathSegments: [item.provider, item.itemId],
      queryParameters: {
        'size': '$size',
        'session': '$_artworkGeneration',
        'item': jsonEncode(createMusicAssistantMediaItemPayload(item)),
      },
    ).toString();
    if (source.length <= _maximumSourceLength) {
      _rememberSource(
        _artworkSources,
        key,
        source,
        capacity: _maximumArtworkSources,
      );
    }
    return source;
  }

  const MediaImage({
    super.key,
    required this.source,
    required this.fit,
    required this.fallback,
    this.cacheWidth,
    this.cacheHeight,
    this.isBackground = false,
  }) : _embedded = null;

  /// A request created for a previous loader must never enter a new session.
  MediaImage.embedded({
    super.key,
    required ImageRequest request,
    required this.fit,
    required this.fallback,
    this.cacheWidth,
    this.cacheHeight,
    this.isBackground = false,
  }) : assert(request.image.path.startsWith('data:image/')),
       source = request.image.path,
       _embedded = (generation: _imageGeneration, request: request);

  final ({int generation, ImageRequest request})? _embedded;
  final String source;
  final BoxFit fit;
  final Widget fallback;
  final int? cacheWidth;
  final int? cacheHeight;
  final bool isBackground;

  // Private playlist collages can contain hundreds of kilobytes. Keep them
  // on the model until the request reaches the native image loader.
  static ImageRequest? embeddedPlaylistCover(
    Playlist? playlist, {
    int size = 512,
  }) {
    final image = playlist?.primaryImage;
    if (_loadImage == null ||
        image == null ||
        !image.path.startsWith('data:image/')) {
      return null;
    }
    return ImageRequest(
      image: image,
      ownerUri: playlist?.uri,
      size: MediaItemImage.mapToAllowedSize(size),
    );
  }

  // Metadata and track changes may rebuild a banner with the same model.
  // Never compare two large inline payloads during a widget update.
  bool _hasSameSource(MediaImage previous) {
    final current = _embedded;
    final old = previous._embedded;
    if (current == null) return old == null && source == previous.source;
    if (old == null || old.generation != current.generation) return false;
    final request = current.request;
    final other = old.request;
    return identical(request.image, other.image) &&
        request.ownerUri == other.ownerUri &&
        request.size == other.size &&
        request.position == other.position &&
        request.providerIconRole == other.providerIconRole;
  }

  @override
  State<MediaImage> createState() => _MediaImageState();
}

class _RetainedImage {
  const _RetainedImage(this.bytes, this.proxyId);

  final Uint8List bytes;
  final String? proxyId;
}

/// Owns background image reads for the two pages beside the displayed page.
class MediaPageImagePreload extends StatelessWidget {
  const MediaPageImagePreload({
    super.key,
    required this.items,
    required this.pageStart,
    required this.pageSize,
    required this.imageSize,
    required this.child,
    this.isEnabled = true,
  });

  final List<Object?> items;
  final int pageStart;
  final int pageSize;
  final int imageSize;
  final bool isEnabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (isEnabled && pageSize > 0)
        Positioned(
          top: 0,
          left: 0,
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0,
                child: ValueListenableBuilder<int>(
                  valueListenable: ProviderManifestRegistry.changes,
                  builder: (context, _, _) {
                    final sources = <String>{};
                    final embedded =
                        <(MediaItemImage, String?), ImageRequest>{};
                    for (final start in [
                      pageStart - pageSize,
                      pageStart + pageSize,
                    ]) {
                      if (start < 0 || start >= items.length) continue;
                      for (final item in items.skip(start).take(pageSize)) {
                        final mediaItem = switch (item) {
                          QueueItem() => item.mediaItem,
                          MediaItem() => item,
                          _ => null,
                        };
                        if (mediaItem == null) continue;
                        final request = item is Playlist
                            ? MediaImage.embeddedPlaylistCover(
                                item,
                                size: imageSize,
                              )
                            : null;
                        if (request != null) {
                          embedded[(request.image, request.ownerUri)] = request;
                        } else {
                          final image = item is QueueItem
                              ? item.imageUriForSize(imageSize)
                              : mediaItem.imageUriForSize(imageSize);
                          if (image != null && image.isNotEmpty) {
                            sources.add(image);
                          }
                        }
                        final providers = {
                          mediaItem.provider,
                          for (final mapping in mediaItem.providerMappings)
                            if (mapping.available) mapping.providerDomain,
                        };
                        for (final provider in providers) {
                          final icon =
                              ProviderManifestRegistry.iconSourceForProvider(
                                provider,
                              );
                          if (icon != null && icon.isNotEmpty) {
                            sources.add(icon);
                          }
                        }
                      }
                    }
                    return SizedBox.square(
                      dimension: 1,
                      child: Stack(
                        children: [
                          for (final entry in embedded.entries)
                            Positioned.fill(
                              key: ValueKey(entry.key),
                              child: MediaImage.embedded(
                                request: entry.value,
                                fit: BoxFit.contain,
                                fallback: const SizedBox.shrink(),
                                isBackground: true,
                              ),
                            ),
                          for (final source in sources)
                            Positioned.fill(
                              child: MediaImage(
                                key: ValueKey(source),
                                source: source,
                                fit: BoxFit.contain,
                                fallback: const SizedBox.shrink(),
                                isBackground: true,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _MediaImageState extends State<MediaImage>
    with DetailPageLifecycle<MediaImage> {
  CoreQueryScope _queryScope = CoreQueryScope();
  late CoreQueryScope _imageScope = _queryScope.createChild();
  String? _resolvedSource;
  bool _isVisible = true;
  bool _isLoadingArtwork = false;
  bool _hasLoadedArtwork = false;
  bool _isLoadingImage = false;
  bool _hasCompletedLocalImageRead = false;
  bool _requiresImageRefresh = false;
  Uint8List? _bytes;
  String? _proxyId;
  bool _hasPendingSourceChange = false;
  int _loadGeneration = 0;
  int _imageLoadGeneration = 0;
  List<ScrollPosition> _scrollPositions = [];
  ScrollPosition? _validationWaitPosition;
  bool _isTrackingViewport = false;
  bool _isInViewport = true;
  bool _isNearViewport = true;
  bool _isBackgroundImageRead = false;
  bool _isViewportCheckQueued = false;
  Completer<void>? _initialLayout;

  @override
  void initState() {
    super.initState();
    MediaImage._imageChanges.addListener(_onImageSessionChanged);
    MediaImage._cacheChanges.addListener(_onImageSessionChanged);
    MediaImage._sourceChanges.addListener(_onImageSourceChanged);
  }

  void _onImageSourceChanged() {
    if (_proxyId != MediaImage._sourceChanges.value.$2) return;
    _hasPendingSourceChange = true;
    if (_isLoadingImage) return;
    _hasPendingSourceChange = false;
    _hasCompletedLocalImageRead = false;
    _requiresImageRefresh = false;
    _resumeImageLoading();
  }

  void _onImageSessionChanged() {
    _cancelArtwork();
    _queryScope = CoreQueryScope();
    _imageScope = _queryScope.createChild();
    setState(() {
      _bytes = null;
      _proxyId = null;
      _hasPendingSourceChange = false;
      _resolvedSource = null;
      _hasCompletedLocalImageRead = false;
      _requiresImageRefresh = false;
      _hasLoadedArtwork = false;
    });
    _resumeImageLoading();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Scrollable.maybeOf(context, axis: Axis.vertical);
    Scrollable.maybeOf(context, axis: Axis.horizontal);
    final positions = <ScrollPosition>[];
    context.visitAncestorElements((element) {
      if (element is StatefulElement) {
        final state = element.state;
        if (state is ScrollableState) positions.add(state.position);
      }
      return true;
    });
    if (!listEquals(positions, _scrollPositions)) {
      _stopWaitingForScrollEnd();
      _setViewportTracking(false);
      _scrollPositions = positions;
    }
    if (positions.isNotEmpty && _initialLayout == null) {
      _initialLayout = Completer<void>();
    }
    final isVisible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    onDetailPageVisibilityChanged(isVisible);
    if (isVisible) {
      _resumeImageLoading();
    }
  }

  // Only offscreen reads awaiting promotion or a retry depend on scroll ticks.
  // Session and source changes always schedule their own geometry check.
  void _setViewportTracking(bool shouldTrack) {
    if (_isTrackingViewport == shouldTrack) return;
    _isTrackingViewport = shouldTrack;
    for (final position in _scrollPositions) {
      if (shouldTrack) {
        position.addListener(_scheduleViewportCheck);
      } else {
        position.removeListener(_scheduleViewportCheck);
      }
    }
  }

  void _updateTrackingAfterRead() {
    if (!_isVisible || !_requiresImageLoading) {
      _setViewportTracking(false);
    } else if (!_isLoadingImage && !_isLoadingArtwork) {
      _setViewportTracking(true);
    }
  }

  // Layout, not cache-extent construction, determines the interactive artwork lane.
  void _scheduleViewportCheck() {
    if (!_isVisible || !_requiresImageLoading || _isViewportCheckQueued) return;
    // Initial layout unblocks pending reads. After that only background
    // reads eligible for promotion need to track the moving viewport.
    if (_initialLayout?.isCompleted != false) {
      if (_isLoadingImage && (!_isBackgroundImageRead || widget.isBackground)) {
        return;
      }
      if (_isLoadingArtwork && _resolvedSource == null) return;
    }
    _isViewportCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isViewportCheckQueued = false;
      if (!mounted || !_isVisible) return;
      if (!_requiresImageLoading) {
        _setViewportTracking(false);
        if (_initialLayout != null && !_initialLayout!.isCompleted) {
          _initialLayout!.complete();
        }
        return;
      }
      final render = context.findRenderObject();
      _isInViewport = true;
      _isNearViewport = true;
      if (render is RenderBox && render.hasSize) {
        var visibleBounds = render.localToGlobal(Offset.zero) & render.size;
        var prefetchBounds = visibleBounds;
        for (final position in _scrollPositions) {
          final viewport = position.context.notificationContext
              ?.findRenderObject();
          if (viewport is! RenderBox || !viewport.hasSize) continue;
          final bounds = viewport.localToGlobal(Offset.zero) & viewport.size;
          visibleBounds = visibleBounds.intersect(bounds);
          prefetchBounds = prefetchBounds.intersect(
            Rect.fromLTRB(
              bounds.left - bounds.width,
              bounds.top - bounds.height,
              bounds.right + bounds.width,
              bounds.bottom + bounds.height,
            ),
          );
        }
        _isInViewport = !visibleBounds.isEmpty;
        _isNearViewport = !prefetchBounds.isEmpty;
      }
      _setViewportTracking(
        !_isNearViewport || (!_isInViewport && !widget.isBackground),
      );
      if (_initialLayout != null && !_initialLayout!.isCompleted) {
        _initialLayout!.complete();
      }
      if (!widget.isBackground &&
          _isInViewport &&
          _isLoadingImage &&
          _isBackgroundImageRead) {
        _imageLoadGeneration++;
        _imageScope.cancel();
        _imageScope = _queryScope.createChild();
        _isLoadingImage = false;
      }
      unawaited(_loadMissingArtwork());
    });
  }

  @override
  void didUpdateWidget(covariant MediaImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget._hasSameSource(oldWidget)) {
      final shouldRetainBytes = MediaImage._hasSameImageIdentity(
        oldWidget.source,
        widget.source,
      );
      _cancelArtwork();
      _queryScope = CoreQueryScope();
      _imageScope = _queryScope.createChild();
      _resolvedSource = null;
      _proxyId = null;
      _hasLoadedArtwork = false;
      _hasCompletedLocalImageRead = false;
      _requiresImageRefresh = false;
      if (!shouldRetainBytes) _bytes = null;
      _resumeImageLoading();
    } else if (oldWidget.isBackground != widget.isBackground) {
      _resumeImageLoading();
    }
  }

  @override
  void onDetailPageVisibilityChanged(bool isVisible) {
    if (_isVisible == isVisible) return;
    _isVisible = isVisible;
    if (!isVisible) {
      _cancelArtwork();
    } else {
      _queryScope = CoreQueryScope();
      _imageScope = _queryScope.createChild();
      _resumeImageLoading();
    }
  }

  @override
  void dispose() {
    if (_initialLayout != null && !_initialLayout!.isCompleted) {
      _initialLayout!.complete();
    }
    MediaImage._imageChanges.removeListener(_onImageSessionChanged);
    MediaImage._cacheChanges.removeListener(_onImageSessionChanged);
    MediaImage._sourceChanges.removeListener(_onImageSourceChanged);
    _cancelArtwork();
    super.dispose();
  }

  // Hiding releases read ownership without forgetting completed local delivery.
  void _cancelArtwork() {
    _setViewportTracking(false);
    _stopWaitingForScrollEnd();
    _loadGeneration++;
    _imageLoadGeneration++;
    if (_hasPendingSourceChange) {
      _hasCompletedLocalImageRead = false;
      _requiresImageRefresh = false;
    }
    _hasPendingSourceChange = false;
    if (_isLoadingArtwork) _hasLoadedArtwork = false;
    _queryScope.cancel();
    _isLoadingArtwork = false;
    _isLoadingImage = false;
  }

  // Read scheduling and viewport priority.
  void _stopWaitingForScrollEnd() {
    _validationWaitPosition?.isScrollingNotifier.removeListener(_onScrollEnd);
    _validationWaitPosition = null;
  }

  void _onScrollEnd() {
    if (_validationWaitPosition?.isScrollingNotifier.value != false) return;
    _stopWaitingForScrollEnd();
    _resumeImageLoading();
  }

  bool get _requiresImageLoading {
    if (_validationWaitPosition != null || _hasThemeVariants) return false;
    final isArtwork = widget.source.startsWith('mashin-artwork:');
    return _hasPendingSourceChange ||
        (isArtwork && !_hasLoadedArtwork) ||
        ((!isArtwork || _resolvedSource != null) &&
            (!_hasCompletedLocalImageRead || _requiresImageRefresh));
  }

  // Resuming reads must observe current geometry, not the last loaded viewport.
  void _resumeImageLoading() {
    if (!_isVisible || !_requiresImageLoading) return;
    if (_scrollPositions.isNotEmpty &&
        (_initialLayout == null || _initialLayout!.isCompleted)) {
      _initialLayout = Completer<void>();
    }
    _scheduleViewportCheck();
    WidgetsBinding.instance.ensureVisualUpdate();
    unawaited(_loadMissingArtwork());
  }

  // Every image subscribes separately, so hiding one cannot cancel another visible consumer.
  Future<void> _loadMissingArtwork() async {
    if (!_isVisible || !_requiresImageLoading) return;
    final source = widget.source;
    if (!source.startsWith('mashin-artwork:')) {
      await _loadImageSource(source);
      return;
    }
    final retainedKey = MediaImage._retainedArtworkKey(source);
    final retained = MediaImage._readRetainedImage(retainedKey);
    if (retained != null && !listEquals(_bytes, retained)) {
      setState(() => _bytes = retained);
    }
    if (_initialLayout != null) await _initialLayout!.future;
    if (!mounted ||
        !_isVisible ||
        !_isNearViewport ||
        source != widget.source) {
      return;
    }
    if (_resolvedSource != null) {
      unawaited(_loadImageSource(_resolvedSource!));
      if (_hasLoadedArtwork) return;
    }
    final loader = MediaImage._loadArtwork;
    if (!_isVisible ||
        _isLoadingArtwork ||
        _hasLoadedArtwork ||
        !source.startsWith('mashin-artwork:') ||
        loader == null) {
      return;
    }
    _isLoadingArtwork = true;
    final generation = _loadGeneration;
    final sessionGeneration = MediaImage._artworkGeneration;
    StreamSubscription<CatalogUpdate>? updates;
    StreamSubscription<CatalogReadChange>? readChanges;
    bool isCurrent() =>
        mounted &&
        _isVisible &&
        generation == _loadGeneration &&
        sessionGeneration == MediaImage._artworkGeneration;
    try {
      final request = Uri.parse(source);
      if (request.queryParameters['session'] != '$sessionGeneration') return;
      final item = mediaItemFromJson(
        jsonDecode(request.queryParameters['item']!) as Map<String, dynamic>,
      );
      final observed = <(String, String), MediaItemImage?>{};
      final pendingEmpty = <(String, String)>{};
      bool matches(String? itemId, String? provider, MediaType? mediaType) =>
          mediaType == item.mediaType &&
          item.providerMappings.any(
            (mapping) =>
                mapping.itemId == itemId &&
                mapping.providerInstance == provider,
          );
      void applyArtwork(MediaItemImage? image) {
        if (!isCurrent()) return;
        final size = int.tryParse(request.queryParameters['size'] ?? '');
        final resolved = image?.getProxyPath(size: size, ownerUri: item.uri);
        if (_hasLoadedArtwork && resolved == _resolvedSource) return;
        _imageScope.cancel();
        _imageScope = _queryScope.createChild();
        _imageLoadGeneration++;
        _isLoadingImage = false;
        _hasCompletedLocalImageRead = false;
        _requiresImageRefresh = false;
        _proxyId = null;
        setState(() {
          _resolvedSource = resolved;
          _hasLoadedArtwork = true;
          if (resolved == null) _bytes = null;
        });
        if (resolved != null) _resumeImageLoading();
      }

      void applyObservedArtwork() {
        final image = item.providerMappings
            .map(
              (mapping) => observed[(mapping.itemId, mapping.providerInstance)],
            )
            .whereType<MediaItemImage>()
            .firstOrNull;
        if (image != null ||
            item.providerMappings.every(
              (mapping) => observed.containsKey((
                mapping.itemId,
                mapping.providerInstance,
              )),
            )) {
          applyArtwork(image);
        }
      }

      updates = MediaImage._artworkUpdates?.listen((update) {
        if (!isCurrent() ||
            update.kind != CatalogQueryKind.providerItem ||
            !matches(update.itemId, update.provider, update.mediaType) ||
            update.item == null) {
          return;
        }
        final mappedItem = update.item!;
        final candidates = <MediaItemImage>[
          ...?mappedItem.metadata?.images,
          if (mappedItem is Track && mappedItem.image != null)
            mappedItem.image!,
        ];
        final image = candidates
            .where(
              (image) =>
                  image.cachedInline != null ||
                  image.path.trim().isNotEmpty ||
                  (image.proxyId?.trim().isNotEmpty ?? false),
            )
            .firstOrNull;
        final key = (update.itemId!, update.provider!);
        if (image == null) {
          pendingEmpty.add(key);
        } else {
          pendingEmpty.remove(key);
          observed[key] = image;
          applyObservedArtwork();
        }
      });
      readChanges = MediaImage._artworkReadChanges?.listen((change) {
        if (isCurrent() &&
            change.kind == CatalogQueryKind.providerItem &&
            change.phase == CatalogLoadPhase.invalidated &&
            matches(change.itemId, change.provider, change.mediaType)) {
          _onImageSessionChanged();
        } else if (isCurrent() &&
            change.kind == CatalogQueryKind.providerItem &&
            change.knowledge == CatalogReadKnowledge.observedResponse &&
            matches(change.itemId, change.provider, change.mediaType) &&
            pendingEmpty.remove((change.itemId!, change.provider!))) {
          observed[(change.itemId!, change.provider!)] = null;
          applyObservedArtwork();
        }
      });
      final image = await _queryScope.run(
        () => _queryScope.execute(() => loader(item), onCancel: () {}),
      );
      if (!isCurrent()) return;
      if (!observed.values.any((value) => value != null)) applyArtwork(image);
    } on CoreQueryCanceled {
      return;
    } catch (_) {
      return;
    } finally {
      await Future.wait<void>([
        if (updates != null) updates.cancel(),
        if (readChanges != null) readChanges.cancel(),
      ]);
      if (generation == _loadGeneration) {
        _isLoadingArtwork = false;
        _updateTrackingAfterRead();
      }
    }
  }

  // Follow-up reads share the widget's native cancellation scope; late bytes never cross sessions.
  Future<void> _loadImageSource(String source) async {
    final loader = MediaImage._loadImage;
    if (loader == null ||
        !_isVisible ||
        _isLoadingImage ||
        (_hasCompletedLocalImageRead && !_requiresImageRefresh)) {
      return;
    }
    _isLoadingImage = true;
    final generation = ++_imageLoadGeneration;
    final sessionGeneration = MediaImage._imageGeneration;
    bool isCurrent() =>
        mounted &&
        _isVisible &&
        generation == _imageLoadGeneration &&
        sessionGeneration == MediaImage._imageGeneration;
    try {
      final ImageRequest request;
      final embedded = widget._embedded;
      if (embedded != null) {
        if (embedded.generation != sessionGeneration) return;
        request = embedded.request;
      } else if (source.startsWith('mashin-image:')) {
        final parsed = MediaImage._imageRequestForSource(source);
        if (parsed == null) return;
        request = parsed;
      } else if (MediaItemImage.isProxyUrl(source)) {
        final uri = Uri.parse(source);
        request = ImageRequest(
          image: MediaItemImage(
            type: 'thumb',
            path: '',
            provider: 'builtin',
            remotelyAccessible: false,
            proxyId: uri.pathSegments.last,
          ),
          size: MediaItemImage.mapToAllowedSize(
            int.tryParse(uri.queryParameters['size'] ?? '') ?? 512,
          ),
        );
      } else if (source.startsWith('data:image/') ||
          source.trimLeft().startsWith('<')) {
        request = ImageRequest(
          image: MediaItemImage(
            type: 'thumb',
            path: source,
            provider: 'builtin',
            remotelyAccessible: false,
          ),
        );
      } else {
        return;
      }
      _proxyId = request.image.proxyId;
      final retainedKey = widget.source.startsWith('mashin-artwork:')
          ? MediaImage._retainedArtworkKey(widget.source)
          : MediaImage._retainedImageKey(source, request);
      final retained = MediaImage._readRetainedImage(retainedKey);
      if (retained != null && !listEquals(_bytes, retained)) {
        setState(() => _bytes = retained);
      }
      if (retained != null &&
          !_hasCompletedLocalImageRead &&
          !widget.source.startsWith('mashin-artwork:')) {
        for (final position in _scrollPositions) {
          if (!position.isScrollingNotifier.value) continue;
          _validationWaitPosition = position;
          position.isScrollingNotifier.addListener(_onScrollEnd);
          return;
        }
      }
      if (_initialLayout != null) await _initialLayout!.future;
      if (!isCurrent() || !_isNearViewport) return;
      _isBackgroundImageRead = widget.isBackground || !_isInViewport;
      final scheduledRequest = ImageRequest(
        image: request.image,
        ownerUri: request.ownerUri,
        position: request.position,
        size: request.size,
        providerIconRole: request.providerIconRole,
        isBackground: _isBackgroundImageRead,
      );
      if (!_hasCompletedLocalImageRead) {
        final snapshot = await _imageScope.run(
          () => loader(scheduledRequest, false),
        );
        if (!isCurrent()) return;
        _hasCompletedLocalImageRead = true;
        _requiresImageRefresh = snapshot.hasRefresh;
        if (snapshot.bytes != null) {
          final bytes = MediaImage._retainImage(
            retainedKey,
            _proxyId,
            snapshot.bytes!,
          );
          if (!listEquals(_bytes, bytes)) setState(() => _bytes = bytes);
        }
      }
      if (_requiresImageRefresh) {
        final snapshot = await _imageScope.run(
          () => loader(scheduledRequest, true),
        );
        if (!isCurrent()) return;
        _requiresImageRefresh = false;
        if (snapshot.bytes != null) {
          final bytes = MediaImage._retainImage(
            retainedKey,
            _proxyId,
            snapshot.bytes!,
          );
          if (!listEquals(_bytes, bytes)) setState(() => _bytes = bytes);
        }
      }
    } on CoreQueryCanceled {
      return;
    } catch (_) {
      return;
    } finally {
      if (generation == _imageLoadGeneration) {
        _isLoadingImage = false;
        if (_hasPendingSourceChange) {
          _hasPendingSourceChange = false;
          _hasCompletedLocalImageRead = false;
          _requiresImageRefresh = false;
          _resumeImageLoading();
        } else {
          _updateTrackingAfterRead();
        }
      }
    }
  }

  Uint8List? _decodeDataUri(String value) {
    try {
      if (!value.toLowerCase().startsWith('data:image/')) return null;
      final decoded = UriData.parse(value).contentAsBytes();
      return decoded.isEmpty ? null : decoded;
    } on FormatException {
      return null;
    }
  }

  // Use the ordinary image lifecycle for each registered thumbnail.
  bool get _hasThemeVariants =>
      widget.source.startsWith('mashin-image:') &&
      widget.source.contains('&theme-dark=');

  Widget _buildThemedCover(BuildContext context) {
    final uri = Uri.parse(widget.source);
    final parameters = Map.of(uri.queryParameters);
    final darkSource = parameters.remove('theme-dark')!;
    final lightSource = uri.replace(queryParameters: parameters).toString();
    final lightCover = MediaImage(
      source: lightSource,
      fit: widget.fit,
      fallback: widget.fallback,
      cacheWidth: widget.cacheWidth,
      cacheHeight: widget.cacheHeight,
      isBackground: widget.isBackground,
    );
    if (Theme.of(context).brightness != Brightness.dark) return lightCover;
    return MediaImage(
      source: darkSource,
      fit: widget.fit,
      fallback: lightCover,
      cacheWidth: widget.cacheWidth,
      cacheHeight: widget.cacheHeight,
      isBackground: widget.isBackground,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_hasThemeVariants) return _buildThemedCover(context);
    final cachedBytes = _bytes;
    if (cachedBytes != null) {
      return Image.memory(
        cachedBytes,
        fit: widget.fit,
        cacheWidth: widget.cacheWidth,
        cacheHeight: widget.cacheHeight,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }
    if (MediaImage._loadImage != null ||
        widget.source.startsWith('mashin-image:')) {
      return widget.fallback;
    }
    final String trimmedSource =
        (widget.source.startsWith('mashin-artwork:')
                ? _resolvedSource ?? ''
                : widget.source)
            .trim();
    if (trimmedSource.startsWith('<svg') || trimmedSource.startsWith('<?xml')) {
      return SvgPicture.string(
        trimmedSource,
        fit: widget.fit,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }
    final Uint8List? bytes = _decodeDataUri(trimmedSource);
    if (bytes != null && bytes.isNotEmpty) {
      if (trimmedSource.toLowerCase().startsWith('data:image/svg+xml')) {
        return SvgPicture.memory(
          bytes,
          fit: widget.fit,
          errorBuilder: (_, _, _) => widget.fallback,
        );
      }
      return Image.memory(
        bytes,
        fit: widget.fit,
        cacheWidth: widget.cacheWidth,
        cacheHeight: widget.cacheHeight,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    }

    if (!_isVisible || !MediaItemImage.isProxyUrl(trimmedSource)) {
      return widget.fallback;
    }

    return widget.fallback;
  }
}
