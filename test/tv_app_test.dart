import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mashin/features/shared/widgets/page_load_status.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/logging/app_log_buffer.dart';
import 'package:mashin/app/session/app_session_controller.dart';
import 'package:mashin/app/shell/tv_shell.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/app/updates/update_channel.dart';
import 'package:mashin/features/artist/artist_detail_page_tv.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_userdata.dart';
import 'package:mashin/features/settings/settings_log_view.dart';
import 'package:mashin/features/shared/selection/tv_section_selection.dart';
import 'package:mashin/features/shared/widgets/media_formatting.dart';
import 'package:mashin/features/shared/widgets/media_image.dart';
import 'package:mashin/features/shared/widgets/media_item_provider_icon.dart';
import 'package:mashin/features/shared/widgets/media_list_section_tv.dart';
import 'package:mashin/features/shared/widgets/media_row_section_tv.dart';
import 'package:mashin/features/shared/widgets/media_section_tv.dart';
import 'package:mashin/features/shared/widgets/media_slide_section_tv.dart';
import 'package:mashin/features/shared/widgets/media_table_section_tv.dart';
import 'package:mashin/features/shared/widgets/session_media_tile_tv.dart';
import 'package:mashin/main_tv.dart';

class _TvCatalog extends Fake implements MashinCoreBridge {
  final played = <MediaItem>[];
  Queue queue = const Queue();
  Stream<Queue>? queueUpdates;
  String? selectedQueueItem;
  List<String>? deletedQueueItems;
  bool? autoplay;
  (String, List<Track>)? playlistAddition;
  (String, List<String>)? playlistRemoval;
  bool hasEditablePlaylists = false;
  bool hasPlaylistSortSupport = false;
  (String, PlaylistSort)? playlistSort;

  Map<String, Object?> _playlistAccessFields(String itemId) => {
    'access': {
      'owner': itemId.startsWith('playlist-') ? 'user' : 'other-user',
      'sharing': 'private',
    },
    'provider_mappings': [
      {
        'item_id': 'source-$itemId',
        'provider_domain': 'builtin',
        'provider_instance': 'builtin',
      },
    ],
  };

  @override
  Future<UpdateChannel> getUpdateChannel({
    required UpdateChannel defaultChannel,
  }) async => defaultChannel;
  QueueOption? lastQueueOption;
  final searches = <String>[];
  final recommendationReads = <RecommendationView>[];
  Future<void>? homeRecommendationLoad;
  final artistReads = <String>[];
  bool hasFeaturedArtwork = false;
  bool hasExploreExamples = false;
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
    if (artist != null)
      'album': {'item_id': 'album', 'provider': 'library', 'name': 'Testalbum'},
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
      'name': switch (itemId) {
        'chart-artist' => 'Chart-Artist',
        'similar' => 'Testinterpret',
        _ => itemId,
      },
      'metadata': {
        if (itemId == 'chart-artist')
          'description': 'Biografie aus dem Katalog',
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
  Future<List<Album>> getArtistAlbums(
    String itemId,
    String provider, {
    bool isBackground = false,
  }) async => [
    Album.fromJson({
      'item_id': 'release',
      'provider': provider,
      'name': 'Testveröffentlichung',
    }),
  ];

  @override
  Future<List<Artist>> getSimilarArtists(
    String itemId,
    String provider, {
    int limit = 25,
  }) async => [
    Artist(itemId: 'similar', provider: provider, name: 'Testinterpret'),
  ];

  @override
  Future<List<Track>> getArtistTopTracks(
    String itemId,
    String provider,
  ) async => [
    Track.fromJson({
      'item_id': 'top-track',
      'provider': provider,
      'name': 'Top-Titel des Künstlers',
      'duration': 125,
      'album': {
        'item_id': 'album',
        'provider': provider,
        'name': 'Top-Album',
        'year': 2024,
      },
      'artists': [
        {'item_id': itemId, 'provider': provider, 'name': 'Top-Artist'},
      ],
    }),
    track('Zweiter Top-Titel'),
  ];

  @override
  Future<Album> getAlbum(String itemId, String provider) async =>
      Album.fromJson({
        'item_id': itemId,
        'provider': provider,
        'name': 'Testveröffentlichung',
        'year': 2024,
      });

  @override
  Future<List<Track>> getAlbumTracks(String itemId, String provider) async => [
    track('Titel der Testveröffentlichung'),
  ];

  @override
  Future<List<Track>> getSimilarTracks(
    String itemId,
    String provider, {
    int limit = 50,
    bool allowLookup = true,
  }) async => const [];

  @override
  Future<List<Track>> getTrackVersions(String itemId, String provider) async =>
      const [];

  @override
  Future<Playlist> getPlaylist(String itemId, String provider) async =>
      Playlist.fromJson({
        'item_id': itemId,
        'provider': provider,
        'name': 'Radio-Mix',
        'owner': 'Testredaktion',
        'is_editable': hasEditablePlaylists,
        if (hasPlaylistSortSupport) ..._playlistAccessFields(itemId),
      });

  @override
  Future<List<Track>> getPlaylistTracks(
    String itemId,
    String provider, {
    bool forceRefresh = false,
    bool allowDynamicTracks = false,
  }) async => [
    track('Test-Playlisttitel'),
    if (hasPlaylistSortSupport) track('Weiterer Titel'),
  ];

  @override
  void log(LogLevelPreference level, String category, String message) {}

  @override
  Stream<PlayerState> get playerStateChanges =>
      playerStateUpdates ?? const Stream.empty();

  Stream<PlayerState>? playerStateUpdates;

  @override
  Stream<Queue> get queueChanges async* {
    yield queue;
    if (queueUpdates case final updates?) yield* updates;
  }

  @override
  Future<void> refreshQueue() async {}

  @override
  Future<void> refreshPlayerState() async {}

  @override
  Future<void> selectQueueItem(String itemId) async =>
      selectedQueueItem = itemId;

  @override
  Future<void> deleteQueueItems(List<String> itemIds) async =>
      deletedQueueItems = itemIds;

  @override
  Future<void> removePrivatePlaylistTracks(
    String playlistId,
    List<String> uris,
  ) async => playlistRemoval = (playlistId, uris);

  @override
  Future<bool> supportsPlaylistSort() async => hasPlaylistSortSupport;

  @override
  Future<void> sortPlaylist(String playlistId, PlaylistSort sort) async =>
      playlistSort = (playlistId, sort);

  final seekTargets = <double>[];
  final mediaTransportCommands = <String>[];

  @override
  Future<void> transportPlay() async => mediaTransportCommands.add('play');

  @override
  Future<void> transportPause() async => mediaTransportCommands.add('pause');

  @override
  Future<void> transportSeek(double position) async =>
      seekTargets.add(position);

  @override
  Future<void> setAutoplay(bool enabled) async => autoplay = enabled;

  @override
  Future<void> addPrivatePlaylistTracks(
    String playlistId,
    List<Track> tracks,
  ) async => playlistAddition = (playlistId, tracks);

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  Future<RecommendationSnapshot> getRecommendations({
    required RecommendationView view,
    bool refresh = true,
  }) async {
    recommendationReads.add(view);
    if (view == RecommendationView.home) await homeRecommendationLoad;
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
              if (hasExploreExamples) ...[
                RecommendationFolder(
                  itemId: 'global_artist_radio_playlists',
                  provider: 'library',
                  title: 'Das hören andere',
                  items: [
                    Playlist.fromJson({
                      'item_id': 'radio-mix',
                      'provider': 'library',
                      'name': 'Radio-Mix',
                    }),
                  ],
                ),
                RecommendationFolder(
                  itemId: 'global_seasonal_playlists',
                  provider: 'library',
                  title: 'Saisonale Playlists',
                  items: [
                    Playlist.fromJson({
                      'item_id': 'winter-mix',
                      'provider': 'library',
                      'name': 'Wintermix',
                    }),
                  ],
                ),
                RecommendationFolder(
                  itemId: 'global_mood_playlists',
                  provider: 'library',
                  title: 'Stimmungs-Playlists',
                  items: [
                    Playlist.fromJson({
                      'item_id': 'global_mood_playlist_relax',
                      'provider': 'library',
                      'name': 'Ruhe',
                      'owner': 'Mood owner',
                      'metadata': {
                        'images': [
                          {
                            'type': 'thumb',
                            'path': 'mood.png',
                            'provider': 'lastfm_recommendations_enhanced--test',
                          },
                        ],
                      },
                    }),
                    Playlist.fromJson({
                      'item_id': 'global_mood_playlist_unknown',
                      'provider': 'library',
                      'name': 'Andere Stimmung',
                    }),
                  ],
                ),
                RecommendationFolder(
                  itemId: 'de_popular_artist_albums',
                  provider: 'library',
                  title: 'Alben',
                  items: [
                    Album.fromJson({
                      'item_id': 'chart-album',
                      'provider': 'library',
                      'name': 'Chart-Album',
                      'year': 2024,
                      'artists': [
                        {
                          'item_id': 'act',
                          'provider': 'library',
                          'name': 'Album-Interpret',
                        },
                      ],
                    }),
                  ],
                ),
                RecommendationFolder(
                  itemId: 'de_top_tracks',
                  provider: 'library',
                  title: 'DE-Tracks',
                  items: [track('Deutschland-Titel', artist: 'DE-Interpret')],
                ),
                RecommendationFolder(
                  itemId: 'global_top_artists',
                  provider: 'library',
                  title: 'Artists',
                  items: [
                    Artist.fromJson({
                      'item_id': 'chart-artist',
                      'provider': 'library',
                      'name': 'Chart-Artist',
                      'metadata': {
                        'genres': ['Synthpop'],
                      },
                    }),
                  ],
                ),
              ],
              RecommendationFolder(
                itemId: 'global_top_tracks',
                provider: 'library',
                title: 'Charts',
                items: hasFeaturedArtwork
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

  int playlistCount = 1;
  String? createdPlaylistName;

  @override
  Future<void> createPrivatePlaylist(String name) async =>
      createdPlaylistName = name;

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
      for (var number = 1; number <= playlistCount; number++)
        {
          'item_id': 'playlist-$number',
          'name': 'Server-Playlist ${number.toString().padLeft(2, '0')}',
          'provider': 'library',
          'is_editable': hasEditablePlaylists,
          if (hasPlaylistSortSupport)
            ..._playlistAccessFields('playlist-$number'),
        },
      if (createdPlaylistName case final name?)
        {
          'item_id': 'created-playlist',
          'name': name,
          'provider': 'library',
          'is_editable': true,
        },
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
  }) async {
    lastQueueOption = option;
    played.addAll(mediaItems);
  }
}

class _TvSession extends ChangeNotifier implements AppSessionController {
  _TvSession({this.isAuthenticated = true});

  @override
  final _TvCatalog coreBridge = _TvCatalog();

  @override
  late final MashinCoreBridgeEvents coreEvents = MashinCoreBridgeEvents(
    coreBridge: coreBridge,
  );

  @override
  String get audioProfile => _audioProfile;
  String _audioProfile = 'flac';

  @override
  Future<void> setAudioProfile(String audioProfile) async {
    _audioProfile = audioProfile;
    notifyListeners();
  }

  @override
  late final UserData userDataController = UserData(coreBridge: coreBridge);

  @override
  void dispose() {
    coreEvents.dispose();
    userDataController.dispose();
    super.dispose();
  }

  @override
  bool isAuthenticated;
  @override
  bool isLoading = false;
  @override
  ThemePreference get themePreference => ThemePreference.dark;
  @override
  LogLevelPreference logLevel = LogLevelPreference.info;
  @override
  List<String> get selectedRemotePlayerIds => const ['living-room'];
  SessionSettingsUpdate? savedSettings;

  @override
  Future<void> saveSessionSettings(SessionSettingsUpdate settings) async {
    savedSettings = settings;
    logLevel = settings.logLevel;
    notifyListeners();
  }

