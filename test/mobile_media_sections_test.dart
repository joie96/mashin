import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/features/shared/detail_page_lifecycle.dart';
import 'package:mashin/features/shared/widgets/mobile_media_sections.dart';

void main() {
  testWidgets(
    'a covered media page refreshes once on return without rebuilding',
    (tester) async {
      var builds = 0;
      var refreshes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: RefreshOnRouteReturn(
            onReturn: () => refreshes++,
            child: Builder(
              builder: (context) {
                builds++;
                return const Text('Shelf');
              },
            ),
          ),
        ),
      );
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push<void>(
        MaterialPageRoute(builder: (context) => const Text('Details')),
      );
      await tester.pumpAndSettle();
      expect(refreshes, 0);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(refreshes, 1);
      expect(builds, 1);
    },
  );

  testWidgets('recycled sections restore horizontal offsets by section key', (
    tester,
  ) async {
    final vertical = ScrollController();
    addTearDown(vertical.dispose);
    final visits = <int>{};
    Future<void> mount(List<int> order) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 360,
              height: 360,
              child: CustomScrollView(
                controller: vertical,
                scrollCacheExtent: const ScrollCacheExtent.pixels(0),
                slivers: [
                  MobileMediaSections(
                    key: const PageStorageKey('test'),
                    sections: [
                      for (final section in order)
                        Builder(
                          key: ValueKey(section),
                          builder: (context) {
                            visits.add(section);
                            return SizedBox(
                              height: 120,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: 20,
                                itemExtent: 100,
                                itemBuilder: (_, index) =>
                                    Text('Item $section-$index'),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder section(int index) =>
        find.byKey(ValueKey(index), skipOffstage: false);
    ScrollPosition horizontal(int index) => tester
        .state<ScrollableState>(
          find.descendant(
            of: section(index),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    final order = List.generate(40, (index) => index);
    await mount(order);
    expect(visits.length, lessThan(5));
    horizontal(0).jumpTo(280);
    await tester.pumpAndSettle();
    vertical.jumpTo(2200);
    await tester.pumpAndSettle();
    expect(section(0), findsNothing);
    await mount([1, 0, ...order.skip(2)]);
    vertical.jumpTo(0);
    await tester.pumpAndSettle();
    expect(horizontal(0).pixels, 280);
    expect(horizontal(1).pixels, 0);
    expect(tester.takeException(), isNull);
  });
}
