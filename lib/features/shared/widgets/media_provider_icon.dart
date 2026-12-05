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
  CoreQueryScope _queryScope = CoreQueryScope();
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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    onDetailPageVisibilityChanged(
      TickerMode.valuesOf(context).enabled &&
          (ModalRoute.of(context)?.isCurrent ?? true),
    );
    if (_isVisible) unawaited(_loadIcon());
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
    if (isVisible) {
      _queryScope = CoreQueryScope();
      unawaited(_loadIcon());
    }
  }

  @override
  void dispose() {
    ProviderManifestRegistry.changes.removeListener(_onManifestsChanged);
    _cancelIconRead();
    super.dispose();
  }

  // Metadata changes and cancellation invalidate late online responses.
  void _cancelIconRead() {
    _generation++;
    _queryScope.cancel();
    _isLoading = false;
  }

  void _onManifestsChanged({bool shouldRetainIcon = true}) {
    _cancelIconRead();
    _queryScope = CoreQueryScope();
    setState(() {
      if (!shouldRetainIcon) _iconData = null;
      _hasLoaded = false;
    });
    if (_isVisible) unawaited(_loadIcon());
  }

  Future<void> _loadIcon() async {
    if (!_isVisible || _isLoading || _hasLoaded) return;
    _isLoading = true;
    final generation = ++_generation;
    try {
      final icon = await _queryScope.run(
        () => _queryScope.execute(
          () => ProviderManifestRegistry.getProviderIconData(
            widget.providerId ?? '',
          ),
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
    final String? trimmed =
        (_iconData ??
                ProviderManifestRegistry.iconSourceForProvider(
                  widget.providerId ?? '',
                ))
            ?.trim();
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
