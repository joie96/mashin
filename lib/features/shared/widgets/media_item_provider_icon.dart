import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import '../item_provider_selection.dart';
import 'media_provider_icon.dart';

/// Keeps generated Last.fm recommendation artwork free of provider badges.
class RecommendationProviderBadgeScope extends InheritedWidget {
  const RecommendationProviderBadgeScope({super.key, required super.child});

  static bool hidesBadge(BuildContext context, MediaItem item) =>
      context
              .dependOnInheritedWidgetOfExactType<
                RecommendationProviderBadgeScope
              >() !=
          null &&
      (item.provider.split('--').first == 'lastfm_recommendations_enhanced' ||
          item.providerMappings.any(
            (mapping) =>
                mapping.providerDomain == 'lastfm_recommendations_enhanced',
          ));

  @override
  bool updateShouldNotify(RecommendationProviderBadgeScope oldWidget) => false;
}

/// Cycles a loaded item's providers without changing the global preference.
class MediaItemProviderIcon extends StatefulWidget {
  const MediaItemProviderIcon({
    super.key,
    required this.item,
    this.size = 16,
    this.hitTargetSize = const Size(48, 48),
    this.primaryIconOffset,
    this.canChangeProvider = true,
  });

  final MediaItem item;
  final double size;
  final Size hitTargetSize;
  final Offset? primaryIconOffset;
  final bool canChangeProvider;
  static final Set<int> _providerPointers = <int>{};

  /// Raw selection listeners must ignore provider-button pointer dispatches.
  static bool handlesPointer(PointerDownEvent event) =>
      _providerPointers.contains(event.pointer);

  @override
  State<MediaItemProviderIcon> createState() => _MediaItemProviderIconState();
}

class _MediaItemProviderIconState extends State<MediaItemProviderIcon> {
  static const double _stackIconSize = 24;
  static const double _stackHeight = 40;
  late ItemProviderSelection _selection;
  bool _isCycling = false;

  // The selection belongs to the object, so multiple visible controls share it.
  @override
  void initState() {
    super.initState();
    _selection = ItemProviderSelection.forItem(widget.item);
  }

