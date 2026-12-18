import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../../../app/theme/app_theme.dart';
import 'selection_controller.dart';

/// One section owns the selection and only materializes items for a command
/// or an explicit selection callback. Viewport rows subscribe independently.
class MobileSectionSelectionState<T> extends ChangeNotifier {
  final Set<int> _selectedIndexes = <int>{};
  final SelectionController _overlay = SelectionController.instance;
  List<T> _items = const [];
  int _itemCount = 0;
  bool _isDisposed = false;
  ValueChanged<List<T>>? _onSelectionMenuTap;
  ValueChanged<List<T>>? _onSelectionChanged;

  // Parent rebuilds already update mounted rows. Only the overlay needs
  // synchronization when a refresh changes the available selection.
  void updateItems(
    List<T> items, {
    required ValueChanged<List<T>>? onSelectionMenuTap,
    ValueChanged<List<T>>? onSelectionChanged,
  }) {
    final previousCount = _itemCount;
    _items = items;
    _itemCount = items.length;
    _onSelectionMenuTap = onSelectionMenuTap;
    _onSelectionChanged = onSelectionChanged;
    if (_selectedIndexes.isEmpty) return;
    if (_itemCount < previousCount) {
      _selectedIndexes.removeWhere((index) => index >= _itemCount);
    }
    _syncOverlay();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _overlay.deactivate(this);
    super.dispose();
  }

  // Selection commands preserve the order of individual taps.
  void select(int index) {
    if (index < 0 || index >= _items.length) return;
    if (_selectedIndexes.add(index)) _publishSelection();
  }

  void toggle(int index) {
    if (index < 0 || index >= _items.length) return;
    if (!_selectedIndexes.remove(index)) _selectedIndexes.add(index);
    _publishSelection();
  }

  void _toggleAll() {
    final shouldSelectAll = _selectedIndexes.length != _items.length;
    _selectedIndexes.clear();
    if (shouldSelectAll) {
      for (var index = 0; index < _items.length; index++) {
        _selectedIndexes.add(index);
      }
    }
    _publishSelection();
  }

  // Another section may take ownership during a build and close us later.
  void _clear() {
    if (_isDisposed || _selectedIndexes.isEmpty) return;
    _selectedIndexes.clear();
    _publishSelection();
  }

  void _showSelectionMenu() {
    if (_selectedIndexes.isNotEmpty) {
      _onSelectionMenuTap?.call(_selectedItems());
    }
  }

  // Row projections and command payloads.
  bool get isSelectionModeActive => _selectedIndexes.isNotEmpty;

  bool isSelected(int index) => _selectedIndexes.contains(index);

  List<T> _selectedItems() => [
    for (final index in _selectedIndexes)
      if (index < _items.length) _items[index],
  ];

  // The overlay and the rows always read the same selection.
  void _publishSelection() {
    _syncOverlay();
    notifyListeners();
    _onSelectionChanged?.call(_selectedItems());
  }

  void _syncOverlay() {
    final count = _selectedIndexes.length;
    if (count == 0) {
      _overlay.deactivate(this);
      return;
    }
    _overlay.activate(
      owner: this,
      registration: SelectionSessionRegistration(
        allSelected: count == _items.length,
        selectedCount: count,
        itemTypeLabel: selectionTypeLabel(T, count),
        onToggleAll: _toggleAll,
        onMenuTap: _onSelectionMenuTap == null ? null : _showSelectionMenu,
        onClose: _clear,
      ),
    );
  }
}

/// Switching modes affects all visible rows. Subsequent taps only affect
/// the row whose check mark changed.
class MobileSectionSelectionBuilder<T> extends StatefulWidget {
  final MobileSectionSelectionState<T> selection;
  final int index;
  final Widget Function(bool isSelected, bool isSelectionModeActive) builder;

  const MobileSectionSelectionBuilder({
    super.key,
    required this.selection,
    required this.index,
    required this.builder,
  });

  @override
  State<MobileSectionSelectionBuilder<T>> createState() =>
      _MobileSectionSelectionBuilderState<T>();
}

class _MobileSectionSelectionBuilderState<T>
    extends State<MobileSectionSelectionBuilder<T>> {
  late bool _isSelected;
  late bool _isSelectionModeActive;

  // Slivers recycle rows when the parent replaces or reorders its items.
  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(MobileSectionSelectionBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      oldWidget.selection.removeListener(_onSelectionChanged);
      widget.selection.addListener(_onSelectionChanged);
    }
  }

  @override
  void dispose() {
    widget.selection.removeListener(_onSelectionChanged);
    super.dispose();
  }

  void _onSelectionChanged() {
    if (_isSelected != widget.selection.isSelected(widget.index) ||
        _isSelectionModeActive != widget.selection.isSelectionModeActive) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    _isSelected = widget.selection.isSelected(widget.index);
    _isSelectionModeActive = widget.selection.isSelectionModeActive;
    return widget.builder(_isSelected, _isSelectionModeActive);
  }
}

class MobileSelectionCheckBox extends StatelessWidget {
  final bool isChecked;
  final bool isVisible;
  final VoidCallback? onTap;

