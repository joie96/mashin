import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/app/updates/app_update_dialog.dart';
import 'package:mashin/app/updates/app_update_service.dart';
import 'package:mashin/app/updates/update_channel.dart';
import 'package:mashin/features/settings/settings_info_view.dart';
import 'package:pub_semver/pub_semver.dart';

class _UpdateService extends Fake implements AppUpdateService {
  int checks = 0;
  int failuresRemaining = 0;
  AppUpdate? update;
  Completer<AppUpdate?>? pendingCheck;
  AppUpdate? requestedDownload;
  Completer<File>? pendingDownload;

  @override
  Future<InstalledRelease> getInstalledRelease() async =>
      (version: Version(1, 0, 0), build: 20261229090000);

  @override
  Future<UpdateChannel> getUpdateChannel() async => UpdateChannel.stable;

  @override
  Future<AppUpdate?> checkForUpdate() async {
    checks++;
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw const SocketException('Network unavailable');
    }
    return pendingCheck == null ? update : await pendingCheck!.future;
  }

  @override
  Future<File> download(
    AppUpdate update, {
    required void Function(double progress) onProgress,
  }) {
    requestedDownload = update;
    onProgress(0.5);
    return (pendingDownload = Completer<File>()).future;
  }

  @override
  void cancelDownload() {
    pendingDownload?.completeError(UpdateCancelled());
    pendingDownload = null;
  }
}

Widget _app({
  required GlobalKey<NavigatorState> navigatorKey,
  required AppUpdateService service,
  GlobalKey<NavigatorState>? hostNavigatorKey,
  bool isReady = true,
}) => MaterialApp(
  navigatorKey: navigatorKey,
  builder: (_, child) => AppUpdateHost(
    navigatorKey: hostNavigatorKey ?? navigatorKey,
    service: service,
    isReady: isReady,
    child: child!,
  ),
  home: const Scaffold(body: Text('Home')),
);

AppUpdate _update() => AppUpdate(
  build: 20261229100000,
  version: Version.parse('0.0.2-beta.5'),
  notes: 'Release notes',
  package: AppUpdatePackage(
    fileName: 'Mashin-0.0.2-beta.5-mobile-android-arm64.apk',
    downloadUrl: Uri.https('github.com', '/installer.apk'),
    checksumUrl: Uri.https('github.com', '/installer.apk.sha256'),
    size: 100,
  ),
);

