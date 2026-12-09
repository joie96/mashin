import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/session/app_session_controller.dart';
import 'package:mashin/app/shell/session_shell.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/settings/settings_screen.dart';
import 'package:mashin/features/settings/settings_screen_desktop.dart';
import 'package:mashin/features/settings/settings_screen_mobile.dart';
import 'package:mashin/features/shared/context_menu/context_menu_desktop.dart';
import 'package:mashin/features/shared/context_menu/context_menu_mobile.dart';

class _StartupBridge extends Fake implements MashinCoreBridge {
  final settings = Completer<SessionSettings>();
  final restoration = Completer<bool>();
  int settingsReads = 0;
  bool hasStartedRestoration = false;
  SessionSettingsUpdate? savedSettings;

  // Local settings and session restoration remain independent.
  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  bool get isServiceOwnedPlayback => true;

  @override
  Future<SessionSettings> getSessionSettings() {
    settingsReads++;
    return settings.future;
  }

  @override
  Future<bool> restorePersistedSession() {
    hasStartedRestoration = true;
    return restoration.future;
  }

  // Settings persistence and bridge cleanup.
  @override
  Future<void> saveSessionSettings(SessionSettingsUpdate settings) async {
    savedSettings = settings;
  }

  @override
  Future<void> setPreferredProvider(
    PreferredProvider? preferredProvider,
  ) async {}

  @override
  Future<void> dispose() async {}
}

class _CacheBridge extends Fake implements MashinCoreBridgeApi {
  CacheUsage usage = const CacheUsage(metadataBytes: 2048, imageBytes: 3145728);
  int reads = 0;
  int metadataClears = 0;
  int imageClears = 0;
  bool shouldFailRead = false;
  bool shouldFailClear = false;
  Completer<void>? pendingClear;

  String? activeRemotePlayerId;
  final selectedOutputs = <String?>[];
  List<PlaybackDevice> extraPlayers = const [];

  @override
  Future<PlaybackDevices> getPlaybackDevices() async => PlaybackDevices(
    localName: 'Mashin Test',
    activeRemotePlayerId: activeRemotePlayerId,
    players: [
      const PlaybackDevice(
        playerId: 'living-room',
        name: 'Wohnzimmer',
        isAvailable: true,
      ),
      const PlaybackDevice(
        playerId: 'kitchen',
        name: 'Küche',
        isAvailable: false,
      ),
      ...extraPlayers,
    ],
  );

  @override
  Future<void> selectRemotePlayer(String playerId) async {
    selectedOutputs.add(playerId);
    activeRemotePlayerId = playerId;
  }

  @override
  Future<void> selectLocalOutput() async {
    selectedOutputs.add(null);
    activeRemotePlayerId = null;
  }

  @override
  Future<CacheUsage> getCacheUsage() async {
    reads++;
    if (shouldFailRead) throw StateError('synthetic read failure');
    return usage;
  }

  @override
  Future<void> clearDatabaseCache() async {
    metadataClears++;
    if (shouldFailClear) throw StateError('synthetic clear failure');
    await pendingClear?.future;
    usage = CacheUsage(metadataBytes: 0, imageBytes: usage.imageBytes);
  }

  @override
  Future<void> clearImageCache() async {
    imageClears++;
    if (shouldFailClear) throw StateError('synthetic clear failure');
    await pendingClear?.future;
    usage = CacheUsage(metadataBytes: usage.metadataBytes, imageBytes: 0);
  }
}

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: child),
);

Widget _settings(_CacheBridge bridge) => SettingsEditor(
  buildPresentation: SettingsScreenMobile.fromPresentation,
  coreBridge: bridge,
  musicAssistantUrl: 'https://music.example',
  settings: const SessionSettingsUpdate(
    themePreference: ThemePreference.light,
    logLevel: LogLevelPreference.info,
  ),
  onSave: (_) async {},
  onLogout: () async {},
);

Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );

