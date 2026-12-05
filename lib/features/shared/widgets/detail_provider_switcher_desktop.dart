import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import 'detail_provider_switcher_base.dart';
import 'media_provider_icon.dart';

class DetailProviderSwitcherDesktop extends DetailProviderSwitcher {
  const DetailProviderSwitcherDesktop({
    super.key,
    required super.selection,
    required super.onSelected,
    required super.isLoading,
    super.item,
  });

  @override
  State<DetailProviderSwitcherDesktop> createState() =>
      _DetailProviderSwitcherDesktopState();
}

class _DetailProviderSwitcherDesktopState
    extends DetailProviderSwitcherState<DetailProviderSwitcherDesktop> {
  @override
  double get buttonWidth => 40;

  @override
  Widget buildSwitcher(List<ProviderMapping> mappings) => _DesktopProviderRow(
    mappings: mappings,
    selectedProvider: widget.selection.selectedProvider,
    isEnabled: isEnabled,
    onSelected: select,
  );
}

class _DesktopProviderRow extends StatefulWidget {
  const _DesktopProviderRow({
    required this.mappings,
    required this.selectedProvider,
    required this.isEnabled,
    required this.onSelected,
  });

  final List<ProviderMapping> mappings;
  final String selectedProvider;
  final bool isEnabled;
  final Future<void> Function(ProviderMapping) onSelected;

  @override
  State<_DesktopProviderRow> createState() => _DesktopProviderRowState();
}

class _DesktopProviderRowState extends State<_DesktopProviderRow> {
  static const double _cellWidth = 40;
  static const double _cellHeight = 48;
  static const Duration _switchDuration = Duration(milliseconds: 320);
  static const double _hoverScale = 1.5;
  static const Duration _hoverDuration = Duration(milliseconds: 140);
  late List<ProviderMapping> _orderedMappings;
  String? _hoveredProvider;

  // Preserve the other providers' positions when the selection swaps with the front.
  @override
  void initState() {
    super.initState();
    _orderedMappings = widget.mappings.toList();
  }

  @override
  void didUpdateWidget(covariant _DesktopProviderRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Map<String, ProviderMapping> current = <String, ProviderMapping>{
      for (final mapping in widget.mappings) mapping.providerInstance: mapping,
    };
    _orderedMappings = <ProviderMapping>[
      for (final mapping in _orderedMappings)
        if (current.remove(mapping.providerInstance)
            case final ProviderMapping updated)
          updated,
      ...current.values,
    ];
    final int selectedIndex = _orderedMappings.indexWhere(
      (mapping) => mapping.providerInstance == widget.selectedProvider,
    );
    if (selectedIndex > 0) {
      final ProviderMapping previous = _orderedMappings.first;
      _orderedMappings[0] = _orderedMappings[selectedIndex];
      _orderedMappings[selectedIndex] = previous;
    }
  }

  // Hover affects only the icon, not its position or hit area.
  void _setHoveredProvider(String? provider) {
    if (_hoveredProvider == provider) return;
    setState(() => _hoveredProvider = provider);
  }

  // Wrap without scrolling if a header cannot fit every provider on one line.
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final int columns = constraints.maxWidth.isFinite
          ? (constraints.maxWidth / _cellWidth).floor().clamp(
              1,
              _orderedMappings.length,
            )
          : _orderedMappings.length;
      final double cellWidth = constraints.maxWidth
          .clamp(0, _cellWidth)
          .toDouble();
      final Duration duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : _switchDuration;
      return SizedBox(
        width: columns * cellWidth,
        height:
            ((_orderedMappings.length + columns - 1) ~/ columns) * _cellHeight,
        child: Stack(
          children: <Widget>[
            for (final entry in _orderedMappings.indexed)
              AnimatedPositioned(
                key: ValueKey<String>(
                  'provider-position-${entry.$2.providerInstance}',
                ),
                duration: duration,
                curve: Curves.easeOutCubic,
                left: (entry.$1 % columns) * cellWidth,
                top: (entry.$1 ~/ columns) * _cellHeight,
                width: cellWidth,
                height: _cellHeight,
                child: MouseRegion(
                  onEnter: (_) =>
                      _setHoveredProvider(entry.$2.providerInstance),
                  onExit: (_) => _setHoveredProvider(null),
                  child: Semantics(
                    selected:
                        entry.$2.providerInstance == widget.selectedProvider,
                    child: IconButton(
                      key: ValueKey<String>(entry.$2.providerInstance),
                      tooltip: _providerTooltip(entry.$2),
                      onPressed:
                          widget.isEnabled &&
                              entry.$2.available &&
                              entry.$2.providerInstance !=
                                  widget.selectedProvider
                          ? () => widget.onSelected(entry.$2)
                          : null,
                      style:
                          IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.standard,
                            backgroundColor: Colors.transparent,
                            disabledBackgroundColor: Colors.transparent,
                            side: BorderSide.none,
                          ).copyWith(
                            overlayColor: const WidgetStatePropertyAll<Color>(
                              Colors.transparent,
                            ),
                          ),
                      icon: TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          end:
                              entry.$2.providerInstance ==
                                  widget.selectedProvider
                              ? 24
                              : 16,
                        ),
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        builder: (context, size, child) => AnimatedScale(
                          scale:
                              _hoveredProvider == entry.$2.providerInstance &&
                                  widget.isEnabled &&
                                  entry.$2.available &&
                                  entry.$2.providerInstance !=
                                      widget.selectedProvider
                              ? _hoverScale
                              : 1,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : _hoverDuration,
                          curve: Curves.easeOutCubic,
                          child: Opacity(
                            opacity: entry.$2.available ? 1 : 0.4,
                            child: MediaProviderIcon(
                              key: ValueKey<String>(
                                'desktop-provider-${entry.$2.providerInstance}',
                              ),
                              providerLabel: entry.$2.providerDomain,
                              providerId: entry.$2.providerDomain,
                              size: size,
                            ),
                          ),
                        ),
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
  // Provider action labels.
  String _providerTooltip(ProviderMapping mapping) {
    final String label =
        ProviderManifestRegistry.getByProvider(mapping.providerDomain)?.name ??
        mapping.providerDomain;
    return mapping.available &&
            mapping.providerInstance != widget.selectedProvider
        ? 'Zu $label wechseln'
        : label;
  }
}
