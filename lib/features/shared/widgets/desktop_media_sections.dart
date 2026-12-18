import 'package:flutter/material.dart';

/// The desktop scrollbar needs the measured height of every section, even
/// when a long track table and short cover rows share the same viewport.
class DesktopMediaSections extends StatelessWidget {
  const DesktopMediaSections({
    super.key,
    required this.sections,
    required this.padding,
    required this.spacing,
  });

  final List<Widget> sections;
  final EdgeInsetsGeometry padding;
  final double spacing;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: padding,
    sliver: SliverMainAxisGroup(
      slivers: [
        for (final (index, section) in sections.indexed)
          DesktopMediaSection(
            key: section.key == null ? null : ValueKey(section.key),
            child: Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : spacing),
              child: section,
            ),
          ),
      ],
    ),
  );
}

/// Reserve the normal layout before building expensive cells. Once a section
/// enters the viewport cache, retain its paging, focus and selection state.
class DesktopMediaSection extends StatefulWidget {
  const DesktopMediaSection({super.key, required this.child});

  final Widget child;

  static bool isContentDeferred(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_SectionVisibility>()
          ?.isDeferred ??
      false;

  @override
  State<DesktopMediaSection> createState() => _DesktopMediaSectionState();
}

class _DesktopMediaSectionState extends State<DesktopMediaSection> {
  bool _hasEnteredCache = false;

  // Reuse the same subtree across scroll offsets until visibility changes.
  @override
  Widget build(BuildContext context) {
    final section = RepaintBoundary(child: widget.child);
    final deferred = SliverToBoxAdapter(
      child: _SectionVisibility(isDeferred: true, child: section),
    );
    final visible = SliverToBoxAdapter(
      child: _SectionVisibility(isDeferred: false, child: section),
    );
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        if (constraints.remainingCacheExtent > 0) _hasEnteredCache = true;
        return _hasEnteredCache ? visible : deferred;
      },
    );
  }
}

class _SectionVisibility extends InheritedWidget {
  const _SectionVisibility({required this.isDeferred, required super.child});

  final bool isDeferred;

  @override
  bool updateShouldNotify(_SectionVisibility oldWidget) =>
      isDeferred != oldWidget.isDeferred;
}
