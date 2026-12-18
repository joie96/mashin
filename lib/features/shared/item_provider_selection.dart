import 'package:flutter/foundation.dart';

import '../../app/session/preferred_provider_controller.dart';
import '../core/core_models.dart';

/// Owns transient mapping order for one loaded object, not a persisted item ID.
class ItemProviderSelection extends ChangeNotifier {
  ItemProviderSelection._(this.item);

  static final Expando<ItemProviderSelection> _selections =
      Expando<ItemProviderSelection>();

  factory ItemProviderSelection.forItem(MediaItem item) =>
      _selections[item] ??= ItemProviderSelection._(item);

  /// A favorite-only copy keeps the current order without sharing listeners.
  /// Independently loaded objects still resolve their own session preference.
  static void copyToFavoriteProjection(MediaItem item, MediaItem projection) {
    final current = _selections[item];
    if (current == null || !current._isInitialized) return;
    assert(identical(item.providerMappings, projection.providerMappings));
    _selections[projection] = ItemProviderSelection._(projection)
      .._isInitialized = true
      .._mappings = current._mappings
      .._availableMappings = current._availableMappings;
  }

  final MediaItem item;
  bool _isInitialized = false;
  List<ProviderMapping> _mappings = const [];
  List<ProviderMapping> _availableMappings = const [];

  // The preference is already in the session snapshot. Read it only on first
  // use so a later settings change cannot overwrite a manual selection.
  void initialize() {
    if (_isInitialized) return;
    _isInitialized = true;
    if (item.providerMappings.isEmpty) return;
    final preferred = PreferredProviderController.instance.preferredProvider;
    final candidates = <ProviderMapping>[];
    ProviderMapping? preferredInstance;
    ProviderMapping? preferredDomain;
    ProviderMapping? firstAvailable;
    for (final mapping in item.providerMappings) {
      if (mapping.providerInstance.isEmpty ||
          mapping.providerInstance == 'library' ||
          mapping.providerDomain == 'library' ||
          mapping.itemId.isEmpty) {
        continue;
      }
      candidates.add(mapping);
      if (!mapping.available) continue;
      firstAvailable ??= mapping;
      if (mapping.providerInstance == preferred?.providerInstance) {
        preferredInstance ??= mapping;
      }
      if (mapping.providerDomain == preferred?.providerDomain) {
        preferredDomain ??= mapping;
      }
    }
    final target = preferredInstance ?? preferredDomain ?? firstAvailable;
    _setOrder(candidates, target);
  }

  void cycle() {
    initialize();
    if (!canCycle) return;
    _setOrder(_mappings, _availableMappings[1]);
    notifyListeners();
  }

  // Routing uses the original item until a provider control or action initializes it.
  List<ProviderMapping> get mappings => _mappings;
  List<ProviderMapping> get availableMappings => _availableMappings;
  ProviderMapping? get selected => _availableMappings.firstOrNull;
  bool get canCycle => _availableMappings.length > 1;

  ({String itemId, String provider}) get selectedIdentity {
    final mapping = selected;
    return (
      itemId: mapping?.itemId ?? item.itemId,
      provider: mapping?.providerInstance ?? item.provider,
    );
  }

  String? get selectedUri {
    final mapping = selected;
    if (mapping == null) return item.uri;
    return '${mapping.providerInstance}://${mediaTypeToJson(item.mediaType)}/${mapping.itemId}';
  }

  // Keep unavailable entries in the command payload, but skip them when cycling.
  void _setOrder(List<ProviderMapping> mappings, ProviderMapping? first) {
    final index = first == null ? 0 : mappings.indexOf(first);
    _mappings = List<ProviderMapping>.unmodifiable(
      index <= 0
          ? mappings
          : mappings.skip(index).followedBy(mappings.take(index)),
    );
    _availableMappings = _mappings.every((mapping) => mapping.available)
        ? _mappings
        : List<ProviderMapping>.unmodifiable(
            _mappings.where((mapping) => mapping.available),
          );
  }
}
