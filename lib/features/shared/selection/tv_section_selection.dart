import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_models.dart';
import '../context_menu/context_menu_controller.dart';
import '../context_menu/context_menu_tv.dart';

typedef TvSelectionActions = List<ContextMenuAction> Function(List<MediaItem>);

class TvSectionSelection extends InheritedNotifier<TvSelectionController> {
  const TvSectionSelection({
    super.key,
    required TvSelectionController controller,
    required super.child,
  }) : super(notifier: controller);

  static TvSelectionController? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TvSectionSelection>()
      ?.notifier;
}

class TvSelectionController extends ChangeNotifier {
  final _selected = <Object, MediaItem>{};

  bool get isActive => _selected.isNotEmpty;
  List<MediaItem> get items => List.unmodifiable(_selected.values);
  Set<Object> get selectedKeys => Set.unmodifiable(_selected.keys);

  bool isSelected(MediaItem item, {Object? key}) =>
      _selected.containsKey(key ?? _identity(item));

  // Selection stays stable when a shelf rebuilds with new media instances.
  void toggle(MediaItem item, {Object? key}) {
    final identity = key ?? _identity(item);
    if (_selected.remove(identity) == null) _selected[identity] = item;
    notifyListeners();
  }

  void clear() {
    if (!isActive) return;
    _selected.clear();
    notifyListeners();
  }

  (MediaType, String, String) _identity(MediaItem item) =>
      (item.mediaType, item.provider, item.itemId);
}

class TvSelectableItem extends StatefulWidget {
  const TvSelectableItem({
    super.key,
    required this.item,
    required this.buildActions,
    required this.onOpen,
    required this.builder,
    this.selectionKey,
    this.indicatorAlignment = Alignment.topRight,
  });

  final MediaItem item;
  final Object? selectionKey;
  final TvSelectionActions buildActions;
  final VoidCallback onOpen;
  final Alignment indicatorAlignment;
  final Widget Function(
    double scale,
    bool isSelected,
    bool isSelecting,
    VoidCallback onPressed,
  )
  builder;

  @override
  State<TvSelectableItem> createState() => _TvSelectableItemState();
}

class _TvSelectableItemState extends State<TvSelectableItem>
    with SingleTickerProviderStateMixin {
  static const _holdDuration = Duration(milliseconds: 380);
  AnimationController? _pressController;
  LogicalKeyboardKey? _heldKey;
  Timer? _holdTimer;

  // Only cards that have been pressed or selected need their own ticker.
  AnimationController get _press => _pressController ??= AnimationController(
    vsync: this,
    duration: _holdDuration,
    reverseDuration: const Duration(milliseconds: 160),
  );

  @override
  void dispose() {
    _holdTimer?.cancel();
    _pressController?.dispose();
    super.dispose();
  }

  bool _isSelected(TvSelectionController selection) =>
      selection.isSelected(widget.item, key: widget.selectionKey);

  void _toggle(TvSelectionController selection) =>
      selection.toggle(widget.item, key: widget.selectionKey);

  // A completed hold either starts selection or opens its menu.
  KeyEventResult _handleKey(KeyEvent event, TvSelectionController selection) {
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.select &&
        key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && _heldKey == null) {
      _heldKey = key;
      if (!_isSelected(selection)) {
        if (_pressController == null) {
          setState(() {
            _press.forward();
          });
        } else {
          _press.forward();
        }
      }
      _holdTimer = Timer(_holdDuration, () {
        _holdTimer = null;
        if (selection.isActive) {
          unawaited(_showMenu(selection, event.physicalKey));
        } else {
          _toggle(selection);
        }
      });
    } else if (event is KeyUpEvent && _heldKey == key) {
      final isShortPress = _holdTimer != null;
      if (isShortPress && selection.isActive) {
        _toggle(selection);
        _cancelHold(selection);
        return KeyEventResult.handled;
      }
      _cancelHold(selection);
      if (isShortPress) _activate(selection);
    }
    return KeyEventResult.handled;
  }

  void _cancelHold(TvSelectionController selection) {
    if (_heldKey == null) return;
    _heldKey = null;
    _holdTimer?.cancel();
    _holdTimer = null;
    if (!_isSelected(selection)) _pressController?.reverse();
  }

  void _activate(TvSelectionController selection) {
    if (selection.isActive) {
      _toggle(selection);
    } else {
      widget.onOpen();
    }
  }

  Future<void> _showMenu(
    TvSelectionController selection,
    PhysicalKeyboardKey openingKey,
  ) async {
    final items = selection.items;
    final action = await showTvContextMenu(
      context: context,
      title: items.length == 1 ? items.single.name : '${items.length} ausgewählt',
      actions: widget.buildActions(items),
      openingKey: openingKey,
    );
    if (action == null || !mounted) return;
    try {
      await action.onSelected();
      if (mounted) selection.clear();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Aktion konnte nicht ausgeführt werden.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selection = TvSectionSelection.of(context);
    if (selection == null) {
      return widget.builder(1, false, false, widget.onOpen);
    }
    final isSelected = _isSelected(selection);
    if (isSelected &&
        !_press.isCompleted &&
        _press.status != AnimationStatus.forward) {
      _press.forward();
    } else if (!isSelected &&
        _pressController != null &&
        _heldKey == null &&
        !_press.isDismissed &&
        _press.status != AnimationStatus.reverse) {
      _press.reverse();
    }
    final colors = context.mashinColors;
    final press = _pressController ?? kAlwaysDismissedAnimation;
    return Focus(
      canRequestFocus: false,
      onFocusChange: (hasFocus) {
        if (!hasFocus) _cancelHold(selection);
      },
      onKeyEvent: (_, event) => _handleKey(event, selection),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          AnimatedBuilder(
            animation: press,
            builder: (_, _) => widget.builder(
              1 - 0.15 * Curves.easeInOutCubic.transform(press.value),
              isSelected,
              selection.isActive,
              () => _activate(selection),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: widget.indicatorAlignment == Alignment.centerRight
                    ? const EdgeInsets.only(right: 8)
                    : const EdgeInsets.only(top: 4, right: 4),
                child: Align(
                  alignment: widget.indicatorAlignment,
                  child: AnimatedOpacity(
                    opacity: selection.isActive ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      key: const ValueKey('tv-selection-indicator'),
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isSelected ? colors.accent : colors.bgPrimary,
                        border: Border.all(
                          color: isSelected ? colors.accent : colors.textSecondary,
                        ),
                      ),
                      child: isSelected
                          ? Icon(Icons.check, size: 14, color: colors.onAccent)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
