import 'package:flutter/material.dart';

/// Lazily mounts horizontal shelves in the vertical viewport. Their scroll
/// offsets live in the enclosing page's storage while inactive shelves recycle.
class MobileMediaSections extends StatelessWidget {
  const MobileMediaSections({
    required PageStorageKey<String> key,
    required this.sections,
  }) : super(key: key);

  final List<Widget> sections;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    sliver: SliverList.list(
      addSemanticIndexes: false,
      children: [
        for (final (index, section) in sections.indexed)
          Padding(
            key: PageStorageKey<Object>(section.key ?? index),
            padding: EdgeInsets.only(top: index == 0 ? 0 : 32),
            child: section,
          ),
      ],
    ),
  );
}
