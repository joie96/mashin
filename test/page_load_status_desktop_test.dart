import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/shared/widgets/page_load_status_desktop.dart';

void main() {
  for (final isTv in [false, true]) {
    final platform = isTv ? 'TV' : 'mobile';
    testWidgets('$platform page progress has no backdrop', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PageLoadStatus(
              isLoading: true,
              hasLoadError: false,
              isTv: isTv,
              hasBackdrop: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      final spinner = find.byType(CircularProgressIndicator);
      final indicator = tester.widget<CircularProgressIndicator>(spinner);
      expect(indicator.color, tester.element(spinner).mashinColors.accent);
      expect(indicator.backgroundColor, Colors.transparent);
      expect(
        find.descendant(
          of: find.byType(PageLoadStatus),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
    });
  }

  testWidgets('desktop page progress skips brief reads without moving content', (
    tester,
  ) async {
    Widget page(bool isLoading, {bool hasLoadError = false}) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Column(
          children: [
            const Text('Titel'),
            PageLoadStatus(isLoading: isLoading, hasLoadError: hasLoadError),
            const Text('Inhalt'),
          ],
        ),
      ),
    );

    final spinner = find.byType(CircularProgressIndicator);
    final error = find.byIcon(Icons.cloud_off_outlined);
    await tester.pumpWidget(page(true));
    final position = tester.getTopLeft(find.text('Inhalt'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(page(false));
    await tester.pump(const Duration(milliseconds: 300));
    expect(spinner, findsNothing);
    await tester.pumpWidget(page(true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(spinner, findsOneWidget);
    expect(tester.getSize(spinner), const Size.square(16));
    expect(tester.widget<CircularProgressIndicator>(spinner).color,
      tester.element(spinner).mashinColors.accent);
    expect(tester.getTopLeft(find.text('Inhalt')), position);
    await tester.pumpWidget(page(false, hasLoadError: true));
    expect(spinner, findsNothing);
    expect(error, findsOneWidget);
    await tester.pumpWidget(page(true));
    expect(error, findsNothing);
    await tester.pumpWidget(page(false));
    expect(spinner, findsNothing);
    expect(tester.getTopLeft(find.text('Inhalt')), position);
  });
}