import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/main_tv.dart';

void main() {
  testWidgets('TV starts offline and supports directional activation', (
    tester,
  ) async {
    await tester.pumpWidget(const MashinTvApp());
    await tester.pumpAndSettle();

    expect(find.text('Mashin TV'), findsOneWidget);
    expect(find.text('Keine Musik verbunden'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Kein Titel aktiv'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Keine Musik verbunden'), findsOneWidget);
  });
}
