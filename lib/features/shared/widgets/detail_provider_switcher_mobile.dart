import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import 'detail_provider_switcher_base.dart';
import 'media_item_provider_icon.dart';

class DetailProviderSwitcherMobile extends DetailProviderSwitcher {
  static const double width = _DetailProviderSwitcherMobileState._buttonWidth;

  const DetailProviderSwitcherMobile({
    super.key,
    required super.selection,
    required super.onSelected,
    required super.isLoading,
    super.item,
  });

  @override
  State<DetailProviderSwitcherMobile> createState() =>
      _DetailProviderSwitcherMobileState();
}

class _DetailProviderSwitcherMobileState
    extends DetailProviderSwitcherState<DetailProviderSwitcherMobile> {
  static const int _visibleProviderCount = 3;
  static const double _contentWidth =
      24 + (_visibleProviderCount - 1) * ProviderIconStack.iconOffset;
  static const double _buttonWidth = _contentWidth + 16;

  @override
  double get buttonWidth => _buttonWidth;

  // A single button advances through the providers shown behind the active icon.
  @override
  Widget buildSwitcher(List<ProviderMapping> mappings) {
    final List<ProviderMapping> availableMappings = mappings
        .where((mapping) => mapping.available)
        .toList(growable: false);
    final List<ProviderMapping> visibleMappings =
        (availableMappings.isEmpty ? mappings : availableMappings)
            .take(_visibleProviderCount)
            .toList(growable: false);
    final ProviderMapping? next = widget.selection.nextProvider;
    final String activeLabel = _providerLabel(visibleMappings.first);

    return Semantics(
      value: activeLabel,
      child: IconButton(
        key: const ValueKey<String>('detail-provider-cycle'),
        tooltip: next == null
            ? activeLabel
            : 'Zu ${_providerLabel(next)} wechseln',
        onPressed: next == null || !isEnabled ? null : () => select(next),
        style:
            IconButton.styleFrom(
              fixedSize: const Size(_buttonWidth, 48),
              enabledMouseCursor: SystemMouseCursors.click,
              disabledMouseCursor: SystemMouseCursors.basic,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              side: BorderSide.none,
            ).copyWith(
              overlayColor: const WidgetStatePropertyAll<Color>(
                Colors.transparent,
              ),
            ),
        icon: ExcludeSemantics(
          child: ProviderIconStack(
            mappings: visibleMappings,
            width: _contentWidth,
          ),
        ),
      ),
    );
  }

  // Provider labels.
  String _providerLabel(ProviderMapping mapping) =>
      ProviderManifestRegistry.getByProvider(mapping.providerDomain)?.name ??
      mapping.providerDomain;
}
