import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/session/app_session_controller.dart';
import 'package:mashin/app/shell/tv_shell.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_userdata.dart';
import 'package:mashin/features/shared/widgets/media_image.dart';
import 'package:mashin/features/shared/widgets/media_list_section_tv.dart';
import 'package:mashin/main_tv.dart';

class _TvCatalog extends Fake implements MashinCoreBridge {
  final played = <MediaItem>[];
  final searches = <String>[];
  final recommendationReads = <RecommendationView>[];
  final artistReads = <String>[];
  bool hasFeaturedArtwork = false;
  int metadataBytes = 2048;
  int imageBytes = 4096;

  @override
  Future<CacheUsage> getCacheUsage() async =>
      CacheUsage(metadataBytes: metadataBytes, imageBytes: imageBytes);

  @override
  Future<void> clearDatabaseCache() async {
    metadataBytes = 0;
  }

  @override
  Future<void> clearImageCache() async {
    imageBytes = 0;
  }

  static Track track(String name, {String? artist}) => Track.fromJson({
    'item_id': name,
    'name': name,
    'provider': 'library',
    'uri': 'library://track/$name',
    if (artist != null)
      'artists': [
        {'item_id': artist, 'provider': 'library', 'name': artist},
      ],
  });

  static String artistArtwork(String artist) =>
      '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="6">'
      '<rect width="8" height="6" fill="${artist == 'first' ? 'red' : 'blue'}"/>'
      '</svg>';

  @override
  Future<Artist> getArtist(String itemId, String provider) async {
    artistReads.add(itemId);
    return Artist.fromJson({
      'item_id': itemId,
      'provider': provider,
      'name': itemId,
      'metadata': {
        'images': [
          {
            'type': 'fanart',
            'path': artistArtwork(itemId),
            'provider': provider,
          },
        ],
      },
    });
  }

  @override
  Stream<PlayerState> get playerStateChanges => const Stream.empty();

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  Future<RecommendationSnapshot> getRecommendations({
    required RecommendationView view,
    bool refresh = true,
  }) async {
    recommendationReads.add(view);
    return RecommendationSnapshot(
      folders: view == RecommendationView.home
          ? [
              RecommendationFolder(
                itemId: 'user_recommendations',
                provider: 'library',
                title: 'Empfehlungen',
                items: [
                  for (var index = 1; index <= 20; index++)
                    track(
                      'Server-Titel $index',
                      artist: hasFeaturedArtwork && index <= 2
                          ? (index == 1 ? 'first' : 'second')
                          : null,
                    ),
                ],
              ),
            ]
          : [
              for (var index = 1; index <= 12; index++)
                RecommendationFolder(
                  itemId: 'charts_$index',
                  provider: 'library',
                  title: 'Charts $index',
                  items: hasFeaturedArtwork && index == 1
                      ? [
                          track('Charts-Titel 1', artist: 'first'),
                          track('Charts-Titel 2', artist: 'second'),
                        ]
                      : const [],
                ),
            ],
    );
  }

  @override
  Future<List<MediaItem>> getRecentlyPlayedTracks({int limit = 40}) async => [
    track('Zuletzt gehörter Titel'),
  ];

  @override
  Future<Map<String, dynamic>> getUserData() async => {
    'favorites': {
      'tracks': [
        {
          'item_id': 'favorite',
          'name': 'Server-Favorit',
          'provider': 'library',
        },
      ],
    },
    'playlists': [
      {'item_id': 'playlist', 'name': 'Server-Playlist', 'provider': 'library'},
    ],
  };

  @override
  Future<SearchResults> searchMedia(
    String query,
    MediaType mediaType, {
    int limit = 50,
  }) async {
    searches.add(query);
    return SearchResults(
      tracks: mediaType == MediaType.track ? [track('Ergebnis: $query')] : [],
      albums: [],
      artists: [],
      playlists: [],
      radio: [],
    );
  }

