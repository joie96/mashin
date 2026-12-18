import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/features/shared/widgets/desktop_media_pager.dart';

void main() {
  Widget pager(int page, {int count = 5, bool disableAnimations = false}) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Center(
          child: SizedBox(
            width: 400,
            height: 100,
            child: DesktopMediaPager(
              transition: DesktopPageTransition.slideAndFade,
              pageIndex: page,
              pageCount: count,
              shouldPrebuildNextPage: true,
              pageBuilder: (index) => Text('Page $index'),
            ),
          ),
        ),
      ),
    );
  }

  double pageOpacity(WidgetTester tester, Finder page) => tester
      .widget<Opacity>(
        find.ancestor(of: page, matching: find.byType(Opacity)).first,
      )
      .opacity;

  testWidgets('the old row fades out before the prepared page fades in', (
    tester,
  ) async {
    await tester.pumpWidget(pager(0));
    await tester.pumpAndSettle();
    final first = find.text('Page 0');
    final second = find.text('Page 1');
    final initial = tester.getTopLeft(first);
    final prepared = tester.element(find.text('Page 1', skipOffstage: false));
    expect(second, findsNothing);
    expect(find.text('Page 2', skipOffstage: false), findsNothing);

    await tester.pumpWidget(pager(1));
    final half = Curves.easeInOutCubic.transform(0.5);
    await tester.pump(const Duration(milliseconds: 110));
    expect(second, findsNothing);
    expect(pageOpacity(tester, first), closeTo(1 - half, 0.001));
    expect(tester.getTopLeft(first).dx, closeTo(initial.dx - 50 * half, 0.01));

    await tester.pump(const Duration(milliseconds: 110));
    expect(first, findsNothing);
    expect(tester.element(second), same(prepared));
    expect(pageOpacity(tester, second), 0);
    expect(tester.getTopLeft(second), initial + const Offset(50, 0));

    await tester.pump(const Duration(milliseconds: 110));
    expect(pageOpacity(tester, second), closeTo(half, 0.001));
    expect(
      tester.getTopLeft(second).dx,
      closeTo(initial.dx + 50 * (1 - half), 0.01),
    );
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getTopLeft(second), initial);
    expect(pageOpacity(tester, second), 1);
    await tester.pumpAndSettle();
    expect(find.text('Page 0', skipOffstage: false), findsNothing);
    expect(find.text('Page 2', skipOffstage: false), findsOneWidget);
  });

  testWidgets('paging reuses page content until the section changes', (
    tester,
  ) async {
    final builds = <int>[];
    Widget section(int index, String title) => MaterialApp(
      home: DesktopMediaPager(
        transition: DesktopPageTransition.slideAndFade,
        pageIndex: index,
        pageCount: 3,
        pageBuilder: (page) {
          builds.add(page);
          return Text('$title $page');
        },
      ),
    );
    await tester.pumpWidget(section(0, 'First'));
    await tester.pumpWidget(section(1, 'First'));
    await tester.pumpAndSettle();
    expect(builds, [0, 1]);
    await tester.pumpWidget(section(1, 'Updated'));
    expect(find.text('Updated 1'), findsOneWidget);
    expect(builds, [0, 1, 1]);
  });

  testWidgets('rapid reversals preserve offsets and keep two pages at most', (
    tester,
  ) async {
    await tester.pumpWidget(pager(0));
    await tester.pumpWidget(pager(1));
    await tester.pump(const Duration(milliseconds: 70));
    final left = tester.getTopLeft(find.text('Page 0'));
    await tester.pumpWidget(pager(0));
    expect(tester.getTopLeft(find.text('Page 0')), left);
    for (final page in [1, 2, 3, 4, 3]) {
      await tester.pumpWidget(pager(page));
      await tester.pump(const Duration(milliseconds: 45));
      expect(find.byType(Text), findsOneWidget);
      expect(
        find.byType(Text, skipOffstage: false).evaluate().length,
        lessThanOrEqualTo(2),
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('Page 3'), findsOneWidget);
    expect(find.text('Page 4'), findsNothing);
  });

  testWidgets('shorter results and reduced motion skip an obsolete slide', (
    tester,
  ) async {
    await tester.pumpWidget(pager(3));
    await tester.pumpWidget(pager(4));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pumpWidget(pager(0, count: 1));
    expect(find.text('Page 0'), findsOneWidget);
    expect(find.byType(Text, skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(pager(0));
    await tester.pumpWidget(pager(1, disableAnimations: true));
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('Page 0'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