Map<String, String> _buildAsset(int build) => {
  'name': 'release.json',
  'label': 'Build $build',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reads the installed release supplied by the build', () async {
    final release = await AppUpdateService().getInstalledRelease();
    const version = String.fromEnvironment('version');
    if (version.isEmpty) {
      final config =
          jsonDecode(await File('release.json').readAsString())
              as Map<String, dynamic>;
      expect(release.version.toString(), config['version']);
      expect(release.build, 0);
    } else {
      expect(release.version.toString(), version);
      expect(release.build, const int.fromEnvironment('build'));
    }
  });

  // Release order is independent of GitHub response order and channel rank.
  Map<String, Object> release(String version, int build) => {
    'tag_name': 'v$version',
    'prerelease': version.contains('-'),
    'assets': [_buildAsset(build)],
  };
  Future<AppUpdate?> next(
    int installed,
    UpdateChannel channel,
    List<Object> releases,
  ) => AppUpdateService(
    createClient: () =>
        MockClient((_) async => http.Response(jsonEncode(releases), 200)),
  ).findUpdate(currentBuild: installed, target: null, channel: channel);

  test(
    'dev follows later builds across channels and the same base version',
    () async {
      final first = release('0.0.5-dev.1', 20261229090000);
      final beta = release('0.0.5-beta.4', 20261229100000);
      final dev = release('0.0.5-dev.2', 20261229110000);
      final stable = release('0.0.5', 20261229120000);
      final releases = [dev, first, beta, release('9.9.9', 20261228000000)];
      expect(
        (await next(20261229090000, UpdateChannel.dev, [first, beta]))?.version,
        Version.parse('0.0.5-beta.4'),
      );
      expect(
        (await next(20261229100000, UpdateChannel.dev, releases))?.version,
        Version.parse('0.0.5-dev.2'),
      );
      expect(
        (await next(20261229110000, UpdateChannel.dev, [
          ...releases,
          stable,
        ]))?.build,
        20261229120000,
      );
      expect(await next(20261229110000, UpdateChannel.dev, releases), isNull);
    },
  );

  test('beta and stable only see their own channel', () async {
    final releases = [
      release('0.0.5-dev.3', 20261229120000),
      release('0.0.5', 20261229110000),
      release('0.0.5-beta.4', 20261229100000),
    ];
    expect(
      (await next(20261229090000, UpdateChannel.beta, releases))?.build,
      20261229100000,
    );
    expect(await next(20261229100000, UpdateChannel.beta, releases), isNull);
    expect(
      (await next(20261229090000, UpdateChannel.stable, releases))?.build,
      20261229110000,
    );
    expect(await next(20261229110000, UpdateChannel.stable, releases), isNull);
  });

  test(
    'ignores drafts, unsupported tags and missing or invalid build metadata',
    () async {
      expect(
        await next(20261229090000, UpdateChannel.dev, [
          {'tag_name': 'v1.0.0', 'published_at': '2027-01-01T00:00:00Z'},
          {...release('1.0.1', 20261229100000), 'draft': true},
          release('1.0.2-rc.1', 20261229110000),
          release('1.0.3', 20270230090000),
          {
            'tag_name': 'v1.0.4',
            'assets': [
              _buildAsset(20261229110000),
              _buildAsset(20261229120000),
            ],
          },
        ]),
        isNull,
      );
    },
  );

  testWidgets('TV update search opens a dialog operable with the remote', (
    tester,
  ) async {
    final release = AppUpdate(
      build: 20261229100000,
      version: Version(2, 0, 0),
      notes: List.generate(40, (index) => 'Release note $index').join('\n\n'),
      package: AppUpdatePackage(
        fileName: 'Mashin-2.0.0-tv-android-arm64.apk',
        downloadUrl: Uri.https('github.com', '/tv.apk'),
        checksumUrl: Uri.https('github.com', '/tv.apk.sha256'),
        size: 100,
      ),
    );
    final service = _UpdateService()..update = release;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SettingsInfoView(isEmbedded: true, service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    bool hasFocus(String label) =>
        Focus.of(tester.element(find.text(label))).hasPrimaryFocus;
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Focus.of(tester.element(find.text('Update suchen'))).requestFocus();
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.select);
    expect(find.text('Update 2.0.0 verfügbar'), findsOneWidget);
    expect(find.text('Build 20261229100000'), findsOneWidget);
    expect(hasFocus('Abbrechen'), isTrue);

    await press(LogicalKeyboardKey.arrowUp);
    expect(hasFocus('See full changelog'), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    final notes = tester.widget<SingleChildScrollView>(
      find.descendant(
        of: find.byType(AppUpdateDialog),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    await press(LogicalKeyboardKey.arrowDown);
    expect(notes.controller!.offset, greaterThan(0));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(hasFocus('Update suchen'), isTrue);
    await press(LogicalKeyboardKey.select);
    await press(LogicalKeyboardKey.arrowRight);
    expect(hasFocus('Update'), isTrue);
    await press(LogicalKeyboardKey.select);
    expect(service.requestedDownload, same(release));
    expect(find.text('Download: 50 %'), findsOneWidget);
    expect(hasFocus('Abbrechen'), isTrue);
    await press(LogicalKeyboardKey.select);
    expect(service.pendingDownload, isNull);
    expect(hasFocus('Update suchen'), isTrue);
  });

  testWidgets('shows newer release without enabling an unavailable download', (
    tester,
  ) async {
    final service = _UpdateService()
      ..update = AppUpdate(
        build: 20261229100000,
        version: Version(2, 0, 0),
        notes: 'Release notes',
      );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SettingsInfoView(isEmbedded: true, service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update suchen'));
    await tester.pumpAndSettle();

    expect(find.text('Update 2.0.0 verfügbar'), findsOneWidget);
    expect(
      find.text('Für dieses Gerät ist kein automatischer Download verfügbar.'),
      findsOneWidget,
    );
    final updateButton = find.widgetWithText(FilledButton, 'Update');
    expect(tester.widget<FilledButton>(updateButton).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Abbrechen'))).hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(service.requestedDownload, isNull);
  });

  testWidgets(
    'embedded update channel shows a distinct keyboard focus border',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SettingsInfoView(isEmbedded: true, service: _UpdateService()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final project = tester.element(find.text('github.com/joie96/mashin'));
      Focus.of(project).requestFocus();
      await tester.pumpAndSettle();
      final decorator = find.byType(InputDecorator);
      expect(tester.widget<InputDecorator>(decorator).isFocused, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final focused = tester.widget<InputDecorator>(decorator);
      expect(focused.isFocused, isTrue);
      expect(
        focused.decoration.focusedBorder?.borderSide,
        BorderSide(
          color: tester.element(decorator).mashinColors.textPrimary,
          width: 2,
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(tester.widget<InputDecorator>(decorator).isFocused, isFalse);
      expect(
        Focus.of(tester.element(find.text('Update suchen'))).hasPrimaryFocus,
        isTrue,
      );
    },
  );

  test('selects the installer for the requested release target', () async {
    const installers = {
      UpdateTarget.androidArm64: 'Mashin-1.1.0-mobile-android-arm64.apk',
      UpdateTarget.androidTvArm64: 'Mashin-1.1.0-tv-android-arm64.apk',
      UpdateTarget.windowsX64: 'Mashin-1.1.0-desktop-windows-x64.msi',
      UpdateTarget.windowsArm64: 'Mashin-1.1.0-desktop-windows-arm64.msi',
    };
    const otherPackages = [
      'Mashin-1.1.0-desktop-windows-x64-portable.zip',
      'Mashin-1.1.0-desktop-windows-arm64-portable.zip',
    ];
    final release = jsonEncode([
      {
        'tag_name': 'v1.1.0',
        'assets': [
          _buildAsset(20261229100000),
          for (final package in [...otherPackages, ...installers.values])
            for (final name in [package, '$package.sha256'])
              {
                'name': name,
                'browser_download_url':
                    'https://github.com/joie96/mashin/releases/download/v1.1.0/$name',
                'size': 100,
              },
        ],
      },
    ]);
    final service = AppUpdateService(
      createClient: () => MockClient((_) async => http.Response(release, 200)),
    );

    for (final installer in installers.entries) {
      final update = await service.findUpdate(
        currentBuild: 20261229090000,
        target: installer.key,
        channel: UpdateChannel.stable,
      );
      expect(update?.package?.fileName, installer.value);
      expect(
        update?.package?.checksumUrl.pathSegments.last,
        '${installer.value}.sha256',
      );
    }
  });

  test(
    'reports the newest allowed tag without a matching installer pair',
    () async {
      Map<String, Object> asset(String tag, String name) => {
        'name': name,
        'browser_download_url':
            'https://github.com/joie96/mashin/releases/download/$tag/$name',
        'size': 100,
      };
      const olderPackage = 'Mashin-1.1.0-tv-android-arm64.apk';
      const newestPackage = 'Mashin-1.2.0-tv-android-arm64.apk';
      final releases = jsonEncode([
        {
          'tag_name': 'v1.1.0',
          'assets': [
            _buildAsset(20261229100000),
            asset('v1.1.0', olderPackage),
            asset('v1.1.0', '$olderPackage.sha256'),
          ],
        },
        {
          'tag_name': 'v1.2.0',
          'assets': [
            _buildAsset(20261229110000),
            asset('v1.2.0', newestPackage),
          ],
        },
        {'tag_name': 'v1.3.0', 'draft': true},
        {'tag_name': 'v1.3.0-beta.1', 'prerelease': true},
      ]);
      final service = AppUpdateService(
        createClient: () =>
            MockClient((_) async => http.Response(releases, 200)),
      );

      final update = await service.findUpdate(
        currentBuild: 20261229090000,
        target: UpdateTarget.androidTvArm64,
        channel: UpdateChannel.stable,
      );
      expect(update?.version, Version(1, 2, 0));
      expect(update?.package, isNull);
      await expectLater(
        service.download(update!, onProgress: (_) {}),
        throwsStateError,
      );
    },
  );

  testWidgets('waits for startup readiness and checks only once', (
    tester,
  ) async {
    final service = _UpdateService();
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _app(navigatorKey: navigatorKey, service: service, isReady: false),
    );
    await tester.pump();
    expect(service.checks, 0);

    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pump();
    expect(service.checks, 1);

    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pump();
    expect(service.checks, 1);
  });

  testWidgets('retries failed checks without bypassing the retry delay', (
    tester,
  ) async {
    final service = _UpdateService()..failuresRemaining = 2;
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pump();
    expect(service.checks, 1);

    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    expect(service.checks, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(service.checks, 2);
    await tester.pump(const Duration(seconds: 5));
    expect(service.checks, 3);
    await tester.pump(const Duration(seconds: 30));
    expect(service.checks, 3);
  });

  testWidgets('stops after three failed attempts', (tester) async {
    final service = _UpdateService()..failuresRemaining = 10;
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    expect(service.checks, 3);
  });

  testWidgets('cancels scheduled checks when disposed', (tester) async {
    final service = _UpdateService()..failuresRemaining = 10;
    await tester.pumpWidget(
      _app(navigatorKey: GlobalKey<NavigatorState>(), service: service),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
    expect(service.checks, 1);
  });

  testWidgets('pauses retries until startup is ready again', (tester) async {
    final service = _UpdateService()..failuresRemaining = 1;
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pump();
    await tester.pumpWidget(
      _app(navigatorKey: navigatorKey, service: service, isReady: false),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(service.checks, 1);
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pump();
    expect(service.checks, 2);
  });

  testWidgets('ignores request completion after disposal', (tester) async {
    final service = _UpdateService()..pendingCheck = Completer<AppUpdate?>();
    await tester.pumpWidget(
      _app(navigatorKey: GlobalKey<NavigatorState>(), service: service),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    service.pendingCheck!.complete(_update());
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waits again if readiness changes during the request', (
    tester,
  ) async {
    final service = _UpdateService()..pendingCheck = Completer<AppUpdate?>();
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pumpWidget(
      _app(navigatorKey: navigatorKey, service: service, isReady: false),
    );
    expect(service.checks, 1);
    service.pendingCheck!.complete(_update());
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsNothing);

    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsOneWidget);
    expect(service.checks, 1);
  });

  testWidgets('rechecks readiness in the scheduled dialog callback', (
    tester,
  ) async {
    final service = _UpdateService()..pendingCheck = Completer<AppUpdate?>();
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    service.pendingCheck!.complete(_update());
    await tester.idle();
    await tester.pumpWidget(
      _app(navigatorKey: navigatorKey, service: service, isReady: false),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsNothing);
    await tester.pumpWidget(_app(navigatorKey: navigatorKey, service: service));
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsOneWidget);
  });

  testWidgets('cancels navigator waiting when disposed', (tester) async {
    final service = _UpdateService()..update = _update();
    await tester.pumpWidget(
      _app(
        navigatorKey: GlobalKey<NavigatorState>(),
        hostNavigatorKey: GlobalKey<NavigatorState>(),
        service: service,
      ),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retries dialog display when the navigator is not mounted', (
    tester,
  ) async {
    final service = _UpdateService()..update = _update();
    final navigatorKey = GlobalKey<NavigatorState>();
    final delayedNavigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      _app(
        navigatorKey: navigatorKey,
        hostNavigatorKey: delayedNavigatorKey,
        service: service,
      ),
    );
    await tester.pump();
    expect(find.byType(AppUpdateDialog), findsNothing);
    await tester.pumpWidget(
      _app(navigatorKey: delayedNavigatorKey, service: service),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsOneWidget);
    expect(service.checks, 1);

    delayedNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      _app(navigatorKey: delayedNavigatorKey, service: service),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(service.checks, 1);
  });
}
