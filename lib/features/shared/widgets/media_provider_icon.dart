import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_models.dart';
import '../../core/core_query_scope.dart';
import '../detail_page_lifecycle.dart';
import 'media_image.dart';

class MediaProviderIcon extends StatefulWidget {
  final String providerLabel;
  final String? providerId;
  final double size;

  const MediaProviderIcon({
    super.key,
    required this.providerLabel,
    required this.providerId,
    this.size = 16,
  });

  @override
  State<MediaProviderIcon> createState() => _MediaProviderIconState();
}

class _MediaProviderIconState extends State<MediaProviderIcon>
    with DetailPageLifecycle<MediaProviderIcon> {
  CoreQueryScope? _queryScope;
  String? _iconData;
  bool _isVisible = true;
  bool _isLoading = false;
  bool _hasLoaded = false;
  int _generation = 0;

  // Visible icon reads belong to the widget, not a global image store.
  @override
  void initState() {
    super.initState();
    ProviderManifestRegistry.changes.addListener(_onManifestsChanged);
    MediaImage.sourceConfigurationChanges.addListener(_onManifestsChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    onDetailPageVisibilityChanged(
      TickerMode.valuesOf(context).enabled &&
          (ModalRoute.of(context)?.isCurrent ?? true),
    );
    _resolveIcon();
  }

  @override
  void didUpdateWidget(covariant MediaProviderIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providerId != widget.providerId) {
      _onManifestsChanged(shouldRetainIcon: false);
    }
  }

  @override
  void onDetailPageVisibilityChanged(bool isVisible) {
    if (_isVisible == isVisible) return;
    _isVisible = isVisible;
    _cancelIconRead();
    if (isVisible) _resolveIcon();
  }

  @override
  void dispose() {
    ProviderManifestRegistry.changes.removeListener(_onManifestsChanged);
    MediaImage.sourceConfigurationChanges.removeListener(_onManifestsChanged);
    _cancelIconRead();
    super.dispose();
  }

  // Metadata changes and cancellation invalidate late online responses.
  void _cancelIconRead() {
    _generation++;
    _queryScope?.cancel();
    _queryScope = null;
    _isLoading = false;
  }

  void _onManifestsChanged({bool shouldRetainIcon = true}) {
    _cancelIconRead();
    setState(() {
      if (!shouldRetainIcon) _iconData = null;
      _hasLoaded = false;
      _resolveIcon();
    });
  }

  // A registered source already describes the native read. Only an unresolved
  // default icon needs a separate asynchronous metadata request.
  void _resolveIcon() {
    if (!_isVisible || _isLoading || _hasLoaded) return;
    final provider = widget.providerId ?? '';
    final source = ProviderManifestRegistry.iconSourceForProvider(provider);
    if (source != null ||
        ProviderManifestRegistry.getByProvider(provider)?.hasDefaultIcon !=
            true) {
      _iconData = source;
      _hasLoaded = true;
      return;
    }
    unawaited(_loadDefaultIcon(provider));
  }

  Future<void> _loadDefaultIcon(String provider) async {
    _isLoading = true;
    final generation = ++_generation;
    final scope = _queryScope = CoreQueryScope();
    try {
      final icon = await scope.run(
        () => scope.execute(
          () => ProviderManifestRegistry.getProviderIconData(provider),
          onCancel: () {},
        ),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _iconData = icon;
        _hasLoaded = true;
      });
    } on CoreQueryCanceled {
      return;
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _hasLoaded = true);
      }
    } finally {
      if (generation == _generation) _isLoading = false;
    }
  }

  // Provider icons use the same validated native image path as media artwork.
  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final trimmed = _iconData?.trim();
    final Widget fallback = Icon(
      Icons.radio_button_checked_outlined,
      size: widget.size,
      color: colors.textSecondary,
    );
    if (trimmed == null || trimmed.isEmpty) {
      return fallback;
    }

    return SizedBox.square(
      dimension: widget.size,
      child: MediaImage(
        source: trimmed,
        fit: BoxFit.contain,
        fallback: fallback,
      ),
    );
  }
}