  @override
  Future<void> queuePlayMedia(
    List<MediaItem> mediaItems, {
    QueueOption option = QueueOption.replace,
    int? startItem,
    bool shuffle = false,
    String? providerInstance,
  }) async => played.addAll(mediaItems);
}

class _TvSession extends ChangeNotifier implements AppSessionController {
  _TvSession({this.isAuthenticated = true});

  @override
  final _TvCatalog coreBridge = _TvCatalog();

  @override
  late final UserData userDataController = UserData(coreBridge: coreBridge);

  @override
  void dispose() {
    userDataController.dispose();
    super.dispose();
  }

  @override
  bool isAuthenticated;
  @override
  bool get isLoading => false;
  @override
  ThemePreference get themePreference => ThemePreference.dark;
  @override
  String baseUrl = '';
  @override
  String? username;

  @override
  Future<String?> login({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    if (password != 'test-password') return 'Anmeldung fehlgeschlagen.';
    this.baseUrl = baseUrl;
    this.username = username;
    isAuthenticated = true;
    notifyListeners();
    return null;
  }

  @override
  Future<void> logout() async {
    isAuthenticated = false;
    username = null;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _launch(
  WidgetTester tester,
  Size size, {
  _TvSession? session,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MashinTvApp(session: session ?? _TvSession()));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Finder _navigation(TvDestination destination) => find.byWidgetPredicate(
  (widget) => widget is TextButton && widget.key == ValueKey(destination),
);

void main() {
  testWidgets('returning to TV home reuses the loaded recommendations', (
    tester,
  ) async {
    final session = _TvSession();
    await _launch(tester, const Size(960, 540), session: session);
    expect(find.text('Server-Titel 1'), findsOneWidget);
    await tester.tap(_navigation(TvDestination.explore));
    await tester.pumpAndSettle();
    expect(find.text('Server-Titel 1'), findsNothing);
    await tester.tap(_navigation(TvDestination.home));
    await tester.pumpAndSettle();
    expect(find.text('Server-Titel 1'), findsOneWidget);
    expect(session.coreBridge.recommendationReads, [
      RecommendationView.home,
      RecommendationView.explore,
    ]);
  });

  testWidgets('TV shows and clears each native cache independently', (
    tester,
  ) async {
    await _launch(tester, const Size(960, 540));
    await tester.tap(_navigation(TvDestination.settings));
    await tester.pumpAndSettle();
    final metadata = find.text('Metadaten-Cache leeren (2,0 KiB)');
    final images = find.text('Bild-Cache leeren (4,0 KiB)');
    await tester.ensureVisible(metadata);
    await tester.tap(metadata);
    await tester.pumpAndSettle();
    expect(find.text('Metadaten-Cache leeren (0 B)'), findsOneWidget);
    expect(images, findsOneWidget);
    await tester.tap(images);
    await tester.pumpAndSettle();
    expect(find.text('Bild-Cache leeren (0 B)'), findsOneWidget);
  });

  testWidgets('TV settings return to the rail only from the first button', (
    tester,
  ) async {
    await _launch(tester, const Size(960, 540));
    final settings = _navigation(TvDestination.settings);
    final railFocus = tester.widget<TextButton>(settings).focusNode!;
    await tester.tap(settings);
    await tester.pumpAndSettle();

    void expectButtonFocus(Finder buttonLabel) {
      expect(Focus.of(tester.element(buttonLabel)).hasPrimaryFocus, isTrue);
      expect(railFocus.hasFocus, isFalse);
    }

    Future<void> checkRow(List<Finder> buttons) async {
      expectButtonFocus(buttons.first);
      for (final button in buttons.skip(1)) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expectButtonFocus(button);
      }
      for (final button in buttons.reversed.skip(1)) {
        await _press(tester, LogicalKeyboardKey.arrowLeft);
        expectButtonFocus(button);
      }
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(railFocus.hasPrimaryFocus, isTrue);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expectButtonFocus(buttons.first);
    }

    await checkRow([
      find.text('Allgemein'),
      find.text('Log'),
      find.text('Info'),
    ]);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await checkRow([find.text('Hell'), find.text('Dunkel'), find.text('Auto')]);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await checkRow([
      find.text('Metadaten-Cache leeren (2,0 KiB)'),
      find.text('Bild-Cache leeren (4,0 KiB)'),
      find.byIcon(Icons.refresh),
    ]);
  });

  testWidgets('TV login moves focus up and down without wrapping', (
    tester,
  ) async {
    await _launch(
      tester,
      const Size(960, 540),
      session: _TvSession(isAuthenticated: false),
    );
    final fields = find.byType(EditableText);
    FocusNode fieldFocus(int index) =>
        tester.widget<EditableText>(fields.at(index)).focusNode;

    expect(fieldFocus(0).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(fieldFocus(0).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(fieldFocus(1).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(fieldFocus(2).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    final buttonFocus = FocusManager.instance.primaryFocus;
    expect(
      buttonFocus?.context?.findAncestorWidgetOfExactType<FilledButton>(),
      isNotNull,
    );
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus, same(buttonFocus));
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(fieldFocus(2).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(fieldFocus(1).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(fieldFocus(0).hasPrimaryFocus, isTrue);
  });

  testWidgets('TV signs in and returns to the login screen after logout', (
    tester,
  ) async {
    final session = _TvSession(isAuthenticated: false);
    await _launch(tester, const Size(960, 540), session: session);
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(3));
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .hasFocus,
      isTrue,
    );
    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isTrue,
    );
    await tester.enterText(fields.at(0), 'http://example.test:8095');
    await tester.enterText(fields.at(1), 'tv-user');
    await tester.enterText(fields.at(2), 'wrong');
    await tester.tap(find.text('Anmelden'));
    await tester.pumpAndSettle();
    expect(find.text('Anmeldung fehlgeschlagen.'), findsOneWidget);
    await tester.enterText(fields.at(2), 'test-password');
    await tester.tap(find.text('Anmelden'));
    await tester.pumpAndSettle();
    expect(session.username, 'tv-user');
    expect(find.byType(TvShell), findsOneWidget);
    await tester.tap(_navigation(TvDestination.settings));
    await tester.pumpAndSettle();
    expect(find.text('http://example.test:8095'), findsOneWidget);
    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(3));
    expect(find.byType(TvShell), findsNothing);
  });

  testWidgets('shelf boundary animates navigation and restores the same tile', (
    tester,
  ) async {
    await _launch(tester, const Size(960, 540));
    final rail = find.byKey(const ValueKey('tv-navigation-rail'));
    final home = tester.widget<TextButton>(_navigation(TvDestination.home));
    final firstTile = find.text('Server-Titel 1');
    final firstTileX = tester.getTopLeft(firstTile).dx;
    final content = find.byType(SingleChildScrollView).first;
    final contentWidth = tester.getSize(content).width;
    void expectContentFollowsRail() {
      final railGrowth = tester.getSize(rail).width - 54;
      expect(
        tester.getTopLeft(firstTile).dx,
        closeTo(firstTileX + railGrowth, 0.01),
      );
      expect(
        tester.getSize(content).width,
        closeTo(contentWidth - railGrowth, 0.01),
      );
    }

    expect(tester.getSize(rail).width, 54);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(home.focusNode!.hasFocus, isFalse);
    expect(tester.getSize(rail).width, 54);
    final colors = tester.element(_navigation(TvDestination.home)).mashinColors;
    expect(home.style!.backgroundColor!.resolve({}), colors.accent);
    expect(
      home.style!.backgroundColor!.resolve({WidgetState.focused}),
      colors.accent,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getSize(rail).width, inExclusiveRange(54, 164));
    expectContentFollowsRail();
    await tester.pumpAndSettle();
    expect(tester.getSize(rail).width, 164);
    expect(home.focusNode!.hasFocus, isTrue);
    expectContentFollowsRail();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getSize(rail).width, inExclusiveRange(54, 164));
    expectContentFollowsRail();
    await tester.pumpAndSettle();
    expect(tester.getSize(rail).width, 54);
    expectContentFollowsRail();
    expect(home.focusNode!.hasFocus, isFalse);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Server-Titel 1'), findsOneWidget);
  });

  testWidgets(
    'remote opens all TV destinations and scrolls read-only content',
    (tester) async {
      await _launch(tester, const Size(960, 540));
      expect(find.text('Mashin TV'), findsOneWidget);
      expect(
        tester.getTopLeft(_navigation(TvDestination.home)).dx,
        lessThan(tester.getTopLeft(find.text('Mashin TV')).dx),
      );
      expect(
        tester.getTopLeft(_navigation(TvDestination.settings)).dy -
            tester.getBottomLeft(_navigation(TvDestination.search)).dy,
        greaterThan(24),
      );

      const sections = {
        TvDestination.explore: 'Charts 1',
        TvDestination.favorites: 'Titel',
        TvDestination.playlists: 'Deine Playlists',
        TvDestination.search: 'Tracks',
        TvDestination.settings: 'Darstellung',
      };
      for (final entry in sections.entries) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        final button = tester.widget<TextButton>(_navigation(entry.key));
        expect(button.focusNode!.hasFocus, isTrue, reason: entry.key.label);
        await _press(tester, LogicalKeyboardKey.select);
        expect(find.text(entry.value), findsOneWidget);
        if (entry.key == TvDestination.explore) {
          final list = tester.widget<SingleChildScrollView>(
            find.byType(SingleChildScrollView).first,
          );
          final offsetBefore = list.controller!.offset;
          await _press(tester, LogicalKeyboardKey.arrowDown);
          expect(list.controller!.offset, greaterThan(offsetBefore));
        }
        if (entry.key == TvDestination.search) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else {
          await _press(tester, LogicalKeyboardKey.arrowLeft);
        }
        expect(button.focusNode!.hasFocus, isTrue, reason: entry.key.label);
      }
    },
  );

  testWidgets('TV rail repeats stay in order and right restores page focus', (
    tester,
  ) async {
    await _launch(tester, const Size(960, 540));
    FocusNode railFocus(TvDestination destination) =>
        tester.widget<TextButton>(_navigation(destination)).focusNode!;

    await _press(tester, LogicalKeyboardKey.arrowRight);
    final homeTile = FocusManager.instance.primaryFocus;
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(railFocus(TvDestination.explore).hasPrimaryFocus, isTrue);
    for (final destination in TvDestination.values.skip(2)) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(railFocus(destination).hasPrimaryFocus, isTrue);
    }
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(railFocus(TvDestination.settings).hasPrimaryFocus, isTrue);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Darstellung'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    final settingsControl = FocusManager.instance.primaryFocus;
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(railFocus(TvDestination.settings).hasPrimaryFocus, isTrue);
    for (final _ in TvDestination.values.skip(1)) {
      await _press(tester, LogicalKeyboardKey.arrowUp);
    }
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(railFocus(TvDestination.home).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(FocusManager.instance.primaryFocus, same(homeTile));
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    for (final _ in TvDestination.values.skip(1)) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(FocusManager.instance.primaryFocus, same(settingsControl));
  });

  testWidgets(
    'lists scroll horizontally and play a server track selected by remote',
    (tester) async {
      final session = _TvSession();
      await _launch(tester, const Size(960, 540), session: session);
      final list = find.widgetWithText(
        MediaListSectionTv,
        'Unsere Empfehlungen für dich',
      );
      expect(list, findsOneWidget);
      expect(find.text('Kürzlich gespielt').hitTestable(), findsNothing);
      final first = find.descendant(
        of: list,
        matching: find.text('Server-Titel 1'),
      );
      final last = find.descendant(
        of: list,
        matching: find.text('Server-Titel 20'),
      );
      expect(last, findsNothing);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(first.hitTestable(), findsOneWidget);
      for (var step = 0; step < 19; step++) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(last.hitTestable(), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.select);
      expect(session.coreBridge.played.single.name, 'Server-Titel 20');
      for (var step = 0; step < 19; step++) {
        await _press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(first.hitTestable(), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.select);
      expect(session.coreBridge.played.last.name, 'Server-Titel 1');
    },
  );

  testWidgets('TV search queries Music Assistant at Full HD', (tester) async {
    final session = _TvSession();
    await _launch(tester, const Size(1920, 1080), session: session);
    await tester.tap(_navigation(TvDestination.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'mira');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Ergebnis: mira'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Gegenlicht');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(MediaListSectionTv, 'Ergebnis: Gegenlicht'),
      findsOneWidget,
    );
    expect(find.text('Ergebnis: mira'), findsNothing);
    expect(session.coreBridge.searches, containsAll(['mira', 'Gegenlicht']));
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV opening shelves show the selected artist behind the row', (
    tester,
  ) async {
    final session = _TvSession();
    session.coreBridge.hasFeaturedArtwork = true;
    await _launch(tester, const Size(960, 540), session: session);

    Finder backdrop(String artist) => find.byWidgetPredicate(
      (widget) =>
          widget is MediaImage &&
          widget.source == _TvCatalog.artistArtwork(artist),
    );

    Future<void> checkOpeningShelf(String prefix) async {
      final first = find.text('$prefix 1');
      final second = find.text('$prefix 2');
      expect(Focus.of(tester.element(first)).hasPrimaryFocus, isTrue);
      expect(backdrop('first'), findsOneWidget);
      final imageBounds = tester.getRect(backdrop('first'));
      expect(tester.getCenter(first).dy, closeTo(270, 45));
      expect(imageBounds.top, 0);
      expect(imageBounds.right, 960);
      final viewport = tester.getRect(find.byType(SingleChildScrollView).first);
      expect(viewport.bottomRight, const Offset(960, 540));
      expect(imageBounds.bottom, greaterThan(tester.getBottomLeft(first).dy));
      expect(imageBounds.width, closeTo(viewport.width * 0.92, 0.1));
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(Focus.of(tester.element(second)).hasPrimaryFocus, isTrue);
      expect(backdrop('first'), findsNothing);
      expect(backdrop('second'), findsOneWidget);
    }

    await _press(tester, LogicalKeyboardKey.arrowRight);
    await checkOpeningShelf('Server-Titel');
    final openingShelf = find.widgetWithText(
      MediaListSectionTv,
      'Unsere Empfehlungen für dich',
    );
    expect(
      tester.getTopLeft(find.text('Genres, die du liebst')).dy -
          tester.getBottomLeft(openingShelf).dy,
      closeTo(24, 0.1),
    );
    expect(
      tester.getBottomLeft(backdrop('second')).dy,
      greaterThan(tester.getTopLeft(find.text('Genres, die du liebst')).dy),
    );
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(backdrop('second').hitTestable(), findsNothing);
    await tester.tap(_navigation(TvDestination.explore));
    await tester.pumpAndSettle();
    await checkOpeningShelf('Charts-Titel');
    expect(session.coreBridge.artistReads, [
      'first',
      'second',
      'first',
      'second',
    ]);
    expect(session.coreBridge.played, isEmpty);
  });

  testWidgets('TV home reaches a distant shelf across empty sections', (
    tester,
  ) async {
    final session = _TvSession();
    await _launch(tester, const Size(960, 540), session: session);
    final recent = find.text('Zuletzt gehörter Titel');
    expect(recent.hitTestable(), findsNothing);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final firstTile = FocusManager.instance.primaryFocus;
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(recent.hitTestable(), findsOneWidget);
    expect(tester.getCenter(recent).dy, closeTo(270, 45));
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.played.single.name, 'Zuletzt gehörter Titel');
    final recentTile = FocusManager.instance.primaryFocus;
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(FocusManager.instance.primaryFocus, same(recentTile));
    expect(recent.hitTestable(), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus, same(firstTile));
    expect(find.text('Server-Titel 1').hitTestable(), findsOneWidget);
  });
}
