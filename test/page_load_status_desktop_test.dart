import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/shared/widgets/page_load_status_desktop.dart';

void main() {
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