  const MobileSelectionCheckBox({
    super.key,
    required this.isChecked,
    required this.isVisible,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return IgnorePointer(
      ignoring: !isVisible,
      child: GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: isVisible ? 1 : 0,
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: isChecked ? colors.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isChecked ? colors.accent : colors.textSecondary,
                width: 0.9,
              ),
            ),
            child: isChecked
                ? Icon(
                    Icons.check,
                    size: 14,
                    color: Theme.of(context).colorScheme.onPrimary,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class MobileSelectableSectionItem extends StatefulWidget {
  final bool selectionModeActive;
  final bool isSelected;
  final bool showSelectionIndicator;
  final VoidCallback onLongPress;
  final VoidCallback onToggleSelection;
  final VoidCallback? onTap;
  final Widget child;

  const MobileSelectableSectionItem._({
    required this.selectionModeActive,
    required this.isSelected,
    required this.showSelectionIndicator,
    required this.onLongPress,
    required this.onToggleSelection,
    this.onTap,
    required this.child,
  });

  // Keep the media card mounted when only its selection feedback changes.
  static Widget forIndex<T>({
    required MobileSectionSelectionState<T> selection,
    required int index,
    required Widget child,
    bool showSelectionIndicator = true,
    VoidCallback? onTap,
  }) => MobileSectionSelectionBuilder<T>(
    selection: selection,
    index: index,
    builder: (isSelected, isSelectionModeActive) =>
        MobileSelectableSectionItem._(
          selectionModeActive: isSelectionModeActive,
          isSelected: isSelected,
          showSelectionIndicator: showSelectionIndicator,
          onLongPress: () => selection.select(index),
          onToggleSelection: () => selection.toggle(index),
          onTap: onTap,
          child: child,
        ),
  );

  @override
  State<MobileSelectableSectionItem> createState() =>
      _MobileSelectableSectionItemState();
}

class _MobileSelectableSectionItemState
    extends State<MobileSelectableSectionItem>
    with SingleTickerProviderStateMixin {
  static const Duration _pressToSelectionDuration = Duration(milliseconds: 380);
  static const Duration _releaseDuration = Duration(milliseconds: 160);
  static final _coverScaleTween = Tween<double>(
    begin: 1,
    end: 0.85,
  ).chain(CurveTween(curve: Curves.easeInOutCubic));

  bool _isPressed = false;
  bool _isDragging = false;
  Offset? _pointerDownPosition;
  late final AnimationController _pressController;
  late final Animation<double> _coverScale;

  // Only the cover transforms listen to ticks. A recycled selected item
  // starts at its selected size without replaying the press animation.
  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      vsync: this,
      value: widget.isSelected ? 1 : 0,
      duration: _pressToSelectionDuration,
      reverseDuration: _releaseDuration,
    );
    _coverScale = _pressController.drive(_coverScaleTween);
  }

  @override
  void didUpdateWidget(covariant MobileSelectableSectionItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isSelected != widget.isSelected) {
      if (widget.isSelected) {
        _pressController.forward();
      } else if (!_isPressed) {
        _pressController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _pressController.dispose();
    super.dispose();
  }

  // Scrolling cancels temporary press feedback but keeps selection intact.
  void _setPressed(bool isPressed) {
    if (!mounted ||
        _isPressed == isPressed ||
        (isPressed && widget.isSelected)) {
      return;
    }
    _isPressed = isPressed;
    if (isPressed) {
      _pressController.forward();
    } else if (!widget.isSelected) {
      _pressController.reverse();
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!mounted) {
      return;
    }
    _pointerDownPosition = event.position;
    _isDragging = false;
    _setPressed(true);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final Offset? downPosition = _pointerDownPosition;
    if (!mounted || _isDragging || downPosition == null) {
      return;
    }
    if ((event.position - downPosition).distance <= kTouchSlop) {
      return;
    }
    _isDragging = true;
    _setPressed(false);
  }

  void _handlePointerEnd() {
    _pointerDownPosition = null;
    _setPressed(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;

    return GestureDetector(
      behavior: HitTestBehavior.deferToChild,
      onLongPress: widget.onLongPress,
      onTap: widget.selectionModeActive
          ? widget.onToggleSelection
          : widget.onTap,
      child: Listener(
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: (_) => _handlePointerEnd(),
        onPointerCancel: (_) => _handlePointerEnd(),
        child: Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            Positioned.fill(
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: widget.isSelected ? 1 : 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.selection,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            MobileSectionSelectionScope(
              isSelected: widget.isSelected,
              coverScale: _coverScale,
              child: AbsorbPointer(
                absorbing: widget.selectionModeActive,
                child: widget.child,
              ),
            ),
            if (widget.showSelectionIndicator)
              Positioned(
                top: 4,
                right: 4,
                child: IgnorePointer(
                  ignoring: !widget.selectionModeActive,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: widget.selectionModeActive ? 1 : 0,
                    child: GestureDetector(
                      onTap: widget.onToggleSelection,
                      child: Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: widget.isSelected
                              ? colors.accent
                              : Colors.transparent,
                          border: Border.all(
                            color: widget.isSelected
                                ? colors.accent
                                : colors.textSecondary,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: widget.isSelected
                            ? Icon(
                                Icons.check,
                                size: 14,
                                color: Theme.of(context).colorScheme.onPrimary,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class MobileSectionSelectionScope extends InheritedWidget {
  final bool isSelected;
  final Animation<double> coverScale;

  const MobileSectionSelectionScope({
    super.key,
    required this.isSelected,
    required this.coverScale,
    required super.child,
  });

  static bool isSelectedOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<MobileSectionSelectionScope>()
            ?.isSelected ??
        false;
  }

  static Animation<double> coverScaleOf(BuildContext context) {
    final MobileSectionSelectionScope? scope = context
        .dependOnInheritedWidgetOfExactType<MobileSectionSelectionScope>();
    return scope?.coverScale ?? const AlwaysStoppedAnimation<double>(1);
  }

  @override
  bool updateShouldNotify(MobileSectionSelectionScope oldWidget) {
    return isSelected != oldWidget.isSelected ||
        coverScale != oldWidget.coverScale;
  }
}
