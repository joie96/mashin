import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import '../detail_provider_selection.dart';
import 'media_provider_icon.dart';

abstract class DetailProviderSwitcher extends StatefulWidget {
  const DetailProviderSwitcher({
    super.key,
    required this.selection,
    required this.onSelected,
    required this.isLoading,
    this.item,
  });

  final DetailProviderSelection selection;
  final Future<void> Function(ProviderMapping) onSelected;
  final bool isLoading;
  final MediaItem? item;
}

abstract class DetailProviderSwitcherState<
  Switcher extends DetailProviderSwitcher
>
    extends State<Switcher> {
  static const double _selectedIconSize = 24;
  static const double _buttonHeight = 48;
  double get buttonWidth;

  bool _isSelecting = false;

  bool get isEnabled => !widget.isLoading && !_isSelecting;

  // Keep duplicate taps out while the preference and section requests complete.
  Future<void> select(ProviderMapping mapping) async {
    if (_isSelecting || widget.isLoading) return;
    setState(() => _isSelecting = true);
    try {
      await widget.onSelected(mapping);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Provider konnte nicht gewechselt werden.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSelecting = false);
    }
  }

  // The original item is only used for an unmapped provider's existing icon.
  @override
  Widget build(BuildContext context) {
    final List<ProviderMapping> mappings = widget.selection.mappings;
    if (mappings.isEmpty) {
      final String? provider = widget.item?.provider;
      if (provider == null || provider == 'library') {
        return const SizedBox.shrink();
      }
      return Tooltip(
        message:
            ProviderManifestRegistry.getByProvider(provider)?.name ?? provider,
        child: SizedBox(
          width: buttonWidth,
          height: _buttonHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: MediaProviderIcon(
                providerLabel: provider,
                providerId: provider,
                size: _selectedIconSize,
              ),
            ),
          ),
        ),
      );
    }
    return buildSwitcher(mappings);
  }

  Widget buildSwitcher(List<ProviderMapping> mappings);
}
