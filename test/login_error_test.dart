import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/session/app_session_controller.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/auth/login_screen.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_models.dart';

class _RejectedLoginBridge extends Fake implements MashinCoreBridge {
  _RejectedLoginBridge(this.error);

  final Object error;

  @override
  Stream<CatalogUpdate> get catalogUpdates => const Stream.empty();

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  bool get isServiceOwnedPlayback => true;

  @override
  Future<void> login({
    required String musicAssistantUrl,
    required String username,
    required String password,
  }) async => throw CoreLoginFailure.fromNativeError(error) ?? error;

  @override
  Future<void> dispose() async {}
}

void main() {
  final cases = <(Object, String)>[
    (
      StateError('login_invalid_credentials'),
      'Benutzername oder Passwort ist falsch.',
    ),
    (
      PlatformException(
        code: 'playback_command_failed',
        message: 'login_server_unreachable',
      ),
      'Server nicht erreichbar. Bitte Server-URL und Netzwerkverbindung prüfen.',
    ),
    (
      StateError('login_timeout'),
      'Server nicht erreichbar. Bitte Server-URL und Netzwerkverbindung prüfen.',
    ),
    (
      StateError('login_account_disabled'),
      'Dieses Benutzerkonto ist deaktiviert.',
    ),
    (
      StateError('login_rate_limited'),
      'Zu viele Anmeldeversuche. Bitte später erneut versuchen.',
    ),
    (
      StateError('login_setup_required'),
      'Music Assistant muss zuerst eingerichtet werden.',
    ),
    (
      StateError('unexpected error'),
      'Anmeldung fehlgeschlagen. Bitte erneut versuchen.',
    ),
  ];

  for (final (error, message) in cases) {
    testWidgets('Login zeigt bei $error: $message', (tester) async {
      final session = AppSessionController(
        coreBridge: _RejectedLoginBridge(error),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: LoginScreen(
              initialBaseUrl: 'http://localhost:8095',
              initialUsername: 'user',
              onSubmit: session.login,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextFormField).last, 'password');
      await tester.tap(find.widgetWithText(FilledButton, 'Anmelden'));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Anmelden'), findsOneWidget);
    });
  }
}