void main() {
  test(
    'playback device snapshots mark disabled remote players unavailable',
    () {
      final devices = PlaybackDevices.fromJson({
        'localName': 'Mashin Test',
        'activeRemotePlayerId': 'living-room',
        'players': [
          {'player_id': 'living-room', 'name': 'Wohnzimmer', 'available': true},
          {
            'player_id': 'kitchen',
            'name': 'Küche',
            'available': true,
            'enabled': false,
          },
        ],
      });
      expect(devices.activeRemotePlayerId, 'living-room');
      expect(devices.players.map((player) => player.isAvailable), [
        true,
        false,
      ]);
    },
  );

  test('legacy settings snapshots default to an empty remote roster', () {
    expect(
      SessionSettings.fromJson({
        'shouldShowMultiDeviceButton': true,
      }).selectedRemotePlayerIds,
      isEmpty,
    );
    expect(
      SessionSettings.fromJson({
        'selectedRemotePlayerIds': ['living-room'],
      }).selectedRemotePlayerIds,
      ['living-room'],
    );
  });

  for (final isMobile in [false, true]) {
    testWidgets('settings save a remote roster (mobile: $isMobile)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(isMobile ? 390 : 1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = _CacheBridge()
        ..extraPlayers = List.generate(
          24,
          (index) => PlaybackDevice(
            playerId: 'player-$index',
            name: 'Player $index',
            isAvailable: true,
          ),
        );
      final saved = <SessionSettingsUpdate>[];
      await tester.pumpWidget(
        _app(
          SettingsEditor(
            buildPresentation: isMobile
                ? SettingsScreenMobile.fromPresentation
                : SettingsScreenDesktop.fromPresentation,
            coreBridge: bridge,
            musicAssistantUrl: 'https://music.example',
            settings: const SessionSettingsUpdate(
              themePreference: null,
              logLevel: LogLevelPreference.info,
            ),
            onSave: (update) async => saved.add(update),
            onLogout: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final deviceControl = find.byKey(const Key('settings-playback-devices'));
      await _scrollTo(tester, deviceControl);
      await tester.tap(deviceControl);
      await tester.pumpAndSettle();
      expect(find.byType(MenuAnchor), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      final field = tester.widget<InputDecorator>(
        find.descendant(
          of: deviceControl,
          matching: find.byType(InputDecorator),
        ),
      );
      expect(field.decoration.filled, isMobile ? isNot(true) : isTrue);
      final livingRoom = find.widgetWithText(CheckboxListTile, 'Wohnzimmer');
      final kitchen = find.widgetWithText(CheckboxListTile, 'Küche');
      expect(tester.widget<CheckboxListTile>(livingRoom).value, isFalse);
      expect(tester.widget<CheckboxListTile>(kitchen).value, isFalse);
      await tester.tap(livingRoom);
      await tester.pumpAndSettle();
      final lastPlayer = find.widgetWithText(CheckboxListTile, 'Player 23');
      await tester.scrollUntilVisible(
        lastPlayer,
        180,
        scrollable: find.descendant(
          of: find.byType(PlaybackDevicePicker),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(lastPlayer);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(saved.single.selectedRemotePlayerIds, [
        'living-room',
        'player-23',
      ]);
      expect(find.byType(PlaybackDevicePicker), findsNothing);
      expect(find.text('2 ausgewählt'), findsOneWidget);
      expect(bridge.selectedOutputs, isEmpty);
    });
  }

  testWidgets('playback picker filters its roster and switches both ways', (
    tester,
  ) async {
    final bridge = _CacheBridge();
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                const DesktopContextMenuPresenter().showCustomContextMenu(
                  context: context,
                  anchorContext: context,
                  width: 280,
                  child: PlaybackDevicePicker(
                    bridge: bridge,
                    selectedIds: const ['living-room'],
                  ),
                ),
            child: const Text('Geräte'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Geräte'));
    await tester.pumpAndSettle();
    final local = find.widgetWithText(RadioListTile<String>, 'Mashin Test');
    final livingRoom = find.widgetWithText(RadioListTile<String>, 'Wohnzimmer');
    expect(find.byType(CheckboxListTile), findsNothing);
    String? activeOutput() => tester
        .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
        .groupValue;
    expect(activeOutput(), tester.widget<RadioListTile<String>>(local).value);
    expect(find.text('Küche'), findsNothing);
    await tester.tap(livingRoom);
    await tester.pumpAndSettle();
    expect(bridge.selectedOutputs, ['living-room']);
    await tester.tap(find.text('Geräte'));
    await tester.pumpAndSettle();
    expect(activeOutput(), 'living-room');
    await tester.tap(local);
    await tester.pumpAndSettle();
    expect(bridge.selectedOutputs, ['living-room', null]);
  });

  testWidgets('codec and device options use the same compact menu', (
    tester,
  ) async {
    final bridge = _CacheBridge();
    String? selectedProfile;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () =>
                    const MobileContextMenuPresenter().showCustomContextMenu(
                      context: context,
                      anchorContext: context,
                      width: 280,
                      child: AudioOptionsMenu(
                        selectedAudioProfile: 'flac',
                        onSelected: (profile) {
                          selectedProfile = profile;
                          Navigator.of(context, rootNavigator: true).pop();
                        },
                      ),
                    ),
                child: const Text('Codec'),
              ),
              TextButton(
                onPressed: () =>
                    const MobileContextMenuPresenter().showCustomContextMenu(
                      context: context,
                      anchorContext: context,
                      width: 280,
                      child: PlaybackDevicePicker(
                        bridge: bridge,
                        selectedIds: const ['living-room'],
                      ),
                    ),
                child: const Text('Geräte'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Codec'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackOptionsMenu), findsOneWidget);
    expect(find.byType(RadioListTile<String>), findsNWidgets(4));
    await tester.tap(find.text('Low (Opus 128 kbit/s)'));
    await tester.pumpAndSettle();
    expect(selectedProfile, 'opus_128k');

    await tester.tap(find.text('Geräte'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackOptionsMenu), findsOneWidget);
    expect(find.byType(RadioListTile<String>), findsNWidgets(2));
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  test('theme changes preserve the session accent preference', () async {
    final bridge = _StartupBridge();
    final session = AppSessionController(coreBridge: bridge);
    addTearDown(session.dispose);
    const accent = AccentColorPreference(
      mode: AccentColorMode.manual,
      manualColor: 0xFF00796B,
    );
    bridge.settings.complete(
      const SessionSettings(
        musicAssistantUrl: '',
        username: null,
        audioProfile: '',
        themePreference: ThemePreference.light,
        logLevel: LogLevelPreference.info,
        accentColor: accent,
      ),
    );
    await session.initializeSettings();
    await session.setThemePreference(ThemePreference.dark);
    expect(bridge.savedSettings!.accentColor, accent);
    expect(session.accentColor, accent);
  });

  for (final width in [390.0, 1200.0]) {
    testWidgets(
      'accent colors persist and roll back on save failure at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final saved = <SessionSettingsUpdate>[];
        var shouldFailSave = false;
        await tester.pumpWidget(
          _app(
            SettingsEditor(
              buildPresentation: width == 1200
                  ? SettingsScreenDesktop.fromPresentation
                  : SettingsScreenMobile.fromPresentation,
              coreBridge: _CacheBridge(),
              musicAssistantUrl: 'https://music.example',
              settings: const SessionSettingsUpdate(
                themePreference: ThemePreference.dark,
                logLevel: LogLevelPreference.warn,
                selectedRemotePlayerIds: ['living-room'],
              ),
              onSave: (update) async {
                if (shouldFailSave) {
                  throw StateError('synthetic settings write failure');
                }
                saved.add(update);
              },
              onLogout: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final modes = find.byType(SegmentedButton<AccentColorMode>);
        await _scrollTo(tester, modes);
        await tester.tap(
          find.descendant(of: modes, matching: find.text('Manuell')),
        );
        await tester.pumpAndSettle();
        await _scrollTo(tester, find.byTooltip('Petrol'));
        await tester.tap(find.byTooltip('Petrol'));
        await tester.pumpAndSettle();
        expect(saved.last.accentColor.manualColor, 0xFF00796B);
        expect(saved.last.themePreference, ThemePreference.dark);
        expect(saved.last.logLevel, LogLevelPreference.warn);
        expect(saved.last.selectedRemotePlayerIds, ['living-room']);
        shouldFailSave = true;
        await _scrollTo(tester, modes);
        await tester.tap(
          find.descendant(of: modes, matching: find.text('Auto')),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<SegmentedButton<AccentColorMode>>(modes).selected,
          {AccentColorMode.manual},
        );
        expect(saved, hasLength(2));
        expect(
          find.text(
            'Einstellungen konnten nicht gespeichert werden. Verbindung und Eingaben pruefen.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final preference in ThemePreference.values) {
    for (final brightness in Brightness.values) {
      testWidgets('$preference uses $brightness on the first startup frame', (
        tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final bridge = _StartupBridge();
        final session = AppSessionController(coreBridge: bridge);
        addTearDown(session.dispose);
        final settingsInitialization = session.initializeSettings();
        expect(session.initializeSettings(), same(settingsInitialization));
        expect(bridge.settingsReads, 1);
        expect(bridge.hasStartedRestoration, isFalse);

        bridge.settings.complete(
          SessionSettings(
            musicAssistantUrl: '',
            username: null,
            audioProfile: '',
            themePreference: preference,
            logLevel: LogLevelPreference.info,
          ),
        );
        await settingsInitialization;
        expect(session.themePreference, preference);
        final initialization = session.initialize();
        final observed = <Brightness>[];
        await tester.pumpWidget(
          MaterialApp(
            themeMode: AppTheme.modeFor(session.themePreference),
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: Builder(
              builder: (context) {
                observed.add(Theme.of(context).brightness);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(bridge.hasStartedRestoration, isTrue);
        expect(session.isLoading, isTrue);
        expect(bridge.settingsReads, 1);
        expect(observed, isNotEmpty);
        expect(
          observed,
          everyElement(switch (preference) {
            ThemePreference.dark => Brightness.dark,
            ThemePreference.light => Brightness.light,
            ThemePreference.system => brightness,
          }),
        );
        bridge.restoration.complete(false);
        await initialization;
        expect(session.isLoading, isFalse);
      });
    }
  }

  test('TV defaults to dark until a theme is explicitly saved', () async {
    final bridge = _StartupBridge();
    final session = AppSessionController(
      coreBridge: bridge,
      defaultThemePreference: ThemePreference.dark,
    );
    addTearDown(session.dispose);
    final initialization = session.initializeSettings();
    bridge.settings.complete(SessionSettings.fromJson({}));
    await initialization;
    expect(session.themePreference, ThemePreference.dark);
    expect(session.accentColor.mode, AccentColorMode.auto);

    await session.setAccentColor(
      const AccentColorPreference(mode: AccentColorMode.manual),
    );
    expect(bridge.savedSettings!.themePreference, isNull);
    expect(session.themePreference, ThemePreference.dark);
    await session.setThemePreference(ThemePreference.system);
    expect(bridge.savedSettings!.themePreference, ThemePreference.system);
    expect(session.themePreference, ThemePreference.system);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    for (final preference in ThemePreference.values) {
      testWidgets('$platform $preference handles system brightness changes', (
        tester,
      ) async {
        final dispatcher = tester.platformDispatcher;
        addTearDown(dispatcher.clearPlatformBrightnessTestValue);
        final observed = <Brightness>[];
        dispatcher.platformBrightnessTestValue = Brightness.light;
        await tester.pumpWidget(
          MaterialApp(
            themeMode: AppTheme.modeFor(preference),
            theme: AppTheme.light().copyWith(platform: platform),
            darkTheme: AppTheme.dark().copyWith(platform: platform),
            home: Builder(
              builder: (context) {
                observed.add(Theme.of(context).brightness);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(
          observed.last,
          preference == ThemePreference.dark
              ? Brightness.dark
              : Brightness.light,
        );
        dispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
        expect(
          observed.last,
          preference == ThemePreference.light
              ? Brightness.light
              : Brightness.dark,
        );
        dispatcher.platformBrightnessTestValue = Brightness.light;
        await tester.pumpAndSettle();
        expect(
          observed.last,
          preference == ThemePreference.dark
              ? Brightness.dark
              : Brightness.light,
        );
      });
    }
  }

  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('all theme options persist at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saved = <SessionSettingsUpdate>[];
      await tester.pumpWidget(
        _app(
          SettingsEditor(
            buildPresentation: width == 1200
                ? SettingsScreenDesktop.fromPresentation
                : SettingsScreenMobile.fromPresentation,
            coreBridge: _CacheBridge(),
            musicAssistantUrl: 'https://music.example',
            settings: const SessionSettingsUpdate(
              themePreference: ThemePreference.dark,
              logLevel: LogLevelPreference.warn,
              selectedRemotePlayerIds: ['living-room'],
              accentColor: AccentColorPreference(
                mode: AccentColorMode.manual,
                manualColor: 0xFF00796B,
              ),
            ),
            onSave: (update) async => saved.add(update),
            onLogout: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final entry in {
        'Auto': ThemePreference.system,
        'Hell': ThemePreference.light,
        'Dunkel': ThemePreference.dark,
      }.entries) {
        if (width == 1200) {
          final dropdown = find.byType(
            DropdownButtonFormField<ThemePreference>,
          );
          expect(find.byType(SegmentedButton<ThemePreference>), findsNothing);
          await tester.ensureVisible(dropdown);
          await tester.tap(dropdown);
          await tester.pumpAndSettle();
          for (final icon in [
            Icons.light_mode_outlined,
            Icons.dark_mode_outlined,
            Icons.brightness_auto_outlined,
          ]) {
            expect(find.byIcon(icon), findsWidgets);
          }
          await tester.tap(find.text(entry.key).last);
        } else {
          final option = find.descendant(
            of: find.byType(SegmentedButton<ThemePreference>),
            matching: find.text(entry.key),
          );
          await _scrollTo(tester, option);
          await tester.tap(option);
        }
        await tester.pumpAndSettle();
        expect(saved.last.themePreference, entry.value);
        expect(saved.last.toJson()['theme'], entry.value.name);
        expect(saved.last.logLevel, LogLevelPreference.warn);
        expect(saved.last.selectedRemotePlayerIds, ['living-room']);
        expect(saved.last.accentColor.manualColor, 0xFF00796B);
        expect(saved.last.accentColor.mode, AccentColorMode.manual);
        if (width == 1200) {
          expect(
            tester
                .state<FormFieldState<ThemePreference>>(
                  find.byType(DropdownButtonFormField<ThemePreference>),
                )
                .value,
            entry.value,
          );
        } else {
          expect(
            tester
                .widget<SegmentedButton<ThemePreference>>(
                  find.byType(SegmentedButton<ThemePreference>),
                )
                .selected,
            {entry.value},
          );
        }
        expect(tester.takeException(), isNull);
      }
      expect(saved, hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('cache usage decodes the native byte-count contract strictly', () {
    final usage = CacheUsage.fromJson({'metadataBytes': 60, 'imageBytes': 72});
    expect(usage.metadataBytes, 60);
    expect(usage.imageBytes, 72);
    for (final payload in <Map<String, dynamic>>[
      {},
      {'metadataBytes': -1, 'imageBytes': 0},
      {'metadataBytes': 0, 'imageBytes': '72'},
      {'metadataBytes': 0, 'imageBytes': 1.5},
    ]) {
      expect(() => CacheUsage.fromJson(payload), throwsFormatException);
    }
  });

  for (final width in [390.0, 1200.0]) {
    testWidgets('general settings show both caches at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = _CacheBridge();
      await tester.pumpWidget(
        _app(
          SettingsEditor(
            buildPresentation: width == 1200
                ? SettingsScreenDesktop.fromPresentation
                : SettingsScreenMobile.fromPresentation,
            coreBridge: bridge,
            musicAssistantUrl: 'https://music.example',
            settings: const SessionSettingsUpdate(
              themePreference: ThemePreference.light,
              logLevel: LogLevelPreference.info,
            ),
            onSave: (_) async {},
            onLogout: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Bild-Cache'));
      await tester.pump();
      expect(find.text('Metadaten-Cache'), findsOneWidget);
      expect(find.text('2,0 KiB'), findsOneWidget);
      expect(find.text('3,0 MiB'), findsOneWidget);
      expect(find.byTooltip('Metadaten-Cache leeren'), findsOneWidget);
      expect(find.byTooltip('Bild-Cache leeren'), findsOneWidget);
      final cacheLeft = tester.getTopLeft(find.text('Cache')).dx;
      final rowLeft = tester.getTopLeft(find.text('Metadaten-Cache')).dx;
      expect(rowLeft - cacheLeft, width == 1200 ? 24 : 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final shouldClearImages in [false, true]) {
    testWidgets('clearing images=$shouldClearImages refreshes only that area', (
      tester,
    ) async {
      final bridge = _CacheBridge();
      await tester.pumpWidget(_app(_settings(bridge)));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Bild-Cache'));
      await tester.pump();
      await tester.tap(
        find.byTooltip(
          shouldClearImages ? 'Bild-Cache leeren' : 'Metadaten-Cache leeren',
        ),
      );
      await tester.pumpAndSettle();
      expect(bridge.metadataClears, shouldClearImages ? 0 : 1);
      expect(bridge.imageClears, shouldClearImages ? 1 : 0);
      expect(bridge.reads, 2);
      expect(find.text('0 B'), findsOneWidget);
      expect(
        find.text(shouldClearImages ? '2,0 KiB' : '3,0 MiB'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('maintenance disables other actions and waits before rereading', (
    tester,
  ) async {
    final bridge = _CacheBridge()..pendingClear = Completer<void>();
    await tester.pumpWidget(_app(_settings(bridge)));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Bild-Cache'));
    await tester.pump();
    await tester.tap(find.byTooltip('Metadaten-Cache leeren'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final imageButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Bild-Cache leeren',
      ),
    );
    expect(imageButton.onPressed, isNull);
    await tester.pump(const Duration(seconds: 5));
    expect(bridge.reads, 1);
    bridge.pendingClear!.complete();
    await tester.pumpAndSettle();
    expect(bridge.reads, 2);
    expect(find.text('0 B'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'read failures show unavailable rather than a false zero and retry',
    (tester) async {
      final bridge = _CacheBridge()..shouldFailRead = true;
      await tester.pumpWidget(_app(_settings(bridge)));
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Cache-Größe nicht verfügbar.'));
      await tester.pump();
      expect(find.text('Nicht verfügbar'), findsNWidgets(2));
      expect(find.text('0 B'), findsNothing);
      bridge.shouldFailRead = false;
      await tester.tap(find.byTooltip('Cache-Größe erneut laden'));
      await tester.pumpAndSettle();
      expect(find.text('2,0 KiB'), findsOneWidget);
      expect(find.text('Cache-Größe nicht verfügbar.'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('failed clear preserves size and reports failure', (
    tester,
  ) async {
    final bridge = _CacheBridge()..shouldFailClear = true;
    await tester.pumpWidget(_app(_settings(bridge)));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Bild-Cache'));
    await tester.pump();
    await tester.tap(find.byTooltip('Bild-Cache leeren'));
    await tester.pumpAndSettle();
    expect(find.text('Cache konnte nicht geleert werden.'), findsOneWidget);
    expect(find.text('3,0 MiB'), findsOneWidget);
    expect(bridge.reads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('polling refreshes physical usage only in an enabled view', (
    tester,
  ) async {
    final bridge = _CacheBridge();
    Widget view(bool isEnabled) =>
        _app(TickerMode(enabled: isEnabled, child: _settings(bridge)));
    await tester.pumpWidget(view(false));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text('Bild-Cache'));
    bridge.usage = const CacheUsage(metadataBytes: 512, imageBytes: 1024);
    await tester.pump(const Duration(seconds: 5));
    expect(bridge.reads, 1);
    await tester.pumpWidget(view(true));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(bridge.reads, 2);
    expect(find.text('512 B'), findsOneWidget);
    expect(find.text('1,0 KiB'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    expect(bridge.reads, 2);
  });
}