  @override
  void didUpdateWidget(covariant MediaItemProviderIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.item, widget.item)) {
      _selection = ItemProviderSelection.forItem(widget.item);
    }
  }

  Future<void> _cycle() async {
    if (_isCycling) return;
    setState(() => _isCycling = true);
    try {
      await _selection.cycle();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Provider konnte nicht gewechselt werden.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCycling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (RecommendationProviderBadgeScope.hidesBadge(context, widget.item)) {
      return const SizedBox.shrink();
    }
    final initialization = _selection.initialize();
    final iconArea = widget.hitTargetSize;
    final primaryIconOffset =
        widget.primaryIconOffset ??
        Offset(
          (iconArea.width - widget.size) / 2,
          (iconArea.height - widget.size) / 2,
        );
    if (!_selection.canCycle) {
      final provider =
          _selection.selected?.providerDomain ?? widget.item.provider;
      return _singleIcon(provider, primaryIconOffset);
    }
    return FutureBuilder<void>(
      future: initialization,
      builder: (context, snapshot) => ListenableBuilder(
        listenable: _selection,
        builder: (context, child) {
          final mappings = _selection.mappings
              .where((mapping) => mapping.available)
              .toList();
          final String provider =
              mappings.firstOrNull?.providerDomain ?? widget.item.provider;
          final String label =
              ProviderManifestRegistry.getByProvider(provider)?.name ??
              provider;
          if (!widget.canChangeProvider) {
            return _singleIcon(provider, primaryIconOffset);
          }
          final visible = mappings.take(3).toList();
          final String next =
              ProviderManifestRegistry.getByProvider(
                mappings[1].providerDomain,
              )?.name ??
              mappings[1].providerDomain;
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              MediaItemProviderIcon._providerPointers.add(event.pointer);
              scheduleMicrotask(
                () => MediaItemProviderIcon._providerPointers.remove(
                  event.pointer,
                ),
              );
            },
            child: GestureDetector(
              onDoubleTap: _cycle,
              onLongPress: () {},
              child: Semantics(
                value: label,
                child: IconButton(
                  tooltip: 'Zu $next wechseln',
                  onPressed: _isCycling || snapshot.hasError ? null : _cycle,
                  style:
                      IconButton.styleFrom(
                        fixedSize: iconArea,
                        enabledMouseCursor: SystemMouseCursors.click,
                        disabledMouseCursor: SystemMouseCursors.basic,
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.standard,
                        backgroundColor: Colors.transparent,
                        disabledBackgroundColor: Colors.transparent,
                      ).copyWith(
                        overlayColor: const WidgetStatePropertyAll<Color>(
                          Colors.transparent,
                        ),
                      ),
                  icon: ExcludeSemantics(
                    child: SizedBox.fromSize(
                      size: iconArea,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Positioned(
                            left: primaryIconOffset.dx,
                            top:
                                primaryIconOffset.dy -
                                (_stackHeight - _stackIconSize) *
                                    widget.size /
                                    _stackIconSize /
                                    2,
                            child: Transform.scale(
                              alignment: Alignment.topLeft,
                              scale: widget.size / _stackIconSize,
                              child: ProviderIconStack(
                                mappings: visible,
                                width:
                                    _stackIconSize +
                                    (visible.length - 1) *
                                        ProviderIconStack.iconOffset,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _singleIcon(String provider, Offset offset) {
    return SizedBox.fromSize(
      size: widget.hitTargetSize,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: offset.dx,
            top: offset.dy,
            child: MediaProviderIcon(
              key: const ValueKey<String>('item-provider-primary'),
              providerLabel:
                  ProviderManifestRegistry.getByProvider(provider)?.name ??
                  provider,
              providerId: provider,
              size: widget.size,
            ),
          ),
        ],
      ),
    );
  }
}

class ProviderIconStack extends StatefulWidget {
  const ProviderIconStack({
    super.key,
    required this.mappings,
    required this.width,
  });

  static const double iconOffset = 16;
  final List<ProviderMapping> mappings;
  final double width;

  @override
  State<ProviderIconStack> createState() => ProviderIconStackState();
}

class ProviderIconStackState extends State<ProviderIconStack>
    with SingleTickerProviderStateMixin {
  static const Duration _switchDuration = Duration(milliseconds: 320);
  static const double _stackHeight = 40;
  static const double _verticalOffset = 5;
  static const List<double> _iconSizes = <double>[24, 20, 18];
  static const List<double> _opacities = <double>[1, 0.82, 0.62];
  late final AnimationController _transition;
  late List<ProviderMapping> _mappings;
  final Map<String, Rect> _startingBounds = <String, Rect>{};
  final Map<String, double> _startingOpacities = <String, double>{};

  // The animation owns only visual positions, never the selected provider.
  @override
  void initState() {
    super.initState();
    _mappings = widget.mappings;
    _transition = AnimationController(
      vsync: this,
      duration: _switchDuration,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant ProviderIconStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mappings.length == widget.mappings.length &&
        oldWidget.mappings.indexed.every(
          (entry) =>
              entry.$2.providerInstance ==
              widget.mappings[entry.$1].providerInstance,
        )) {
      return;
    }
    final Map<String, Rect> currentBounds = <String, Rect>{
      for (final entry in _mappings.indexed)
        entry.$2.providerInstance: _bounds(entry.$2, entry.$1),
    };
    final Map<String, double> currentOpacities = <String, double>{
      for (final entry in _mappings.indexed)
        entry.$2.providerInstance: _opacity(entry.$2, entry.$1),
    };
    _startingBounds
      ..clear()
      ..addAll(currentBounds);
    _startingOpacities
      ..clear()
      ..addAll(currentOpacities);
    _mappings = widget.mappings;
    if (MediaQuery.disableAnimationsOf(context)) {
      _transition.value = 1;
    } else {
      _transition.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  // Clip away covered logo regions so transparent SVGs do not bleed through.
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _transition,
    builder: (context, child) {
      final List<Rect> bounds = <Rect>[
        for (final entry in _mappings.indexed) _bounds(entry.$2, entry.$1),
      ];
      return SizedBox(
        width: widget.width,
        height: _stackHeight,
        child: Stack(
          children: <Widget>[
            for (int index = _mappings.length - 1; index >= 0; index--)
              Positioned.fromRect(
                rect: bounds[index],
                child: ClipPath(
                  clipper: _ProviderStackClipper(
                    bounds: bounds[index],
                    foregroundBounds: bounds
                        .take(index)
                        .toList(growable: false),
                  ),
                  child: Opacity(
                    opacity: _mappings[index].available
                        ? _opacity(_mappings[index], index)
                        : 0.4,
                    child: MediaProviderIcon(
                      key: ValueKey<String>(
                        'mobile-provider-${_mappings[index].providerInstance}',
                      ),
                      providerLabel:
                          ProviderManifestRegistry.getByProvider(
                            _mappings[index].providerDomain,
                          )?.name ??
                          _mappings[index].providerDomain,
                      providerId: _mappings[index].providerDomain,
                      size: bounds[index].width,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  // Retarget from the visible frame, including when another tap interrupts a switch.
  Rect _bounds(ProviderMapping mapping, int index) {
    final Rect target = Rect.fromLTWH(
      index * ProviderIconStack.iconOffset,
      (_stackHeight - _iconSizes[index]) / 2 - index * _verticalOffset,
      _iconSizes[index],
      _iconSizes[index],
    );
    return Rect.lerp(
      _startingBounds[mapping.providerInstance] ?? target,
      target,
      Curves.easeOutCubic.transform(_transition.value),
    )!;
  }

  double _opacity(ProviderMapping mapping, int index) {
    final double start =
        _startingOpacities[mapping.providerInstance] ?? _opacities[index];
    return start +
        (_opacities[index] - start) *
            Curves.easeOutCubic.transform(_transition.value);
  }
}

class _ProviderStackClipper extends CustomClipper<Path> {
  const _ProviderStackClipper({
    required this.bounds,
    required this.foregroundBounds,
  });

  static const double _separation = 1;
  static const Radius _cornerRadius = Radius.circular(6);
  final Rect bounds;
  final List<Rect> foregroundBounds;

  // A transparent gap separates the layers without adding button backgrounds.
  @override
  Path getClip(Size size) {
    Path visible = Path()..addRect(Offset.zero & size);
    for (final Rect foreground in foregroundBounds) {
      final Path covered = Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            foreground.shift(-bounds.topLeft).inflate(_separation),
            _cornerRadius,
          ),
        );
      visible = Path.combine(PathOperation.difference, visible, covered);
    }
    return visible;
  }

  @override
  bool shouldReclip(covariant _ProviderStackClipper oldClipper) =>
      oldClipper.bounds != bounds ||
      oldClipper.foregroundBounds != foregroundBounds;
}