  @override
  AccentColorPreference accentColor = const AccentColorPreference();
  @override
  Future<void> setAccentColor(AccentColorPreference color) async {
    accentColor = color;
    notifyListeners();
  }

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
  testWidgets('TV page status preserves remote focus on failure', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    Widget page(bool isLoading) => MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: TvPage(
          title: 'Suche',
          loadStatus: PageLoadStatus(
            isTv: true,
            isLoading: isLoading,
            hasLoadError: !isLoading,
          ),
          sections: [TextField(focusNode: focus)],
        ),
      ),
    );
    await tester.pumpWidget(page(true));
    focus.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final spinner = find.byType(CircularProgressIndicator);
    expect(tester.getSize(spinner), const Size.square(22));
    final position = tester.getCenter(spinner);
    expect(
      position.dx,
      greaterThan(tester.getRect(find.byType(TvPage)).right - 64),
    );
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(page(false));
    expect(spinner, findsNothing);
    expect(tester.getCenter(find.byIcon(Icons.cloud_off_outlined)), position);
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final isTable in [false, true]) {
    testWidgets('TV track container plays following tracks: table=$isTable', (
      tester,
    ) async {
      final bridge = _TvCatalog();
      final tracks = [
        'Track A',
        'Track B',
        'Track C',
      ].map(_TvCatalog.track).toList();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final buildTile = sessionMediaTileBuilder(context, bridge);
                return isTable
                    ? TvPage(
                        title: 'Testseite',
                        sections: [
                          MediaTableSectionTv(
                            title: 'Tracks',
                            items: tracks,
                            buildTile: buildTile,
                          ),
                        ],
                      )
                    : MediaListSectionTv(
                        title: 'Tracks',
                        items: tracks.map(buildTile).toList(),
                      );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Track B'));
      await tester.pumpAndSettle();
      expect(bridge.played, [tracks[1], tracks[2]]);
      expect(bridge.lastQueueOption, QueueOption.replace);
    });
  }

  testWidgets(
    'TV single-track menu opens media details and adds to a playlist',
    (tester) async {
      final session = _TvSession();
      session.coreBridge.hasFeaturedArtwork = true;
      session.coreBridge.hasEditablePlaylists = true;
      await session.userDataController.refreshLibrarySnapshot();
      await _launch(tester, const Size(960, 540), session: session);

      Future<void> holdOk() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
      }

      Finder action(String label) => find.widgetWithText(OutlinedButton, label);

      await holdOk();
      await holdOk();
      expect(action('Künstler:in öffnen'), findsOneWidget);
      expect(action('Album öffnen'), findsOneWidget);
      await tester.ensureVisible(action('Zu Wiedergabeliste hinzufügen'));
      await tester.tap(action('Zu Wiedergabeliste hinzufügen'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(action('Album öffnen'), findsOneWidget);
      await tester.tap(action('Zu Wiedergabeliste hinzufügen'));
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      final (playlistId, tracks) = session.coreBridge.playlistAddition!;
      expect(playlistId, 'playlist-1');
      expect(tracks.single.name, 'Server-Titel 1');

      await holdOk();
      await holdOk();
      await tester.ensureVisible(action('Album öffnen'));
      await tester.tap(action('Album öffnen'));
      await tester.pumpAndSettle();
      expect(find.text('Titel der Testveröffentlichung'), findsOneWidget);
    },
  );

  testWidgets('TV remote selects tracks and opens a batch action overlay', (
    tester,
  ) async {
    final session = _TvSession();
    await _launch(tester, const Size(960, 540), session: session);
    final first = find.widgetWithText(TvMediaCard, 'Server-Titel 1');
    final second = find.widgetWithText(TvMediaCard, 'Server-Titel 2');

    Finder indicator(Finder card) => find.descendant(
      of: card,
      matching: find.byKey(const ValueKey('tv-selection-indicator')),
    );
    Finder check(Finder card) => find.descendant(
      of: indicator(card),
      matching: find.byIcon(Icons.check),
    );

    Future<void> holdOk() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    await holdOk();
    expect(check(first), findsOneWidget);
    expect(
      tester
          .widgetList<Transform>(
            find.descendant(of: first, matching: find.byType(Transform)),
          )
          .any(
            (transform) =>
                (transform.transform.storage[0] - 0.85).abs() < 0.001,
          ),
      isTrue,
    );
    expect(check(second), findsNothing);
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: indicator(second),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      1,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(session.coreBridge.played, isEmpty);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    double coverScale() => tester
        .widgetList<Transform>(
          find.descendant(of: second, matching: find.byType(Transform)),
        )
        .map((cover) => cover.transform.storage[0])
        .reduce((first, second) => first < second ? first : second);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 95));
    final scaleAtRelease = coverScale();
    expect(scaleAtRelease, inExclusiveRange(0.85, 1.0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(check(second), findsOneWidget);
    expect(coverScale(), closeTo(scaleAtRelease, 0.001));
    await tester.pump(const Duration(milliseconds: 95));
    expect(coverScale(), inExclusiveRange(0.85, scaleAtRelease));
    await tester.pump(const Duration(milliseconds: 190));
    expect(coverScale(), closeTo(0.85, 0.001));
    await _press(tester, LogicalKeyboardKey.enter);
    expect(check(second), findsNothing);
    await _press(tester, LogicalKeyboardKey.enter);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 379));
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('2 ausgewählt'), findsOneWidget);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('2 ausgewählt'), findsOneWidget);
    final menuButtons = tester.widgetList<OutlinedButton>(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
      ),
    );
    expect(menuButtons, hasLength(5));
    expect(find.text('Zu Favoriten hinzufügen'), findsOneWidget);
    expect(find.text('Künstler:in öffnen'), findsNothing);
    expect(find.text('Album öffnen'), findsNothing);
    double previousTop = 0;
    for (final (label, icon, quarterTurns) in [
      ('Abspielen', Icons.play_arrow, 0),
      ('Radio starten', Icons.radio_outlined, 0),
      ('Als Nächstes spielen', Icons.keyboard_return, 2),
      ('Als Letztes spielen', Icons.last_page, 0),
    ]) {
      final button = find.widgetWithText(OutlinedButton, label);
      final top = tester.getTopLeft(button).dy;
      expect(top, greaterThan(previousTop));
      previousTop = top;
      final rotation = tester.widget<RotatedBox>(
        find.descendant(of: button, matching: find.byType(RotatedBox)),
      );
      expect(rotation.quarterTurns, quarterTurns);
      expect((rotation.child! as Icon).icon, icon);
    }
    expect(session.coreBridge.played, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(check(first), findsOneWidget);
    expect(check(second), findsOneWidget);

    await holdOk();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      Focus.of(
        tester.element(find.text('Als Nächstes spielen')),
      ).hasPrimaryFocus,
      isTrue,
    );
    final action = find.widgetWithText(OutlinedButton, 'Als Nächstes spielen');
    final actionStyle = tester.widget<OutlinedButton>(action).style!;
    final colors = tester.element(action).mashinColors;
    for (final state in [WidgetState.focused, WidgetState.hovered]) {
      expect(actionStyle.backgroundColor!.resolve({state}), colors.textPrimary);
      expect(actionStyle.iconColor!.resolve({state}), colors.bgPrimary);
      expect(actionStyle.side!.resolve({state}), BorderSide.none);
    }
    expect(actionStyle.backgroundColor!.resolve({}), Colors.transparent);
    expect(actionStyle.foregroundColor!.resolve({}), colors.textSecondary);
    expect(actionStyle.side!.resolve({}), BorderSide.none);
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.played.map((item) => item.name), [
      'Server-Titel 1',
      'Server-Titel 2',
    ]);
    expect(session.coreBridge.lastQueueOption, QueueOption.next);
    expect(check(first), findsNothing);

    await holdOk();
    expect(check(second), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(check(second), findsNothing);
    expect(
      Focus.of(tester.element(find.text('Server-Titel 2'))).hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets(
    'TV track table builds only nearby rows during remote navigation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 540);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = _TvCatalog();
      final tracks = List.generate(
        100,
        (index) => _TvCatalog.track('Track ${index + 1}'),
      );
      final built = <String>{};
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final buildTile = sessionMediaTileBuilder(context, bridge);
                return TvPage(
                  title: 'Testseite',
                  sections: [
                    OutlinedButton(
                      onPressed: () {},
                      child: const Text('Vor der Tabelle'),
                    ),
                    MediaTableSectionTv(
                      title: 'Tracks',
                      items: tracks,
                      buildTile: (track) {
                        built.add(track.name);
                        return buildTile(track);
                      },
                    ),
                    OutlinedButton(
                      onPressed: () {},
                      child: const Text('Nach der Tabelle'),
                    ),
                    for (var index = 1; index <= 16; index++)
                      SizedBox(
                        height: 180,
                        child: OutlinedButton(
                          onPressed: () {},
                          child: Text('Weiterer Abschnitt $index'),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(built.length, lessThan(20));
      expect(find.text('Track 100'), findsNothing);
      expect(find.text('Weiterer Abschnitt 16'), findsNothing);

      void expectFocus(String title) => expect(
        Focus.of(
          tester.element(find.text(title).hitTestable()),
        ).hasPrimaryFocus,
        isTrue,
      );

      Focus.of(tester.element(find.text('Vor der Tabelle'))).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('Track 1');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 30));
      for (var repeat = 0; repeat < 97; repeat++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expectFocus('Track 99');
      expect(find.byType(TvMediaCard).evaluate().length, lessThan(20));
      expect(find.text('Track 1'), findsNothing);
      await _press(tester, LogicalKeyboardKey.select);
      expect(bridge.played, tracks.skip(98));
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('Track 100');
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus('Nach der Tabelle');
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expectFocus('Track 100');
      expect(find.text('Weiterer Abschnitt 16'), findsNothing);
    },
  );

  testWidgets('TV artist detail follows desktop order and supports D-pad', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = _TvCatalog();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: ArtistDetailPageTv(
          artist: Artist(
            itemId: 'chart-artist',
            provider: 'library',
            name: 'Chart-Artist',
          ),
          coreBridge: catalog,
          buildTile: (context, item) =>
              TvMediaTile(title: item.name, onOpen: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const biography = 'Biografie aus dem Katalog';

    void expectFocus(String label) => expect(
      Focus.of(tester.element(find.text(label))).hasPrimaryFocus,
      isTrue,
    );

    expect(find.text('Zurück'), findsNothing);
    expect(tester.getSize(find.byType(ClipOval)), const Size.square(200));
    expectFocus('Abspielen');
    for (final label in ['Abspielen', 'Zufällig', 'Radio']) {
      final finder = find.widgetWithText(OutlinedButton, label);
      final style = tester.widget<OutlinedButton>(finder).style!;
      final colors = Theme.of(tester.element(finder)).colorScheme;
      for (final state in [WidgetState.focused, WidgetState.hovered]) {
        expect(style.backgroundColor!.resolve({state}), colors.primary);
        expect(style.foregroundColor!.resolve({state}), colors.onPrimary);
        expect(style.iconColor!.resolve({state}), colors.onPrimary);
        expect(style.side!.resolve({state}), BorderSide.none);
      }
      expect(style.backgroundColor!.resolve({}), isNull);
      expect(style.side!.resolve({}), isNull);
      expect(
        style.backgroundColor!.resolve({
          WidgetState.hovered,
          WidgetState.disabled,
        }),
        isNull,
      );
    }
    await _press(tester, LogicalKeyboardKey.enter);
    expect(catalog.played.first.name, 'Top-Titel des Künstlers');
    expect(find.text('Mehr'), findsNothing);
    final preview = find.widgetWithText(OutlinedButton, biography);
    final previewStyle = tester.widget<OutlinedButton>(preview).style!;
    expect(previewStyle.side!.resolve({})!.color, Colors.transparent);
    expect(
      previewStyle.side!.resolve({WidgetState.focused})!.color,
      Theme.of(tester.element(preview)).colorScheme.outlineVariant,
    );
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expectFocus(biography);
    await _press(tester, LogicalKeyboardKey.select);
    final fullDescription = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(biography),
    );
    expect(tester.widget<Text>(fullDescription).maxLines, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(fullDescription, findsNothing);
    expectFocus(biography);
    for (final (label, heading) in [
      ('Testveröffentlichung', 'Veröffentlichungen'),
      ('Testinterpret', 'Ähnliche Interpreten'),
      ('Top-Titel des Künstlers', 'Toplieder'),
      ('Zweiter Top-Titel', 'Toplieder'),
    ]) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expectFocus(label);
      expect(find.text(heading), findsOneWidget);
    }
    for (final label in [
      '#',
      'Titel',
      'Dauer',
      'Album',
      'Artist',
      'Jahr',
      'Quelle',
    ]) {
      expect(find.text(label), findsNothing);
    }
    for (final label in ['2:05', 'Top-Album', 'Top-Artist', '2024']) {
      expect(find.text(label), findsOneWidget);
    }
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expectFocus('Top-Titel des Künstlers');
  });

  testWidgets('TV artist tiles open details and restore focus on return', (
    tester,
  ) async {
    final session = _TvSession()..coreBridge.hasExploreExamples = true;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.explore));
    await tester.pumpAndSettle();
    final source = Focus.of(tester.element(find.text('Chart-Artist')));
    source.requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.enter);
    final detail = find.byType(ArtistDetailPageTv);
    final rail = find.byKey(const ValueKey('tv-navigation-rail'));
    expect(detail, findsOneWidget);
    expect(
      tester.getRect(detail),
      Rect.fromLTRB(tester.getRect(rail).right, 0, 960, 540),
    );
    final backdrop = find.descendant(
      of: detail,
      matching: find.byType(ImageFiltered),
    );
    expect(tester.getTopLeft(backdrop), tester.getTopLeft(detail));
    expect(tester.getTopRight(backdrop), tester.getTopRight(detail));
    expect(find.text('Biografie aus dem Katalog'), findsOneWidget);
    expect(session.coreBridge.played, isEmpty);

    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(
      tester
          .widget<TextButton>(_navigation(TvDestination.explore))
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      Focus.of(tester.element(find.text('Abspielen'))).hasPrimaryFocus,
      isTrue,
    );

    for (var step = 0; step < 3; step++) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
    }
    final heartButton = find.byWidgetPredicate(
      (widget) =>
          widget is IconButton && widget.tooltip == 'Als Favorit markieren',
    );
    final favorite = find.descendant(
      of: heartButton,
      matching: find.byIcon(Icons.favorite_border),
    );
    expect(Focus.of(tester.element(favorite)).hasPrimaryFocus, isTrue);
    final heart = tester.widget<IconButton>(heartButton);
    expect(heart.style!.side!.resolve({}), isNull);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final menuFocus = Focus.of(
      tester.element(find.byIcon(Icons.more_vert_outlined)),
    );
    expect(menuFocus.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Zu Favoriten hinzufügen'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      Focus.of(
        tester.element(find.text('Als Nächstes spielen')),
      ).hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.lastQueueOption, QueueOption.next);
    expect(session.coreBridge.played.single.itemId, 'chart-artist');
    expect(menuFocus.hasPrimaryFocus, isTrue);
    for (var step = 0; step < 4; step++) {
      await _press(tester, LogicalKeyboardKey.arrowLeft);
    }

    for (var section = 0; section < 3; section++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    final similar = Focus.of(tester.element(find.text('Testinterpret')));
    expect(similar.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(session.coreBridge.artistReads, contains('similar'));
    expect(find.text('Biografie aus dem Katalog'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(similar.hasPrimaryFocus, isTrue);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    final album = Focus.of(tester.element(find.text('Testveröffentlichung')));
    expect(album.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(rail, findsOneWidget);
    expect(find.text('Zur Bibliothek'), findsNothing);
    expect(find.text('2024 · 1 Titel'), findsOneWidget);
    final albumPlay = find.text('Abspielen');
    expect(Focus.of(tester.element(albumPlay)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      Focus.of(
        tester.element(find.text('Titel der Testveröffentlichung')),
      ).hasPrimaryFocus,
      isTrue,
    );
    final trackRow = find.widgetWithText(
      TvMediaCard,
      'Titel der Testveröffentlichung',
    );
    final provider = find.descendant(
      of: trackRow,
      matching: find.byType(MediaItemProviderIcon),
    );
    final providerBeforeSelection = tester.getRect(provider);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 380));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    final indicator = find.descendant(
      of: trackRow,
      matching: find.byKey(const ValueKey('tv-selection-indicator')),
    );
    expect(
      find.descendant(of: indicator, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    final indicatorRect = tester.getRect(indicator);
    expect(
      indicatorRect.center.dy,
      closeTo(tester.getCenter(trackRow).dy, 0.01),
    );
    expect(tester.getRect(provider), providerBeforeSelection);
    expect(
      indicatorRect.left - providerBeforeSelection.right,
      greaterThanOrEqualTo(8),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(trackRow, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(album.hasPrimaryFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ArtistDetailPageTv), findsNothing);
    expect(source.hasPrimaryFocus, isTrue);
  });

  testWidgets('TV editable playlists expose management and track removal', (
    tester,
  ) async {
    final session = _TvSession()..coreBridge.hasEditablePlaylists = true;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.playlists));
    await tester.pumpAndSettle();
    final tile = find.text('Server-Playlist 01');
    Focus.of(tester.element(tile)).requestFocus();
    await tester.pumpAndSettle();

    Future<void> openSelectionMenu() async {
      for (var hold = 0; hold < 2; hold++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
      }
    }

    await openSelectionMenu();
    for (final label in ['Umbenennen', 'Cover aktualisieren', 'Löschen']) {
      expect(find.widgetWithText(OutlinedButton, label), findsOneWidget);
    }
    final delete = find.widgetWithText(OutlinedButton, 'Löschen');
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Wiedergabeliste löschen'), findsOneWidget);
    final cancelIcon = find.descendant(
      of: find.widgetWithText(OutlinedButton, 'Abbrechen'),
      matching: find.byIcon(Icons.close),
    );
    final deleteIcon = find.descendant(
      of: delete,
      matching: find.byIcon(Icons.delete_outline),
    );
    expect(Focus.of(tester.element(cancelIcon)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(Focus.of(tester.element(deleteIcon)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Wiedergabeliste löschen'), findsNothing);
    expect(tile, findsOneWidget);

    await openSelectionMenu();
    final open = find.widgetWithText(OutlinedButton, 'Wiedergabeliste öffnen');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final track = find.text('Test-Playlisttitel');
    Focus.of(tester.element(track)).requestFocus();
    await tester.pumpAndSettle();
    await openSelectionMenu();
    final remove = find.widgetWithText(
      OutlinedButton,
      'Aus Wiedergabeliste entfernen',
    );
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    final (playlistId, uris) = session.coreBridge.playlistRemoval!;
    expect(playlistId, 'playlist-1');
    expect(uris, ['library://track/Test-Playlisttitel']);
    expect(track, findsNothing);
  });

  testWidgets('TV playlist sort can be confirmed or canceled with the remote', (
    tester,
  ) async {
    final session = _TvSession()
      ..coreBridge.hasEditablePlaylists = true
      ..coreBridge.hasPlaylistSortSupport = true;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.playlists));
    await tester.pumpAndSettle();
    final tile = find.text('Server-Playlist 01');
    Focus.of(tester.element(tile)).requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.select);
    final more = find.byIcon(Icons.more_vert_outlined);
    bool hasFocus(Finder finder) =>
        Focus.of(tester.element(finder)).hasPrimaryFocus;
    Future<void> openSort() async {
      Focus.of(tester.element(more)).requestFocus();
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocus(find.text('Inhalt sortieren')), isTrue);
      await _press(tester, LogicalKeyboardKey.select);
      expect(find.textContaining('dauerhaft'), findsOneWidget);
      expect(hasFocus(find.text('Titel')), isTrue);
    }

    await openSort();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Inhalt sortieren'), findsNothing);
    expect(hasFocus(more), isTrue);
    expect(session.coreBridge.playlistSort, isNull);

    await openSort();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(hasFocus(find.text('Dauer')), isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    if (!hasFocus(find.text('Absteigend'))) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(hasFocus(find.text('Absteigend')), isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(hasFocus(find.text('Sortieren')), isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    final (playlistId, sort) = session.coreBridge.playlistSort!;
    expect(playlistId, 'playlist-1');
    expect(sort.field, PlaylistSortField.duration);
    expect(sort.isDescending, isTrue);
    expect(find.text('Inhalt sortieren'), findsNothing);
    expect(hasFocus(more), isTrue);
  });

  testWidgets('TV playlist sort is hidden for an editable foreign playlist', (
    tester,
  ) async {
    final session = _TvSession()
      ..coreBridge.hasEditablePlaylists = true
      ..coreBridge.hasPlaylistSortSupport = true
      ..coreBridge.hasExploreExamples = true;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.explore));
    await tester.pumpAndSettle();
    Focus.of(tester.element(find.text('Radio-Mix'))).requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.select);
    await tester.tap(find.byTooltip('Weitere Optionen'));
    await tester.pumpAndSettle();
    expect(find.text('Als Nächstes spielen'), findsOneWidget);
    expect(find.text('Inhalt sortieren'), findsNothing);
  });

  testWidgets('TV playlist tiles open details and restore focus on return', (
    tester,
  ) async {
    final session = _TvSession()..coreBridge.hasExploreExamples = true;
    final queueUpdates = StreamController<Queue>.broadcast();
    final playerUpdates = StreamController<PlayerState>.broadcast();
    addTearDown(queueUpdates.close);
    addTearDown(playerUpdates.close);
    session.coreBridge.queueUpdates = queueUpdates.stream;
    session.coreBridge.playerStateUpdates = playerUpdates.stream;
    await session.coreEvents.start();
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.explore));
    await tester.pumpAndSettle();
    final source = Focus.of(tester.element(find.text('Radio-Mix')));
    source.requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.enter);

    expect(find.byKey(const ValueKey('tv-navigation-rail')), findsOneWidget);
    expect(find.text('Wiedergabeliste'), findsOneWidget);
    expect(find.textContaining('Testredaktion'), findsOneWidget);
    expect(session.coreBridge.played, isEmpty);
    final play = find.text('Abspielen');
    expect(Focus.of(tester.element(play)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.played.single.itemId, 'Test-Playlisttitel');
    await _press(tester, LogicalKeyboardKey.arrowDown);
    final track = find.text('Test-Playlisttitel');
    final trackFocus = Focus.of(tester.element(track));
    final colors = tester.element(track).mashinColors;
    Color? titleColor() => tester.widget<Text>(track).style?.color;
    final trackRow = find.ancestor(
      of: track,
      matching: find.byType(TvMediaCard),
    );
    Finder rowChild(Finder matching) =>
        find.descendant(of: trackRow, matching: matching);
    final rowNumber = rowChild(find.text('1'));
    final pauseIcon = rowChild(find.byIcon(Icons.pause));
    final playIcon = rowChild(find.byIcon(Icons.play_arrow));
    expect(trackFocus.hasPrimaryFocus, isTrue);
    expect(titleColor(), isNull);
    expect(rowNumber, findsOneWidget);

    queueUpdates.add(
      Queue(
        currentIndex: 0,
        items: [
          QueueItem(
            queueItemId: 'playlist-track',
            mediaItem: _TvCatalog.track('Test-Playlisttitel'),
          ),
        ],
      ),
    );
    playerUpdates.add(const PlayerState(playbackState: PlayState.playing));
    await tester.pump();
    await tester.pump();
    expect(
      session.coreEvents.mediaSessionState.displayedMedia?.itemId,
      'Test-Playlisttitel',
    );
    expect(TvPlaybackScope.maybeOf(tester.element(track)), session.coreEvents);
    expect(trackFocus.hasPrimaryFocus, isTrue);
    expect(titleColor(), isNot(anyOf(isNull, colors.accent)));
    expect(pauseIcon, findsOneWidget);
    expect(tester.widget<Icon>(pauseIcon).color, titleColor());
    expect(playIcon, findsNothing);
    expect(rowNumber, findsNothing);
    expect(find.byKey(const ValueKey('tv-player-panel')), findsNothing);

    playerUpdates.add(const PlayerState(playbackState: PlayState.buffering));
    await tester.pump();
    expect(rowChild(find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(pauseIcon, findsNothing);

    playerUpdates.add(const PlayerState(playbackState: PlayState.paused));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(titleColor(), colors.accent);
    expect(playIcon, findsOneWidget);
    expect(pauseIcon, findsNothing);
    queueUpdates.add(
      Queue(
        currentIndex: 0,
        items: [
          QueueItem(
            queueItemId: 'other-track',
            mediaItem: _TvCatalog.track('Anderer Titel'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(titleColor(), isNull);
    expect(playIcon, findsNothing);
    expect(rowNumber, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(track, findsNothing);
    expect(source.hasPrimaryFocus, isTrue);
  });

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
    await _revealTvSection(tester, metadata);
    await tester.tap(metadata);
    await tester.pumpAndSettle();
    expect(find.text('Metadaten-Cache leeren (0 B)'), findsOneWidget);
    await _revealTvSection(tester, images);
    await tester.tap(images);
    await tester.pumpAndSettle();
    expect(find.text('Bild-Cache leeren (0 B)'), findsOneWidget);
  });

  testWidgets('TV settings apply manual accent and display app information', (
    tester,
  ) async {
    final session = _TvSession();
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.settings));
    await tester.pumpAndSettle();
    final manual = find.text('Manuell');
    await tester.ensureVisible(manual);
    final manualFocus = Focus.of(tester.element(manual));
    manualFocus.requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.accentColor.mode, AccentColorMode.manual);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<Tooltip>(),
      isNotNull,
    );
    final blue = find.byTooltip('Blau');
    await tester.ensureVisible(blue);
    await tester.tap(blue);
    await tester.pumpAndSettle();
    expect(session.accentColor.manualColor, 0xFF1565C0);
    expect(
      Theme.of(tester.element(manual)).colorScheme.primary,
      AppTheme.dark(seedColor: const Color(0xFF1565C0)).colorScheme.primary,
    );

    final hex = find.byKey(const Key('settings-accent-hex'));
    await tester.ensureVisible(hex);
    await tester.enterText(hex, '#00796B');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(session.accentColor.manualColor, 0xFF00796B);

    final info = find.widgetWithText(FilledButton, 'Info');
    await _revealTvSection(tester, info, delta: -180);
    await tester.tap(info);
    await tester.pumpAndSettle();
    for (final label in [
      'Version',
      'Android TV',
      'github.com/joie96/mashin',
      'Update-Kanal',
      'Update suchen',
    ]) {
      await _revealTvSection(tester, find.text(label));
    }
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
    await checkRow([
      find.text('Hell'),
      find.text('Dunkel'),
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.text('Auto'),
      ),
    ]);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expectButtonFocus(
      find.descendant(
        of: find.byType(SegmentedButton<AccentColorMode>),
        matching: find.text('Auto'),
      ),
    );
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await checkRow([
      find.text('Metadaten-Cache leeren (2,0 KiB)'),
      find.text('Bild-Cache leeren (4,0 KiB)'),
      find.byIcon(Icons.refresh),
    ]);
  });

  testWidgets('TV saves Debug and scrolls live logs with the remote', (
    tester,
  ) async {
    final session = _TvSession();
    await _launch(tester, const Size(960, 540), session: session);
    final settings = _navigation(TvDestination.settings);
    final railFocus = tester.widget<TextButton>(settings).focusNode!;
    await tester.tap(settings);
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Log-Level'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    final debugFocus = Focus.of(tester.element(find.text('Debug')));
    final levels = ['Trace', 'Debug', 'Info', 'Warnung', 'Fehler'];
    final levelRow = find.ancestor(
      of: find.text('Debug'),
      matching: find.byType(TvMediaSection),
    );
    final focusedIndex = levels.indexWhere((label) {
      final buttonLabel = find.descendant(
        of: levelRow,
        matching: find.text(label),
      );
      return Focus.of(tester.element(buttonLabel)).hasPrimaryFocus;
    });
    expect(focusedIndex, greaterThanOrEqualTo(0));
    for (var step = 0; step < (focusedIndex - 1).abs(); step++) {
      await _press(
        tester,
        focusedIndex > 1
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight,
      );
    }
    expect(debugFocus.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.savedSettings?.logLevel, LogLevelPreference.debug);
    expect(session.savedSettings?.selectedRemotePlayerIds, ['living-room']);
    expect(session.savedSettings?.accentColor, session.accentColor);
    expect(session.savedSettings?.themePreference, isNull);

    for (var index = 0; index < 60; index++) {
      AppLogBuffer.shared.add('tv log entry $index');
    }
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: find.byType(SettingsLogOutput),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Logausgabe');
    expect(find.text('tv log entry 59').hitTestable(), findsOneWidget);
    final end = position.pixels;
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(position.pixels, lessThan(end));
    AppLogBuffer.shared.add('tv log entry 60');
    await tester.pumpAndSettle();
    expect(position.pixels, lessThan(end));
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('tv log entry 60').hitTestable(), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(railFocus.hasPrimaryFocus, isTrue);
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

  testWidgets(
    'TV row has no idle surface and only genre lists have an accent',
    (tester) async {
      tester.view.physicalSize = const Size(960, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Column(
              children: [
                MediaRowSectionTv(
                  title: 'Top artists',
                  maxDetailLines: 0,
                  items: [
                    TvMediaTile(
                      title: 'Row artist',
                      subtitle: 'Artist type',
                      tertiary: 'Artist genres',
                      onOpen: () {},
                    ),
                  ],
                ),
                const MediaListSectionTv(
                  title: 'Genres',
                  isGenreList: true,
                  items: [
                    TvMediaTile(
                      title: 'Jazz',
                      subtitle: 'Playlist owner',
                      tertiary: 'Playlist access',
                      providerIcon: Icon(
                        Icons.radio,
                        key: ValueKey('genre-provider'),
                      ),
                    ),
                  ],
                ),
                const MediaListSectionTv(
                  title: 'Tracks',
                  items: [
                    TvMediaTile(
                      title: 'Track without accent',
                      subtitle: 'Track artist',
                      tertiary: 'Track album',
                      providerIcon: Icon(Icons.radio, size: 16),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      final rowButton = find.widgetWithText(FilledButton, 'Row artist');
      final colors = tester.element(rowButton).mashinColors;
      final background = tester
          .widget<FilledButton>(rowButton)
          .style!
          .backgroundColor!;
      expect(background.resolve({}), Colors.transparent);
      expect(background.resolve({WidgetState.focused}), colors.textPrimary);

      Finder accentIn(String section, String title) => find.descendant(
        of: find.widgetWithText(MediaListSectionTv, section),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  accentColorFromText(title),
        ),
      );

      final jazzAccent = accentIn('Genres', 'Jazz');
      expect(jazzAccent, findsOneWidget);
      final jazzCard = find.widgetWithText(TvMediaCard, 'Jazz');
      expect(tester.getSize(jazzCard).width, 232);
      expect(find.byKey(const ValueKey('genre-provider')), findsNothing);
      expect(tester.getTopLeft(jazzAccent).dx, tester.getTopLeft(jazzCard).dx);
      final trackCover = find.descendant(
        of: find.widgetWithText(TvMediaCard, 'Track without accent'),
        matching: find.byType(ClipRRect),
      );
      expect(tester.getSize(trackCover), const Size.square(48));
      final trackGap =
          tester.getTopLeft(find.text('Track without accent')).dx -
          tester.getTopRight(trackCover).dx;
      final genreGap =
          tester.getTopLeft(find.text('Jazz')).dx -
          tester.getTopRight(jazzAccent).dx;
      expect(trackGap, 12);
      expect(genreGap, trackGap);
      expect(accentIn('Tracks', 'Track without accent'), findsNothing);
      final trackArtist = find.text('Track artist');
      expect(trackArtist, findsOneWidget);
      expect(
        tester.getTopLeft(find.byIcon(Icons.radio)).dx,
        greaterThan(tester.getTopRight(trackArtist).dx),
      );
      for (final hiddenDetail in [
        'Artist type',
        'Artist genres',
        'Playlist owner',
        'Playlist access',
        'Track album',
      ]) {
        expect(find.text(hiddenDetail), findsNothing);
      }
    },
  );

  for (final isGenreList in [true, false]) {
    final listKind = isGenreList ? 'genre' : 'track';
    testWidgets('TV $listKind list reserves space for centered selection', (
      tester,
    ) async {
      final selection = TvSelectionController();
      addTearDown(selection.dispose);
      const titles = ['Pop', 'Progressive Metal with a long display name'];
      final items = [
        for (final title in titles)
          Playlist.fromJson({
            'item_id': title,
            'provider': 'library',
            'name': title,
          }),
      ];
      const providerIcon = ValueKey('list-provider-icon');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: TvSectionSelection(
              controller: selection,
              child: MediaListSectionTv(
                title: 'Media',
                isGenreList: isGenreList,
                items: [
                  for (final item in items)
                    TvMediaTile(
                      title: item.name,
                      mediaItem: item,
                      providerIcon: const Icon(
                        Icons.music_note,
                        key: providerIcon,
                      ),
                      buildSelectionActions: (_) => [],
                      onOpen: () {},
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      for (final title in titles) {
        final card = find.widgetWithText(TvMediaCard, title);
        final button = find.widgetWithText(FilledButton, title);
        expect(tester.getRect(button), tester.getRect(card), reason: title);
      }

      final title = titles.last;
      final row = find.widgetWithText(FilledButton, title);
      final trailingContent = isGenreList
          ? find.text(title)
          : find.descendant(of: row, matching: find.byKey(providerIcon));
      final contentBeforeSelection = tester.getRect(trailingContent);
      selection.toggle(items.last);
      await tester.pumpAndSettle();

      final indicator = find.descendant(
        of: find.widgetWithText(TvMediaCard, title),
        matching: find.byKey(const ValueKey('tv-selection-indicator')),
      );
      expect(
        find.descendant(of: indicator, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      final indicatorRect = tester.getRect(indicator);
      expect(indicatorRect.center.dy, closeTo(tester.getCenter(row).dy, 0.01));
      expect(tester.getRect(trailingContent), contentBeforeSelection);
      expect(
        indicatorRect.left - contentBeforeSelection.right,
        greaterThanOrEqualTo(8),
      );
    });
  }

  testWidgets('TV genre lists scroll in two-row columns without artwork', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: Column(
                children: [
                  MediaListSectionTv(
                    title: 'Genres',
                    isGenreList: true,
                    items: [
                      TvMediaTile(title: 'Jazz', artwork: Icon(Icons.album)),
                      TvMediaTile(title: 'Soul'),
                      TvMediaTile(title: 'Pop'),
                      TvMediaTile(title: 'Rock'),
                      TvMediaTile(title: 'Funk'),
                    ],
                  ),
                  MediaListSectionTv(
                    title: 'Tracks',
                    items: [
                      TvMediaTile(
                        title: 'Track',
                        artwork: Icon(Icons.music_note),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Finder card(String title) => find.widgetWithText(TvMediaCard, title);
    FocusNode focus(String title) => Focus.of(tester.element(find.text(title)));
    Offset origin(String title) => tester.getTopLeft(card(title));

    expect(find.byIcon(Icons.album), findsNothing);
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(
      tester.getSize(card('Jazz')).width,
      lessThan(tester.getSize(card('Track')).width),
    );
    expect(origin('Jazz').dx, origin('Soul').dx);
    expect(origin('Jazz').dy, origin('Pop').dy);
    expect(origin('Soul').dy, origin('Rock').dy);

    final position = Scrollable.of(
      tester.element(find.text('Jazz')),
      axis: Axis.horizontal,
    ).position;
    focus('Jazz').requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(focus('Soul').hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(focus('Rock').hasPrimaryFocus, isTrue);
    expect(position.pixels, greaterThan(0));
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(focus('Funk').hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focus('Pop').hasPrimaryFocus, isTrue);
  });

  testWidgets('round TV cards only paint a tile background on focus', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Column(
            children: [
              TvMediaCard(
                item: TvMediaTile(
                  title: 'Artist',
                  isCircular: true,
                  onOpen: () {},
                ),
              ),
              const TvMediaCard(
                item: TvMediaTile(title: 'Read-only artist', isCircular: true),
              ),
              const TvMediaCard(item: TvMediaTile(title: 'Album')),
            ],
          ),
        ),
      ),
    );
    final artist = find.widgetWithText(FilledButton, 'Artist');
    final colors = tester.element(artist).mashinColors;
    final artistBackground = tester
        .widget<FilledButton>(artist)
        .style!
        .backgroundColor!;
    expect(artistBackground.resolve({}), Colors.transparent);
    expect(artistBackground.resolve({WidgetState.focused}), colors.textPrimary);

    Color? backgroundOf(String label) {
      final surface = find.descendant(
        of: find.widgetWithText(TvMediaCard, label),
        matching: find.byType(DecoratedBox),
      );
      return (tester.widget<DecoratedBox>(surface).decoration as BoxDecoration)
          .color;
    }

    expect(backgroundOf('Read-only artist'), Colors.transparent);
    expect(backgroundOf('Album'), colors.bgSecondary);
    Focus.of(tester.element(find.text('Read-only artist'))).requestFocus();
    await tester.pumpAndSettle();
    expect(backgroundOf('Read-only artist'), colors.textPrimary);
  });

  testWidgets('TV shelf animates scrolling to the focused tile', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: TvMediaSection(
                children: [
                  for (final label in ['First', 'Second', 'Third'])
                    SizedBox(
                      width: 140,
                      child: TextButton(
                        autofocus: label == 'First',
                        onPressed: () {},
                        child: Text(label),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(position.pixels, position.minScrollExtent);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(
      Focus.of(tester.element(find.text('Third'))).hasPrimaryFocus,
      isTrue,
    );
    expect(position.pixels, position.minScrollExtent);

    await tester.pump(const Duration(milliseconds: 70));
    expect(
      position.pixels,
      inExclusiveRange(position.minScrollExtent, position.maxScrollExtent),
    );
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(position.pixels, position.minScrollExtent);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    final first = find.widgetWithText(TextButton, 'First');
    expect(
      Focus.of(tester.element(find.text('First'))).hasPrimaryFocus,
      isTrue,
    );
    expect(
      tester.getRect(first).left,
      tester.getRect(find.byType(Scrollable)).left,
    );
    expect(position.pixels, position.minScrollExtent);
  });

  testWidgets('shelf boundary animates navigation and restores the same tile', (
    tester,
  ) async {
    await _launch(tester, const Size(960, 540));
    final rail = find.byKey(const ValueKey('tv-navigation-rail'));
    final homeButton = _navigation(TvDestination.home);
    final home = tester.widget<TextButton>(homeButton);
    final homeIcon = find.descendant(
      of: homeButton,
      matching: find.byType(Icon),
    );
    final firstTile = find.text('Server-Titel 1');
    final firstTileX = tester.getTopLeft(firstTile).dx;
    final content = find.byKey(const ValueKey('tv-page-scroll'));
    final contentWidth = tester.getSize(content).width;
    void expectContentFollowsRail() {
      final railGrowth = tester.getSize(rail).width - 74;
      expect(
        tester.getTopLeft(firstTile).dx,
        closeTo(firstTileX + railGrowth, 0.01),
      );
      expect(tester.getSize(content).width, contentWidth);
      expect(tester.getTopLeft(content).dx - tester.getTopRight(rail).dx, 16);
    }

    expect(tester.getSize(rail).width, 74);
    final iconCenterX = tester.getCenter(homeIcon).dx;
    expect(tester.getSize(homeIcon).height, 26);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(home.focusNode!.hasFocus, isFalse);
    expect(tester.getSize(rail).width, 74);
    final colors = tester.element(_navigation(TvDestination.home)).mashinColors;
    expect(tester.widget<Icon>(homeIcon).icon, Icons.home);
    expect(home.style!.backgroundColor!.resolve({}), colors.selection);
    expect(home.style!.foregroundColor!.resolve({}), colors.onSelection);
    expect(
      home.style!.backgroundColor!.resolve({WidgetState.focused}),
      colors.selection,
    );
    expect(
      home.style!.side!.resolve({WidgetState.focused})!.color,
      colors.onSelection,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getSize(rail).width, inExclusiveRange(74, 184));
    expectContentFollowsRail();
    await tester.pumpAndSettle();
    expect(tester.getSize(rail).width, 184);
    expect(tester.getCenter(homeIcon).dx, iconCenterX);
    expect(home.focusNode!.hasFocus, isTrue);
    expectContentFollowsRail();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getSize(rail).width, inExclusiveRange(74, 184));
    expectContentFollowsRail();
    await tester.pumpAndSettle();
    expect(tester.getSize(rail).width, 74);
    expectContentFollowsRail();
    final railRect = tester.getRect(rail);
    final buttonRect = tester.getRect(homeButton);
    final railDecoration = tester
        .widget<AnimatedContainer>(
          find
              .descendant(of: rail, matching: find.byType(AnimatedContainer))
              .first,
        )
        .foregroundDecoration;
    expect(
      railDecoration,
      BoxDecoration(
        border: Border(
          right: BorderSide(color: colors.border.withValues(alpha: 0.15)),
        ),
      ),
    );
    expect(railRect.left, 0);
    expect(railRect.right, 74);
    expect(buttonRect.left - railRect.left, 14);
    expect(railRect.right - buttonRect.right, 14);
    expect(buttonRect.height, buttonRect.width);
    expect(tester.getCenter(homeIcon).dx, railRect.center.dx);
    expect(home.focusNode!.hasFocus, isFalse);
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Server-Titel 1'), findsOneWidget);

    final favorites = _navigation(TvDestination.favorites);
    final favoritesIcon = find.descendant(
      of: favorites,
      matching: find.byType(Icon),
    );
    final favoritesStyle = tester.widget<TextButton>(favorites).style!;
    expect(favoritesStyle.foregroundColor!.resolve({}), colors.textSecondary);
    expect(favoritesStyle.backgroundColor!.resolve({}), Colors.transparent);
    expect(
      tester.widget<Icon>(favoritesIcon).icon,
      Icons.favorite_border_outlined,
    );
    await tester.tap(favorites);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(favoritesIcon, findsNWidgets(2));
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(favoritesIcon).icon, Icons.favorite);
    expect(tester.widget<Icon>(homeIcon).icon, Icons.home_outlined);
  });

  testWidgets('TV remote media keys seek on the shell and in the player', (
    tester,
  ) async {
    final session = _TvSession();
    session.coreBridge.queue = Queue(
      currentIndex: 0,
      items: [
        QueueItem(
          queueItemId: 'current',
          mediaItem: _TvCatalog.track('Aktueller Titel'),
        ),
      ],
    );
    final playerUpdates = StreamController<PlayerState>.broadcast();
    addTearDown(playerUpdates.close);
    session.coreBridge.playerStateUpdates = playerUpdates.stream;
    await session.coreEvents.start();

    await _launch(tester, const Size(960, 540), session: session);
    final panel = find.byKey(const ValueKey('tv-player-panel'));
    expect(panel, findsNothing);

    playerUpdates.add(
      const PlayerState(
        playbackState: PlayState.playing,
        positionMillis: 3000,
        durationMillis: 7000,
      ),
    );
    await tester.pump();
    for (final key in [
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.mediaTrackNext,
      LogicalKeyboardKey.mediaTrackPrevious,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    expect(session.coreBridge.seekTargets, [7, 0]);
    expect(session.coreBridge.mediaTransportCommands, ['pause']);
    expect(panel, findsNothing);

    playerUpdates.add(
      const PlayerState(
        playbackState: PlayState.paused,
        positionMillis: 3000,
        durationMillis: 7000,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tv-now-playing')));
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    await _press(tester, LogicalKeyboardKey.mediaPlay);
    await _press(tester, LogicalKeyboardKey.mediaPause);
    await _press(tester, LogicalKeyboardKey.mediaFastForward);
    await _press(tester, LogicalKeyboardKey.mediaRewind);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.mediaStepForward,
      physicalKey: PhysicalKeyboardKey.mediaTrackNext,
    );
    await tester.sendKeyEvent(
      LogicalKeyboardKey.mediaStepBackward,
      physicalKey: PhysicalKeyboardKey.mediaTrackPrevious,
    );
    expect(session.coreBridge.mediaTransportCommands, [
      'pause',
      'play',
      'pause',
    ]);
    expect(session.coreBridge.seekTargets, [7, 0, 7, 0, 7, 0]);
  });

  testWidgets('TV interpolates only continuous playback position changes', (
    tester,
  ) async {
    final session = _TvSession();
    final updates = StreamController<PlayerState>.broadcast();
    addTearDown(updates.close);
    session.coreBridge.playerStateUpdates = updates.stream;
    session.coreBridge.queue = Queue(
      currentIndex: 0,
      items: [
        QueueItem(queueItemId: 'current', mediaItem: _TvCatalog.track('Title')),
      ],
    );
    await session.coreEvents.start();
    await _launch(tester, const Size(1920, 1080), session: session);

    Future<void> updatePosition(
      int milliseconds, {
      PlayState state = PlayState.playing,
      String trackId = 'current',
    }) async {
      updates.add(
        PlayerState(
          currentQueueItemId: trackId,
          playbackState: state,
          positionMillis: milliseconds,
          durationMillis: 200000,
        ),
      );
      await tester.idle();
      await tester.pump();
    }

    await updatePosition(20000);
    await tester.tap(find.byKey(const ValueKey('tv-now-playing')));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowUp);
    double sliderPosition() => tester.widget<Slider>(find.byType(Slider)).value;
    expect(sliderPosition(), 20);
    await updatePosition(20250);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(sliderPosition(), inExclusiveRange(20, 20.25));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(sliderPosition(), 25.25);
    await tester.pump(const Duration(milliseconds: 250));
    expect(session.coreBridge.seekTargets, [25.25]);
    expect(sliderPosition(), 20.25);

    await updatePosition(60000);
    expect(sliderPosition(), 60);
    await updatePosition(59000);
    expect(sliderPosition(), 59);
    await updatePosition(59250);
    await updatePosition(59300, state: PlayState.paused);
    expect(sliderPosition(), 59.3);
    await updatePosition(59300);
    await updatePosition(59400, trackId: 'next');
    expect(sliderPosition(), 59.4);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    double compactPosition() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;
    expect(compactPosition(), closeTo(59.4 / 200, 0.00001));
    await updatePosition(59650, trackId: 'next');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(compactPosition(), inExclusiveRange(59.4 / 200, 59.65 / 200));
    await tester.pump(const Duration(milliseconds: 250));
    expect(compactPosition(), closeTo(59.65 / 200, 0.00001));
  });

  testWidgets(
    'TV playback stays on the current page until opening the player',
    (tester) async {
      final session = _TvSession();
      final playerUpdates = StreamController<PlayerState>.broadcast();
      addTearDown(playerUpdates.close);
      final track = _TvCatalog.track('Aktueller Titel');
      session.coreBridge.playerStateUpdates = playerUpdates.stream;
      session.coreBridge.queue = Queue(
        currentIndex: 0,
        items: [
          QueueItem(queueItemId: 'current', mediaItem: track, duration: 245),
        ],
      );
      await session.coreEvents.start();
      await _launch(tester, const Size(960, 540), session: session);

      final entry = find.byKey(const ValueKey('tv-now-playing'));
      final panel = find.byKey(const ValueKey('tv-player-panel'));
      final summary = find.byKey(const ValueKey('tv-player-summary'));
      final scrim = find.byKey(const ValueKey('tv-player-scrim'));
      final play = find.widgetWithIcon(IconButton, Icons.play_arrow_sharp);
      final equalizer = find.byKey(const ValueKey('tv-playing-equalizer'));
      final pausedBadge = find.descendant(
        of: entry,
        matching: find.byIcon(Icons.pause_sharp),
      );
      final cover = find.descendant(
        of: entry,
        matching: find.byType(ClipRRect),
      );

      playerUpdates.add(PlayerState(requestedMedia: track));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(entry, findsOneWidget);
      playerUpdates.add(
        const PlayerState(
          playbackState: PlayState.paused,
          positionMillis: 50000,
          durationMillis: 200000,
        ),
      );
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(
        tester.widget<IconButton>(play).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      expect(summary, findsNothing);

      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(panel, findsOneWidget);
      expect(
        tester.widget<IconButton>(play).focusNode!.hasPrimaryFocus,
        isFalse,
      );
      final fade = find.byKey(const ValueKey('tv-player-controls-fade'));
      double controlsOpacity() => tester
          .widget<FadeTransition>(
            find
                .descendant(of: fade, matching: find.byType(FadeTransition))
                .first,
          )
          .opacity
          .value;
      final compactProgress = find.descendant(
        of: summary,
        matching: find.byType(LinearProgressIndicator),
      );

      void expectCompactPlayer() {
        expect(panel, findsNothing);
        expect(play, findsNothing);
        expect(find.text('Warteschlange'), findsNothing);
        expect(
          find.descendant(of: summary, matching: find.text(track.name)),
          findsOneWidget,
        );
        expect(tester.getSize(compactProgress).height, 3);
        expect(tester.getSize(compactProgress).width, lessThan(400));
        final decoration = tester.widget<AnimatedContainer>(scrim).decoration!;
        final gradient =
            (decoration as BoxDecoration).gradient! as LinearGradient;
        expect(gradient.colors.every((color) => color.a >= 0.45), isTrue);
        expect(gradient.colors.last.a, greaterThan(0.85));
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));
      expect(panel, findsOneWidget);
      expect(controlsOpacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pumpAndSettle();
      expectCompactPlayer();
      expect(
        tester.widget<LinearProgressIndicator>(compactProgress).value,
        0.25,
      );
      playerUpdates.add(
        const PlayerState(
          playbackState: PlayState.paused,
          positionMillis: 100000,
          durationMillis: 200000,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<LinearProgressIndicator>(compactProgress).value,
        0.5,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(panel, findsOneWidget);
      expect(controlsOpacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controlsOpacity(), 1);
      await tester.pumpAndSettle();
      expect(summary, findsNothing);
      expect(
        tester.widget<IconButton>(play).focusNode!.hasPrimaryFocus,
        isTrue,
      );

      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(panel, findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(panel, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 130));
      expect(panel, findsOneWidget);
      expect(controlsOpacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pumpAndSettle();
      expectCompactPlayer();

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(controlsOpacity(), allOf(greaterThan(0), lessThan(1)));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(entry, findsOneWidget);
      expect(pausedBadge, findsOneWidget);
      expect(tester.getCenter(pausedBadge), tester.getCenter(cover));
      expect(equalizer, findsNothing);

      playerUpdates.add(const PlayerState(playbackState: PlayState.playing));
      await tester.pump();
      await tester.pump();
      expect(panel, findsNothing);
      expect(pausedBadge, findsNothing);
      expect(tester.getCenter(equalizer), tester.getCenter(cover));
      expect(tester.getSize(equalizer).height, 8);
      final bars = find.descendant(
        of: equalizer,
        matching: find.byType(SizedBox),
      );
      expect(bars, findsNWidgets(3));
      final initialHeight = tester.getSize(bars.first).height;
      await tester.pump(const Duration(milliseconds: 16));
      final nextHeight = tester.getSize(bars.first).height;
      expect(nextHeight, greaterThan(initialHeight));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getSize(bars.first).height, greaterThan(nextHeight));
      playerUpdates.add(const PlayerState(playbackState: PlayState.paused));
      await tester.pumpAndSettle();
      expect(pausedBadge, findsOneWidget);
      expect(equalizer, findsNothing);
    },
  );

  testWidgets('TV player raises the queue and restores remote focus', (
    tester,
  ) async {
    final session = _TvSession();
    final queueUpdates = StreamController<Queue>.broadcast();
    addTearDown(queueUpdates.close);
    session.coreBridge.queueUpdates = queueUpdates.stream;
    session.coreBridge.hasEditablePlaylists = true;
    session.coreBridge.queue = Queue(
      currentIndex: 1,
      items: [
        for (final name in [
          'Vorher',
          'Aktueller Titel',
          'Danach',
          'Zum Schluss',
          for (var index = 1; index <= 12; index++) 'Queue-Titel $index',
        ])
          QueueItem(
            queueItemId: name,
            mediaItem: _TvCatalog.track(name),
            duration: 245,
          ),
      ],
    );
    await session.userDataController.refreshLibrarySnapshot();
    await session.coreEvents.start();
    await _launch(tester, const Size(960, 540), session: session);
    final entry = find.byKey(const ValueKey('tv-now-playing'));
    final rail = find.byKey(const ValueKey('tv-navigation-rail'));
    final cover = find.byKey(const ValueKey('tv-now-playing-cover'));
    final settings = _navigation(TvDestination.settings);
    final title = find.descendant(
      of: entry,
      matching: find.text('Aktueller Titel'),
    );
    expect(title, findsNothing);
    expect(tester.getCenter(cover).dx, tester.getCenter(rail).dx);
    expect(
      tester.getBottomLeft(entry).dy,
      lessThanOrEqualTo(tester.getTopLeft(settings).dy),
    );
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(title, findsOneWidget);
    for (final destination
        in TvDestination.values
            .skip(1)
            .takeWhile(
              (destination) => destination != TvDestination.settings,
            )) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(
        tester
            .widget<TextButton>(_navigation(destination))
            .focusNode!
            .hasPrimaryFocus,
        isTrue,
      );
    }
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(Focus.of(tester.element(cover)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      tester.widget<TextButton>(settings).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(Focus.of(tester.element(cover)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.select);
    expect(entry, findsNothing);

    final queue = find.text('Warteschlange');
    final collapsedTop = tester.getTopLeft(queue).dy;
    final progress = find.byType(Slider);
    final progressRect = tester.getRect(progress);
    final play = find.widgetWithIcon(IconButton, Icons.play_arrow_sharp);
    final previous = find.widgetWithIcon(IconButton, Icons.skip_previous_sharp);
    final next = find.widgetWithIcon(IconButton, Icons.skip_next_sharp);
    final favorite = find.widgetWithIcon(IconButton, Icons.favorite_border);
    final options = find.widgetWithIcon(IconButton, Icons.tune_outlined);
    expect(tester.getCenter(play).dx, closeTo(progressRect.center.dx, 0.01));
    expect(
      (tester.getCenter(previous).dx + tester.getCenter(next).dx) / 2,
      closeTo(progressRect.center.dx, 0.01),
    );
    expect(tester.getRect(favorite).left, closeTo(progressRect.left, 0.01));
    expect(tester.getRect(options).right, closeTo(progressRect.right, 0.01));
    final colors = tester.element(play).mashinColors;
    final sliderTheme = SliderTheme.of(tester.element(progress));
    expect(sliderTheme.activeTrackColor, colors.accent);
    expect(sliderTheme.thumbColor, colors.accent);
    final playStyle = tester.widget<IconButton>(play).style!;
    const focused = {WidgetState.focused};
    expect(playStyle.backgroundColor!.resolve({}), colors.accent);
    expect(playStyle.backgroundColor!.resolve(focused), colors.accent);
    expect(playStyle.iconColor!.resolve(focused), colors.onAccent);
    final focusedPlayRect = tester.getRect(play);
    final nextRect = tester.getRect(next);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final nextIcon = find.byIcon(Icons.skip_next_sharp);
    expect(Focus.of(tester.element(nextIcon)).hasPrimaryFocus, isTrue);
    expect(tester.getRect(play).width, lessThan(focusedPlayRect.width));
    expect(tester.getCenter(play), focusedPlayRect.center);
    expect(tester.getRect(next), nextRect);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(tester.getRect(play), focusedPlayRect);
    final optionsStyle = tester.widget<IconButton>(options).style!;
    expect(optionsStyle.backgroundColor!.resolve({}), Colors.transparent);
    expect(optionsStyle.backgroundColor!.resolve(focused), colors.textPrimary);
    expect(optionsStyle.iconColor!.resolve(focused), colors.bgPrimary);
    expect(find.byIcon(Icons.mic_none_outlined), findsOneWidget);
    expect(find.text('Songtext'), findsNothing);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('Zu Wiedergabeliste hinzufügen'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.select);
    final (playlistId, addedTracks) = session.coreBridge.playlistAddition!;
    expect(playlistId, 'playlist-1');
    expect(addedTracks.single.name, 'Aktueller Titel');
    await tester.tap(find.byIcon(Icons.cell_tower_outlined));
    expect(session.coreBridge.autoplay, isTrue);
    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Klangqualität'), findsOneWidget);
    final studio = find.text('Studio (Flac)');
    final high = find.text('High (Opus 256 kbit/s)');
    final medium = find.text('Medium (Opus 192 kbit/s)');
    ButtonStyle codecStyle(String label) => tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label))
        .style!;
    final studioStyle = codecStyle('Studio (Flac)');
    final highStyle = codecStyle('High (Opus 256 kbit/s)');
    expect(studioStyle.backgroundColor!.resolve({}), colors.selection);
    expect(studioStyle.backgroundColor!.resolve(focused), colors.selection);
    expect(studioStyle.side!.resolve(focused)!.color, colors.onSelection);
    expect(highStyle.backgroundColor!.resolve(focused), colors.textPrimary);
    expect(highStyle.iconColor!.resolve(focused), colors.bgPrimary);
    bool isFocused(Finder label) =>
        Focus.of(tester.element(label)).hasPrimaryFocus;
    expect(isFocused(studio), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(isFocused(high), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(isFocused(studio), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(isFocused(medium), isTrue);
    expect(session.audioProfile, 'flac');
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('Klangqualität'), findsNothing);
    expect(session.audioProfile, 'opus_192k');
    await tester.tap(options);
    await tester.pumpAndSettle();
    expect(isFocused(medium), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(isFocused(high), isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(session.audioProfile, 'opus_192k');

    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.widget<Slider>(progress).focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<Slider>(progress).value, 5);
    expect(session.coreBridge.seekTargets, isEmpty);
    await tester.pump(const Duration(milliseconds: 50));
    expect(session.coreBridge.seekTargets, [5]);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(tester.widget<Slider>(progress).focusNode!.hasPrimaryFocus, isFalse);
    expect(session.coreBridge.seekTargets, [5]);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    final movingTop = tester.getTopLeft(queue).dy;
    await tester.pumpAndSettle();
    expect(
      movingTop,
      inExclusiveRange(tester.getTopLeft(queue).dy, collapsedTop),
    );
    final current = find.descendant(
      of: find.byKey(const ValueKey('Aktueller Titel')),
      matching: find.text('Aktueller Titel'),
    );
    expect(Focus.of(tester.element(current)).hasPrimaryFocus, isTrue);
    final history = find.text('Vorher');
    expect(history.hitTestable(), findsOneWidget);
    final accent = colors.accent;
    final focusedAccent = tester.widget<Text>(current).style!.color!;
    expect(
      focusedAccent.computeLuminance(),
      lessThan(accent.computeLuminance()),
    );
    expect(
      (colors.textPrimary.computeLuminance() + 0.05) /
          (focusedAccent.computeLuminance() + 0.05),
      greaterThanOrEqualTo(4.5),
    );
    expect(tester.widget<Text>(history).style?.color, isNull);
    final playbackIndicator = find.byIcon(Icons.graphic_eq);
    Finder coverIndicator(String title) => find.descendant(
      of: find.byKey(ValueKey(title)),
      matching: playbackIndicator,
    );
    expect(playbackIndicator, findsOneWidget);
    expect(coverIndicator('Aktueller Titel'), findsOneWidget);
    double artworkSize(String title) =>
        tester.widget<TvMediaCard>(find.byKey(ValueKey(title))).artworkSize;
    final currentArtworkSize = artworkSize('Aktueller Titel');
    expect(artworkSize('Vorher'), 136);
    expect(artworkSize('Vorher'), lessThan(currentArtworkSize));
    expect(artworkSize('Danach'), artworkSize('Vorher'));
    Rect focusFrame(String title) => tester.getRect(
      find.descendant(
        of: find.byKey(ValueKey(title)),
        matching: find.byType(FilledButton),
      ),
    );
    final currentFrame = focusFrame('Aktueller Titel');
    final historyFrame = focusFrame('Vorher');
    expect(currentFrame.width, greaterThan(historyFrame.width));
    expect(currentFrame.top, lessThan(historyFrame.top));
    expect(currentFrame.bottom, greaterThan(historyFrame.bottom));
    expect(currentFrame.center.dy, closeTo(historyFrame.center.dy, 0.01));
    expect(focusFrame('Danach').size, historyFrame.size);
    expect(
      tester.getCenter(history).dx,
      lessThan(tester.getCenter(current).dx),
    );
    final queueViewport = find.ancestor(
      of: current,
      matching: find.byType(Scrollable),
    );
    expect(tester.getRect(queueViewport).left, 0);
    expect(tester.getRect(queueViewport).right, 960);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(Focus.of(tester.element(history)).hasPrimaryFocus, isTrue);
    expect(tester.widget<Text>(current).style?.color, accent);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.widget<Text>(current).style?.color, focusedAccent);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      Focus.of(tester.element(find.text('Danach'))).hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.selectedQueueItem, 'Danach');

    Future<void> holdQueueSelect() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
    }

    await holdQueueSelect();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.select);
    await holdQueueSelect();
    expect(find.text('2 ausgewählt'), findsOneWidget);
    await tester.tap(find.text('Aus Queue entfernen'));
    await tester.pumpAndSettle();
    expect(session.coreBridge.deletedQueueItems, ['Danach', 'Zum Schluss']);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      Focus.of(tester.element(find.text('Zum Schluss'))).hasPrimaryFocus,
      isTrue,
    );
    queueUpdates.add(
      Queue(currentIndex: 2, items: session.coreBridge.queue.items),
    );
    await tester.pumpAndSettle();
    final nextCurrent = find.byKey(const ValueKey('Danach'));
    final nextCurrentTitle = find.descendant(
      of: nextCurrent,
      matching: find.text('Danach'),
    );
    expect(tester.widget<Text>(nextCurrentTitle).style?.color, focusedAccent);
    expect(tester.widget<Text>(current).style?.color, isNull);
    expect(playbackIndicator, findsOneWidget);
    expect(coverIndicator('Danach'), findsOneWidget);
    expect(artworkSize('Danach'), currentArtworkSize);
    expect(artworkSize('Aktueller Titel'), artworkSize('Zum Schluss'));
    expect(focusFrame('Danach').size, currentFrame.size);
    expect(focusFrame('Aktueller Titel').size, historyFrame.size);
    expect(
      Focus.of(
        tester.element(
          find.descendant(of: nextCurrent, matching: find.text('Danach')),
        ),
      ).hasPrimaryFocus,
      isTrue,
    );
    expect(tester.getCenter(nextCurrent).dx, closeTo(480, 0.01));
    void expectVisibleFocus(String title) {
      final label = find.descendant(
        of: find.byKey(ValueKey(title)),
        matching: find.text(title),
      );
      expect(label, findsOneWidget, reason: 'Queue-Titel: $title');
      expect(
        Focus.of(tester.element(label)).hasPrimaryFocus,
        isTrue,
        reason: 'Queue-Fokus: $title',
      );
      final frame = focusFrame(title);
      final viewport = tester.getRect(find.byType(Scrollable));
      expect(frame.left, greaterThanOrEqualTo(viewport.left - 0.01));
      expect(frame.right, lessThanOrEqualTo(viewport.right + 0.01));
    }

    await _press(tester, LogicalKeyboardKey.arrowRight);
    for (var index = 1; index <= 12; index++) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expectVisibleFocus('Queue-Titel $index');
    }
    for (final key in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expectVisibleFocus('Queue-Titel 10');

    for (var index = 0; index < 5; index++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final queueScroll = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(queueScroll.position.pixels, greaterThan(0));
    final focusedIndex = List.generate(10, (index) => index + 1).singleWhere((
      index,
    ) {
      final label = find.text('Queue-Titel $index');
      return label.evaluate().isNotEmpty &&
          Focus.of(tester.element(label)).hasPrimaryFocus;
    });
    expect(focusedIndex, lessThan(10));
    expectVisibleFocus('Queue-Titel $focusedIndex');
    for (final title in [
      for (var index = focusedIndex - 1; index >= 1; index--)
        'Queue-Titel $index',
      'Zum Schluss',
      'Danach',
      'Aktueller Titel',
      'Vorher',
    ]) {
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expectVisibleFocus(title);
    }

    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.getTopLeft(queue).dy, collapsedTop);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'TV transport');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(entry, findsOneWidget);
    expect(Focus.of(tester.element(cover)).hasPrimaryFocus, isTrue);
  });

  testWidgets('TV playlist plus tile cancels and creates from an empty list', (
    tester,
  ) async {
    final session = _TvSession()..coreBridge.playlistCount = 0;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.playlists));
    await tester.pumpAndSettle();
    final plus = find.widgetWithIcon(OutlinedButton, Icons.add);
    expect(
      Focus.of(tester.element(find.byIcon(Icons.add))).hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.select);
    final field = find.widgetWithText(TextField, 'Name');
    final create = find.widgetWithText(OutlinedButton, 'Erstellen');
    final cancel = find.widgetWithText(OutlinedButton, 'Abbrechen');
    expect(tester.widget<OutlinedButton>(create).onPressed, isNull);
    final dialog = find.byType(AlertDialog);
    final dialogColors = tester.element(dialog).mashinColors;
    expect(
      tester.widget<AlertDialog>(dialog).backgroundColor,
      dialogColors.bgSecondary,
    );
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(
      tester.widget<OutlinedButton>(cancel).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(tester.widget<TextField>(field).focusNode!.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.createdPlaylistName, isNull);

    await tester.tap(plus);
    await tester.pumpAndSettle();
    await tester.enterText(field, '  TV-Mix  ');
    await tester.pump();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(
      tester.widget<OutlinedButton>(create).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.select);
    expect(session.coreBridge.createdPlaylistName, 'TV-Mix');
    expect(find.text('TV-Mix'), findsOneWidget);
    expect(
      tester.getTopLeft(plus).dx,
      greaterThan(tester.getTopLeft(find.text('TV-Mix')).dx),
    );
  });

  testWidgets('TV playlist artwork keeps embedded covers out of image URLs', (
    tester,
  ) async {
    final cover = MediaItemImage(
      type: 'thumb',
      path: 'data:image/jpeg;base64,${'A' * 131072}',
      provider: 'builtin',
      remotelyAccessible: false,
    );
    final playlist = Playlist(
      itemId: '44',
      provider: 'library',
      name: 'Mix',
      isEditable: true,
      uri: 'library://playlist/44',
      metadata: MediaItemMetadata(genres: const [], images: [cover]),
    );
    final reads = <ImageRequest>[];
    MediaImage.configureImageLoader((request, _) async {
      reads.add(request);
      return const ImageReadSnapshot();
    });
    addTearDown(() => MediaImage.configureImageLoader(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Row(
          children: [
            for (final size in [256, 512])
              SizedBox.square(
                dimension: 128,
                child: tvCoverBuilder(playlist, size)!(const SizedBox.shrink()),
              ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads.map((request) => request.size), unorderedEquals([256, 512]));
    for (final request in reads) {
      expect(request.image, same(cover));
      expect(request.ownerUri, playlist.uri);
    }
  });

  testWidgets('TV playlist grid keeps distant rows lazy and reachable', (
    tester,
  ) async {
    final session = _TvSession()..coreBridge.playlistCount = 300;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.playlists));
    await tester.pumpAndSettle();
    expect(find.text('Server-Playlist 300'), findsNothing);
    expect(find.byType(TvMediaCard).evaluate().length, lessThan(35));
    expect(
      Focus.of(tester.element(find.text('Server-Playlist 01'))).hasPrimaryFocus,
      isTrue,
    );
    final visible = find.widgetWithText(TvMediaCard, 'Server-Playlist 06');
    final beforeScroll = tester.widget(visible);
    for (var index = 0; index < 12; index++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      if (index == 1) expect(tester.widget(visible), same(beforeScroll));
    }
    final tile = find.text(session.userDataController.playlists[60].name);
    expect(tile.hitTestable(), findsOneWidget);
    expect(Focus.of(tester.element(tile)).hasPrimaryFocus, isTrue);
    expect(find.byType(TvMediaCard).evaluate().length, lessThan(40));
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(Focus.of(tester.element(tile)).hasPrimaryFocus, isTrue);
    for (var index = 0; index < 12; index++) {
      await _press(tester, LogicalKeyboardKey.arrowUp);
    }
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await tester.tap(_navigation(TvDestination.playlists));
    await tester.pumpAndSettle();
    final first = find.text('Server-Playlist 01').hitTestable();
    expect(first, findsOneWidget);
    expect(Focus.of(tester.element(first)).hasPrimaryFocus, isTrue);
    for (var index = 0; index < 6; index++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(first, findsNothing);
    await tester.tap(_navigation(TvDestination.playlists));
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(first)).hasPrimaryFocus, isTrue);
  });

  testWidgets('TV playlists wrap and scroll with directional focus', (
    tester,
  ) async {
    final session = _TvSession()..coreBridge.playlistCount = 17;
    await _launch(tester, const Size(960, 540), session: session);
    final navigation = _navigation(TvDestination.playlists);
    await tester.tap(navigation);
    await tester.pumpAndSettle();

    Finder tile(int number) =>
        find.text('Server-Playlist ${number.toString().padLeft(2, '0')}');
    FocusNode focus(int number) => Focus.of(tester.element(tile(number)));
    expect(
      find.descendant(
        of: find.ancestor(of: tile(1), matching: find.byType(TvMediaCard)),
        matching: find.byType(Text),
      ),
      findsOneWidget,
    );
    expect(tester.getCenter(tile(1)).dy, tester.getCenter(tile(5)).dy);
    expect(
      tester.getCenter(tile(6)).dy,
      greaterThan(tester.getCenter(tile(1)).dy),
    );
    expect(tester.getTopLeft(tile(6)).dx, tester.getTopLeft(tile(1)).dx);

    focus(1).requestFocus();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(focus(2).hasPrimaryFocus, isTrue);
    for (final number in [7, 12, 17]) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(focus(number).hasPrimaryFocus, isTrue);
    }
    expect(tile(17).hitTestable(), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(focus(12).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focus(11).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(
      tester.widget<TextButton>(navigation).focusNode!.hasPrimaryFocus,
      isTrue,
    );
  });

  for (final opensSidebar in [false, true]) {
    testWidgets(
      'TV startup focuses the first loaded shelf: rail=$opensSidebar',
      (tester) async {
        final recommendations = Completer<void>();
        final session = _TvSession()
          ..coreBridge.homeRecommendationLoad = recommendations.future;
        await _launch(tester, const Size(960, 540), session: session);
        final firstTile = find.text('Server-Titel 1');
        final homeButton = tester.widget<TextButton>(
          _navigation(TvDestination.home),
        );
        expect(firstTile, findsNothing);
        expect(homeButton.focusNode!.hasFocus, isFalse);
        if (opensSidebar) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          expect(homeButton.focusNode!.hasPrimaryFocus, isTrue);
        }

        recommendations.complete();
        await tester.pumpAndSettle();
        if (opensSidebar) {
          expect(homeButton.focusNode!.hasPrimaryFocus, isTrue);
          await _press(tester, LogicalKeyboardKey.select);
        }
        expect(Focus.of(tester.element(firstTile)).hasPrimaryFocus, isTrue);
      },
    );
  }

  testWidgets(
    'remote opens all TV destinations and scrolls read-only content',
    (tester) async {
      await _launch(tester, const Size(960, 540));
      final firstTile = find.text('Server-Titel 1');
      expect(Focus.of(tester.element(firstTile)).hasPrimaryFocus, isTrue);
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
        TvDestination.explore: 'Track-Charts weltweit',
        TvDestination.favorites: 'Server-Favorit',
        TvDestination.playlists: 'Deine Playlists',
        TvDestination.search: 'Tracks',
        TvDestination.settings: 'Darstellung',
      };
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      for (final entry in sections.entries) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        final button = tester.widget<TextButton>(_navigation(entry.key));
        expect(
          button.focusNode!.hasFocus,
          isTrue,
          reason: '${entry.key.label}: ${FocusManager.instance.primaryFocus}',
        );
        await _press(tester, LogicalKeyboardKey.select);
        expect(find.text(entry.value), findsOneWidget);
        expect(button.focusNode!.hasFocus, isFalse, reason: entry.key.label);
        expect(
          FocusManager.instance.primaryFocus!.ancestors.map(
            (node) => node.debugLabel,
          ),
          contains('TV ${entry.key.label} content'),
        );
        if (entry.key == TvDestination.favorites) {
          expect(
            find.widgetWithText(MediaListSectionTv, entry.value),
            findsOneWidget,
          );
        }
        if (entry.key == TvDestination.explore) {
          final list = tester.widget<CustomScrollView>(
            find.byKey(const ValueKey('tv-page-scroll')),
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

  testWidgets('TV rail shifts the content without resizing it per frame', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const pageKey = ValueKey('rail-animation-page');
    final rail = find.byKey(const ValueKey('tv-navigation-rail'));
    final page = find.byKey(pageKey);
    var pageBuilds = 0;
    var pageLayouts = 0;
    var railEntryBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: TvShell(
          buildPage: (_) {
            pageBuilds++;
            return _LayoutProbe(
              onLayout: () => pageLayouts++,
              child: TvPage(
                key: pageKey,
                title: 'Testseite',
                sections: [
                  MediaRowSectionTv(
                    title: 'Regal',
                    items: [TvMediaTile(title: 'Kachel', onOpen: () {})],
                  ),
                ],
              ),
            );
          },
          buildNowPlaying: (_, _) {
            railEntryBuilds++;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final initialPageBuilds = pageBuilds;
    final initialPageLayouts = pageLayouts;
    expect(initialPageLayouts, greaterThan(0));
    final collapsed = tester.getSize(rail).width;
    final pageStart = tester.getTopLeft(page).dx;
    final pageWidth = tester.getSize(page).width;

    double measureFrame() {
      final width = tester.getSize(rail).width;
      final displacement = width - collapsed;
      expect(
        tester.getTopLeft(page).dx,
        closeTo(pageStart + displacement, 0.01),
      );
      expect(tester.getSize(page).width, pageWidth);
      expect(pageBuilds, initialPageBuilds);
      expect(pageLayouts, initialPageLayouts);
      return width;
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    final openingEntryBuilds = railEntryBuilds;
    expect(measureFrame(), collapsed);
    await tester.pump(const Duration(milliseconds: 50));
    final firstStep = measureFrame();
    expect(firstStep, inExclusiveRange(collapsed, collapsed + 27.5));
    await tester.pump(const Duration(milliseconds: 70));
    expect(measureFrame(), inExclusiveRange(firstStep, 184));
    await tester.pump(const Duration(milliseconds: 120));
    expect(measureFrame(), 184);
    expect(railEntryBuilds, openingEntryBuilds);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final closingEntryBuilds = railEntryBuilds;
    await tester.pump(const Duration(milliseconds: 120));
    expect(measureFrame(), inExclusiveRange(collapsed, 184));
    await tester.pump(const Duration(milliseconds: 120));
    expect(measureFrame(), collapsed);
    expect(railEntryBuilds, closingEntryBuilds);
  });

  testWidgets('TV destinations reuse pages until the parent changes', (
    tester,
  ) async {
    final builds = <TvDestination>[];
    Widget host(String version) => MaterialApp(
      theme: AppTheme.dark(),
      home: TvShell(
        buildPage: (destination) {
          builds.add(destination);
          return TvPage(
            title: '$version ${destination.label}',
            sections: const [],
            isContentReadOnly: true,
          );
        },
      ),
    );
    await tester.pumpWidget(host('First'));
    await tester.pumpAndSettle();
    for (final destination in [TvDestination.explore, TvDestination.home]) {
      await tester.tap(_navigation(destination));
      await tester.pumpAndSettle();
      expect(find.text('First ${destination.label}'), findsOneWidget);
    }
    expect(builds, [TvDestination.home, TvDestination.explore]);
    await tester.pumpWidget(host('Updated'));
    await tester.pumpAndSettle();
    expect(find.text('Updated Home'), findsOneWidget);
  });

  testWidgets('TV rail repeats stay in order and right restores page focus', (
    tester,
  ) async {
    await _launch(tester, const Size(960, 540));
    FocusNode railFocus(TvDestination destination) =>
        tester.widget<TextButton>(_navigation(destination)).focusNode!;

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
    expect(find.text('Darstellung'), findsNothing);
    expect(FocusManager.instance.primaryFocus, same(homeTile));

    await _press(tester, LogicalKeyboardKey.arrowLeft);
    for (final _ in TvDestination.values.skip(1)) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    await _press(tester, LogicalKeyboardKey.enter);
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
    expect(find.text('Darstellung'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(settingsControl));
  });

  testWidgets(
    'home slides scroll horizontally and play a server track selected by remote',
    (tester) async {
      final session = _TvSession();
      await _launch(tester, const Size(960, 540), session: session);
      final list = find.widgetWithText(
        MediaSlideSectionTv,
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
      final providerIcon = find.descendant(
        of: find.widgetWithText(TvMediaCard, 'Server-Titel 1'),
        matching: find.byType(MediaItemProviderIcon),
      );
      final provider = tester.widget<MediaItemProviderIcon>(providerIcon);
      expect(provider.item.name, 'Server-Titel 1');
      expect(provider.canChangeProvider, isFalse);
      final slideCard = find.widgetWithText(TvMediaCard, 'Server-Titel 1');
      final cover = find
          .descendant(of: slideCard, matching: find.byType(ClipRRect))
          .first;
      expect(
        tester.getTopLeft(providerIcon) - tester.getTopLeft(cover),
        const Offset(6, 6),
      );
      expect(tester.getSize(slideCard).width, 320);
      final second = find.text('Server-Titel 2');
      expect(
        tester.getTopLeft(second).dx,
        greaterThan(tester.getTopLeft(first).dx),
      );
      expect(tester.getTopLeft(second).dy, tester.getTopLeft(first).dy);
      for (var step = 0; step < 19; step++) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(last.hitTestable(), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.select);
      final trackNames = List.generate(
        20,
        (index) => 'Server-Titel ${index + 1}',
      );
      expect(session.coreBridge.played.map((item) => item.name), [
        trackNames.last,
      ]);
      session.coreBridge.played.clear();
      for (var step = 0; step < 19; step++) {
        await _press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(first.hitTestable(), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.select);
      expect(session.coreBridge.played.map((item) => item.name), trackNames);
    },
  );

  testWidgets('TV Explore orders shelves and matches mobile row details', (
    tester,
  ) async {
    final originalSourceResolver = MediaItemImage.cachedImageSource;
    addTearDown(
      () => MediaItemImage.cachedImageSource = originalSourceResolver,
    );
    const moodImageSource =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jCuoAAAAASUVORK5CYII=';
    MediaItemImage.cachedImageSource = (request) =>
        request.image.provider == 'lastfm_recommendations_enhanced--test' &&
            request.image.path == 'mood.png'
        ? moodImageSource
        : originalSourceResolver?.call(request);
    final session = _TvSession();
    session.coreBridge.hasExploreExamples = true;
    session.coreBridge.hasFeaturedArtwork = true;
    await _launch(tester, const Size(960, 540), session: session);
    await tester.tap(_navigation(TvDestination.explore));
    await tester.pumpAndSettle();

    Finder moodCover(String title) => find.descendant(
      of: find.widgetWithText(TvMediaCard, title),
      matching: find.byType(MediaImage),
    );

    expect(find.text('Musik für deine Stimmung'), findsNothing);
    final explorePage = tester.widget<TvPage>(find.byType(TvPage));
    expect(
      explorePage.openingShelf?.section,
      isA<MediaSlideSectionTv>().having(
        (section) => section.title,
        'title',
        'Track-Charts weltweit',
      ),
    );
    expect(
      explorePage.sections.map(
        (section) => switch (section) {
          MediaRowSectionTv(:final title) ||
          MediaSlideSectionTv(:final title) ||
          MediaListSectionTv(:final title) => title,
          _ => null,
        },
      ),
      containsAllInOrder([
        'Künstler-Charts weltweit',
        'Das hören andere',
        'Was jetzt passt',
        'Track-Charts Deutschland',
        'Musik für deine Stimmung',
        'Alben in Deutschland beliebter Künstler:innen',
      ]),
    );
    await _revealTvSection(tester, find.text('Das hören andere'));
    expect(find.text('Radio-Mix'), findsOneWidget);
    final seasonalPlaylists = find.widgetWithText(
      MediaRowSectionTv,
      'Was jetzt passt',
    );
    await _revealTvSection(tester, seasonalPlaylists);
    expect(
      find.descendant(of: seasonalPlaylists, matching: find.text('Wintermix')),
      findsOneWidget,
    );
    final germanCharts = find.widgetWithText(
      MediaSlideSectionTv,
      'Track-Charts Deutschland',
    );
    await _revealTvSection(tester, germanCharts);
    expect(
      find.descendant(of: germanCharts, matching: find.text('DE-Interpret')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: germanCharts, matching: find.text('Testalbum')),
      findsNothing,
    );
    await _revealTvSection(tester, find.text('Musik für deine Stimmung'));
    expect(moodCover('Ruhe'), findsOneWidget);
    expect(
      tester.widget<MediaImage>(moodCover('Ruhe')).source,
      moodImageSource,
    );
    expect(find.widgetWithText(TvMediaCard, 'Andere Stimmung'), findsOneWidget);
    expect(moodCover('Andere Stimmung'), findsNothing);
    expect(find.text('Mood owner'), findsNothing);
    expect(find.text('Schreibgeschützt'), findsNothing);
    expect(find.text('Artist'), findsNothing);
    expect(find.text('Synthpop'), findsNothing);
    await _revealTvSection(
      tester,
      find.text('Alben in Deutschland beliebter Künstler:innen'),
    );
    expect(find.text('Album-Interpret'), findsOneWidget);
    expect(find.text('2024'), findsOneWidget);
  });

  testWidgets('TV search queries Music Assistant at Full HD', (tester) async {
    final session = _TvSession();
    await _launch(tester, const Size(1920, 1080), session: session);
    await tester.tap(_navigation(TvDestination.search));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final fieldFocus = tester.widget<TextField>(field).focusNode!;
    final firstResult = find.text('Ergebnis: mira');
    expect(fieldFocus.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(
      tester
          .widget<TextButton>(_navigation(TvDestination.search))
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(fieldFocus.hasPrimaryFocus, isTrue);
    await tester.enterText(field, 'mira');
    await tester.pump(const Duration(seconds: 1));
    expect(session.coreBridge.searches, isEmpty);
    expect(firstResult, findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(firstResult)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(fieldFocus.hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(Focus.of(tester.element(firstResult)).hasPrimaryFocus, isTrue);
    await tester.enterText(field, 'Gegenlicht');
    await tester.pump(const Duration(seconds: 1));
    expect(session.coreBridge.searches, everyElement('mira'));
    expect(firstResult, findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(MediaListSectionTv, 'Ergebnis: Gegenlicht'),
      findsOneWidget,
    );
    final secondResult = find.text('Ergebnis: Gegenlicht');
    expect(Focus.of(tester.element(secondResult)).hasPrimaryFocus, isTrue);
    expect(find.text('Ergebnis: mira'), findsNothing);
    expect(session.coreBridge.searches, containsAll(['mira', 'Gegenlicht']));
    expect(tester.takeException(), isNull);
  });

  testWidgets('TV opening shelves show the selected artist behind the row', (
    tester,
  ) async {
    final originalSourceResolver = MediaItemImage.cachedImageSource;
    addTearDown(
      () => MediaItemImage.cachedImageSource = originalSourceResolver,
    );
    final backdropSizes = <int>[];
    MediaItemImage.cachedImageSource = (request) {
      if (request.image.type == 'fanart') backdropSizes.add(request.size);
      return request.image.path;
    };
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
      expect(
        find.ancestor(of: first, matching: find.byType(MediaSlideSectionTv)),
        findsOneWidget,
      );
      final card = find.widgetWithText(TvMediaCard, '$prefix 1');
      final artist = find.descendant(of: card, matching: find.text('first'));
      final album = find.descendant(of: card, matching: find.text('Testalbum'));
      expect(
        tester.getTopLeft(artist).dy,
        greaterThan(tester.getTopLeft(first).dy),
      );
      expect(album, findsNothing);
      expect(tester.getTopLeft(second).dy, tester.getTopLeft(first).dy);
      expect(Focus.of(tester.element(first)).hasPrimaryFocus, isTrue);
      expect(backdrop('first'), findsOneWidget);
      final imageBounds = tester.getRect(backdrop('first'));
      final shelfCenter =
          (tester.getCenter(first).dy + tester.getCenter(second).dy) / 2;
      expect(shelfCenter, closeTo(270, 45));
      expect(imageBounds.top, 0);
      expect(imageBounds.right, 960);
      final viewport = tester.getRect(
        find.byKey(const ValueKey('tv-page-scroll')),
      );
      expect(viewport.bottomRight, const Offset(960, 540));
      expect(imageBounds.bottom, greaterThan(tester.getBottomLeft(first).dy));
      expect(imageBounds.width, closeTo(viewport.width * 0.92, 0.1));
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(Focus.of(tester.element(second)).hasPrimaryFocus, isTrue);
      expect(backdrop('first'), findsNothing);
      expect(backdrop('second'), findsOneWidget);
    }

    await checkOpeningShelf('Server-Titel');
    final openingShelf = find.widgetWithText(
      MediaSlideSectionTv,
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
    expect(backdropSizes, [0, 0, 0, 0]);
    expect(session.coreBridge.played, isEmpty);
  });

  test('TV shelf playback preserves order without building unseen tiles', () {
    final tracks = List.generate(
      20,
      (index) => Track(
        itemId: '$index',
        provider: 'library',
        name: 'Track $index',
        duration: 120,
        artists: const [],
      ),
    );
    final built = <String>[];
    List<Track>? played;
    final tiles = TvShelfTiles(tracks, (item) {
      built.add(item.itemId);
      return TvMediaTile(
        title: item.name,
        mediaItem: item,
        onPlayTracks: (items) => played = items,
      );
    });
    expect(tiles.length, 20);
    expect(built, isEmpty);
    expect(tiles[2], same(tiles[2]));
    openTvTrackContainer(tiles, 2)!();
    expect(played, tracks.skip(2));
    expect(built, ['2']);
  });

  testWidgets(
    'virtual TV shelves stay bounded during rapid remote navigation',
    (tester) async {
      final prepared = <int>{};
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 540);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: TvPage(
              title: 'Regale',
              preloadShelves: true,
              sections: [
                for (var index = 0; index < 24; index++)
                  MediaRowSectionTv(
                    key: ValueKey(index),
                    title: 'Regal $index',
                    items: TvShelfTiles(
                      [
                        for (
                          var column = 0;
                          column < (index == 0 ? 14 : 1);
                          column++
                        )
                          Track(
                            itemId: '$index-$column',
                            provider: 'library',
                            name: column == 0
                                ? 'Kachel $index'
                                : 'Spalte $column',
                            duration: 120,
                            artists: const [],
                          ),
                      ],
                      (item) {
                        prepared.add(index);
                        return TvMediaTile(title: item.name, onOpen: () {});
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MediaRowSectionTv).evaluate().length, lessThan(8));
      expect(prepared, isNot(contains(23)));
      expect(
        prepared.any(
          (index) => tester.getTopLeft(find.text('Kachel $index')).dy >= 540,
        ),
        isTrue,
      );
      Focus.of(tester.element(find.text('Kachel 0'))).requestFocus();
      await tester.pumpAndSettle();
      double firstShelfOffset() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey(0)),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      for (var column = 0; column < 8; column++) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(
        Focus.of(tester.element(find.text('Spalte 8'))).hasPrimaryFocus,
        isTrue,
      );
      expect(firstShelfOffset(), greaterThan(0));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      for (var repeat = 0; repeat < 10; repeat++) {
        await tester.pump(const Duration(milliseconds: 32));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      final focusedIndex = List.generate(24, (index) => index).singleWhere((
        index,
      ) {
        final elements = find.text('Kachel $index').evaluate();
        return elements.isNotEmpty && Focus.of(elements.single).hasPrimaryFocus;
      });
      expect(focusedIndex, greaterThan(4));
      expect(find.text('Kachel 0'), findsNothing);
      expect(find.byType(MediaRowSectionTv).evaluate().length, lessThan(8));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      final restored = find.text('Kachel $focusedIndex').hitTestable();
      expect(restored, findsOneWidget);
      expect(Focus.of(tester.element(restored)).hasPrimaryFocus, isTrue);
      for (var index = 0; index < focusedIndex; index++) {
        await _press(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(
        Focus.of(tester.element(find.text('Spalte 8'))).hasPrimaryFocus,
        isTrue,
      );
      expect(firstShelfOffset(), greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('TV home reaches a distant shelf across empty sections', (
    tester,
  ) async {
    final session = _TvSession();
    await _launch(tester, const Size(960, 540), session: session);
    final recent = find.text('Zuletzt gehörter Titel');
    expect(recent, findsNothing);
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
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.select);
    final resetTile = find.text('Server-Titel 1').hitTestable();
    expect(resetTile, findsOneWidget);
    expect(Focus.of(tester.element(resetTile)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    final firstTile = find.text('Server-Titel 1').hitTestable();
    expect(firstTile, findsOneWidget);
    expect(Focus.of(tester.element(firstTile)).hasPrimaryFocus, isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(Focus.of(tester.element(firstTile)).hasPrimaryFocus, isFalse);
    await tester.tap(_navigation(TvDestination.search));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.tap(_navigation(TvDestination.home));
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(firstTile)).hasPrimaryFocus, isTrue);
  });
}

Future<void> _revealTvSection(
  WidgetTester tester,
  Finder target, {
  double delta = 180,
}) async {
  final viewport = find
      .descendant(
        of: find.byKey(const ValueKey('tv-page-scroll')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;
  await tester.scrollUntilVisible(target, delta, scrollable: viewport);
  await tester.pumpAndSettle();
}

class _LayoutProbe extends SingleChildRenderObjectWidget {
  const _LayoutProbe({required this.onLayout, required super.child});

  final VoidCallback onLayout;

  @override
  _RenderLayoutProbe createRenderObject(BuildContext context) =>
      _RenderLayoutProbe(onLayout);
}

class _RenderLayoutProbe extends RenderProxyBox {
  _RenderLayoutProbe(this.onLayout);

  final VoidCallback onLayout;

  @override
  void performLayout() {
    onLayout();
    super.performLayout();
  }
}
