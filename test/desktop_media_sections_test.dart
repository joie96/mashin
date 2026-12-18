import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/features/shared/widgets/desktop_media_sections.dart';

void main() {
  testWidgets('a tall table does not distort the scrollbar above short rows', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: const [
            DesktopMediaSections(
              padding: EdgeInsets.zero,
              spacing: 20,
              sections: [
                SizedBox(height: 1100),
                SizedBox(height: 240),
                SizedBox(height: 180),
              ],
            ),
          ],
        ),
      ),
    );
    final position = controller.position;
    final expectedExtent = 1560 - position.viewportDimension;
    for (final offset in [0.0, expectedExtent, 400.0, 0.0]) {
      controller.jumpTo(offset);
      await tester.pump();
      expect(position.maxScrollExtent, expectedExtent);
    }
  });

  testWidgets('desktop cells mount on demand and retain visited pages', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final visits = <int>[];
    final sections = List.generate(
      30,
      (index) => Builder(
        key: ValueKey(index),
        builder: (context) {
          if (DesktopMediaSection.isContentDeferred(context)) {
            return const SizedBox(height: 180);
          }
          visits.add(index);
          return SizedBox(height: 180, child: Text('Row $index'));
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            DesktopMediaSections(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              spacing: 20,
              sections: sections,
            ),
          ],
        ),
      ),
    );
    expect(visits.length, lessThan(5));
    expect(tester.getTopLeft(find.text('Row 1')), const Offset(20, 200));
    final first = tester.element(find.byKey(const ValueKey(0)));
    controller.jumpTo(2000);
    await tester.pumpAndSettle();
    expect(find.text('Row 10'), findsOneWidget);
    expect(visits, isNot(contains(29)));
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.element(find.byKey(const ValueKey(0))), same(first));
    expect(visits.where((index) => index == 0), hasLength(1));
  });
}
