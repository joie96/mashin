import 'dart:async';
import 'dart:collection' show ListBase;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_userdata.dart';
import 'package:mashin/features/favorites/favorites_controller.dart';
import 'package:mashin/features/favorites/favorites_screen_mobile.dart';
import 'package:mashin/features/playlist/playlists_controller.dart';
import 'package:mashin/features/playlist/playlists_page_mobile.dart';
import 'package:mashin/features/shared/selection/selection_controller.dart';
import 'package:mashin/features/shared/widgets/media_artwork.dart';
import 'package:mashin/features/shared/widgets/media_image.dart';

class _PlaylistBridge extends Fake implements MashinCoreBridgeApi {
  Map<String, dynamic> snapshot = {};
  int snapshotReads = 0;
  Completer<Map<String, dynamic>>? pendingSnapshot;

  @override
  Future<Map<String, dynamic>> getUserData() async {
    snapshotReads++;
    return pendingSnapshot?.future ?? snapshot;
  }

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();
}

class _PlaylistUserData extends UserData {
  _PlaylistUserData(MashinCoreBridgeApi bridge) : super(coreBridge: bridge);

  List<Playlist> currentPlaylists = const [];
  List<Track> currentTracks = const [];
  Future<void> Function()? readSnapshot;
  final _inventory = ValueNotifier<List<Playlist>>(const []);
  final requestedPlaylists = <String>{};

  @override
  void dispose() {
    _inventory.dispose();
    super.dispose();
  }

  @override
  Listenable get playlistsChanges => _inventory;

  @override
  List<Playlist> get playlists => currentPlaylists;

  @override
  bool get isLoadingPlaylists => false;

  @override
  List<Track> tracksForPlaylist(String playlistId) {
    requestedPlaylists.add(playlistId);
    return currentPlaylists.any((playlist) => playlist.itemId == playlistId)
        ? currentTracks
        : const [];
  }

  @override
  Future<void> refreshLibrarySnapshot() =>
      readSnapshot?.call() ?? Future<void>.value();

  void publish() {
    _inventory.value = currentPlaylists;
    notifyListeners();
  }
}

class _CountingTracks extends ListBase<Track> {
  _CountingTracks(this.items);

  final List<Track> items;
  int reads = 0;

  @override
  int get length => items.length;

  @override
  set length(int value) => throw UnsupportedError('Read-only tracks');

  @override
  Track operator [](int index) {
    reads++;
    return items[index];
  }

  @override
  void operator []=(int index, Track value) =>
      throw UnsupportedError('Read-only tracks');
}

void main() {
  testWidgets('favorites retain the track page across vertical scrolling', (
    tester,
  ) async {
    final bridge = _PlaylistBridge()
      ..snapshot = {
        'has_loaded_favorites': true,
        'favorites': {
          for (final section in ['tracks', 'albums', 'playlists', 'artists'])
            section: [
              for (var index = 0; index < 6; index++)
                {
                  'item_id': '$section-$index',
                  'provider': 'library',
                  'name': '$section $index',
                },
            ],
        },
      };
    final data = UserData(coreBridge: bridge);
    final events = MashinCoreBridgeEvents(coreBridge: bridge);
    addTearDown(data.dispose);
    addTearDown(events.dispose);
    await data.ensureLibrarySnapshot();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 410,
            height: 520,
            child: FavoritesScreenMobile(
              coreBridge: bridge,
              coreEvents: events,
              userDataController: data,
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CustomScrollView), findsOneWidget);
    expect(find.text('tracks 0').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(find.text('tracks 3').hitTestable(), findsOneWidget);
    final page = find.byType(CustomScrollView);
    await tester.fling(page, const Offset(0, -400), 2200);
    await tester.pumpAndSettle();
    expect(find.text('artists 0').hitTestable(), findsOneWidget);
    await tester.fling(page, const Offset(0, 400), 2200);
    await tester.pumpAndSettle();
    expect(find.text('tracks 3').hitTestable(), findsOneWidget);
    expect(bridge.snapshotReads, 1);
  });

  // Opening a library page must not restart the session's full snapshot read.
  test(
    'a warm favorites page skips the skeleton and redundant reload',
    () async {
      final bridge = _PlaylistBridge()
        ..snapshot = {
          'has_loaded_favorites': true,
          'favorites': {
            'tracks': [
              {'item_id': 'song', 'provider': 'library', 'name': 'Song'},
            ],
          },
        };
      final data = UserData(coreBridge: bridge);
      addTearDown(data.dispose);
      await data.refreshLibrarySnapshot();
      final controller = FavoritesController(
        coreBridge: bridge,
        userDataController: data,
      );
      addTearDown(controller.dispose);
      var changes = 0;
      controller.addListener(() => changes++);
      expect(controller.tracks.single.itemId, 'song');
      expect(controller.isLoading, isFalse);
      await controller.load();
      expect(changes, 0);
      expect(bridge.snapshotReads, 1);
      bridge.snapshot = {'has_loaded_favorites': true};
      await data.refreshLibrarySnapshot();
      expect(controller.tracks, isEmpty);
      expect(changes, 1);
    },
  );

  test(
    'playlists and favorites reuse the in-flight and completed snapshot',
    () async {
      final pending = Completer<Map<String, dynamic>>();
      final bridge = _PlaylistBridge()..pendingSnapshot = pending;
      final data = UserData(coreBridge: bridge);
      final playlists = PlaylistsController(
        coreBridge: bridge,
        userDataController: data,
      );
      final favorites = FavoritesController(
        coreBridge: bridge,
        userDataController: data,
      );
      addTearDown(data.dispose);
      addTearDown(playlists.dispose);
      addTearDown(favorites.dispose);

      final startup = data.refreshLibrarySnapshot();
      await Future<void>.delayed(Duration.zero);
      expect(bridge.snapshotReads, 1);
      final loading = playlists.load();
      pending.complete({
        'revision': 1,
        'playlists': [
          {'item_id': 'one', 'name': 'One'},
        ],
      });
      await startup;
      await loading;
      await favorites.load();
      expect(playlists.playlists.single.name, 'One');
      expect(bridge.snapshotReads, 1);

      bridge.pendingSnapshot = null;
      bridge.snapshot = {'revision': 2};
      await data.refreshLibrarySnapshot();
      expect(bridge.snapshotReads, 2);
      expect(playlists.playlists, isEmpty);
      expect(playlists.isLoading, isFalse);
    },
  );

  test('opening a page retries a failed library refresh', () async {
    final bridge = _PlaylistBridge();
    final data = UserData(coreBridge: bridge);
    final playlists = PlaylistsController(
      coreBridge: bridge,
      userDataController: data,
    );
    addTearDown(data.dispose);
    addTearDown(playlists.dispose);
    await data.refreshLibrarySnapshot();
    final pending = Completer<Map<String, dynamic>>();
    bridge.pendingSnapshot = pending;
    final refresh = data.refreshLibrarySnapshot();
    await Future<void>.delayed(Duration.zero);
    pending.completeError(StateError('offline'));
    await expectLater(refresh, throwsStateError);

    bridge.pendingSnapshot = null;
    bridge.snapshot = {
      'playlists': [
        {'item_id': 'one', 'name': 'One'},
      ],
    };
    await playlists.load();
    expect(bridge.snapshotReads, 3);
    expect(playlists.playlists.single.name, 'One');
  });

  test(
    'library status updates only the failed page and clears on recovery',
    () async {
      final bridge = _PlaylistBridge();
      final data = UserData(coreBridge: bridge);
      final playlists = PlaylistsController(
        coreBridge: bridge,
        userDataController: data,
      );
      final favorites = FavoritesController(
        coreBridge: bridge,
        userDataController: data,
      );
      addTearDown(data.dispose);
      addTearDown(playlists.dispose);
      addTearDown(favorites.dispose);
      await playlists.load();
      await favorites.load();
      var changes = 0;
      playlists.addListener(() => changes++);
      bridge.snapshot = {'has_playlists_load_error': true};
      await data.refreshLibrarySnapshot();
      expect(playlists.hasPageLoadError, isTrue);
      expect(favorites.hasPageLoadError, isFalse);
      bridge.snapshot = {'has_favorites_load_error': true};
      await data.refreshLibrarySnapshot();
      expect(playlists.hasPageLoadError, isFalse);
      expect(favorites.hasPageLoadError, isTrue);
      expect(changes, 2);
    },
  );

  final playlist = Playlist.fromJson({
    'item_id': 'playlist',
    'provider': 'library',
    'name': 'Playlist',
  });
  const track = Track(
    itemId: 'track',
    provider: 'library',
    name: 'Track',
    duration: 120,
    artists: [],
  );

  test(
    'cached playlists are visible before snapshot completion and survive failure',
    () async {
      final bridge = _PlaylistBridge();
      final completion = Completer<void>();
      final userData = _PlaylistUserData(bridge)
        ..currentPlaylists = [playlist]
        ..currentTracks = [track]
        ..readSnapshot = () => completion.future;
      final controller = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(userData.dispose);
      addTearDown(controller.dispose);
      expect(controller.playlists, same(userData.currentPlaylists));
      final loading = controller.load();
      expect(controller.playlists, same(userData.currentPlaylists));
      expect(controller.isLoading, isTrue);
      expect(controller.summaryFor(playlist), (
        trackCount: 1,
        totalSeconds: 120,
      ));
      completion.completeError(StateError('offline'));
      await loading;
      expect(controller.playlists, same(userData.currentPlaylists));
      expect(controller.hasLoadError, isFalse);
      expect(controller.isLoading, isFalse);
    },
  );

  test(
    'cache publications appear while the initial snapshot is pending',
    () async {
      final bridge = _PlaylistBridge();
      final completion = Completer<void>();
      final userData = _PlaylistUserData(bridge)
        ..readSnapshot = () => completion.future;
      final controller = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(userData.dispose);
      addTearDown(controller.dispose);
      final loading = controller.load();
      expect(controller.playlists, isEmpty);
      expect(controller.isLoading, isTrue);
      var notifications = 0;
      controller.addListener(() => notifications++);
      userData.currentPlaylists = [playlist];
      userData.currentTracks = [track];
      userData.publish();
      expect(notifications, 1);
      expect(controller.playlists, same(userData.currentPlaylists));
      expect(controller.summaryFor(playlist), (
        trackCount: 1,
        totalSeconds: 120,
      ));
      completion.completeError(StateError('offline'));
      await loading;
      expect(controller.playlists, isNotEmpty);
      expect(controller.hasLoadError, isFalse);
    },
  );

  test(
    'late cache recovers a failed snapshot and online replacement remains live',
    () async {
      final bridge = _PlaylistBridge();
      final userData = _PlaylistUserData(bridge)
        ..readSnapshot = () => Future<void>.error(StateError('offline'));
      final controller = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(userData.dispose);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.playlists, isEmpty);
      expect(controller.hasLoadError, isTrue);
      expect(controller.isLoading, isFalse);
      var notifications = 0;
      controller.addListener(() => notifications++);
      userData.currentPlaylists = [playlist];
      userData.currentTracks = [track];
      userData.publish();
      expect(notifications, 1);
      expect(controller.playlists, isNotEmpty);
      expect(controller.hasLoadError, isFalse);
      final online = Playlist.fromJson({
        'item_id': 'online',
        'provider': 'library',
        'name': 'Online',
      });
      userData.currentPlaylists = [online];
      userData.currentTracks = [track, track];
      userData.publish();
      expect(notifications, 2);
      expect(controller.playlists, [online]);
      expect(controller.summaryFor(online), (trackCount: 2, totalSeconds: 240));
      expect(controller.summaryFor(playlist), (trackCount: 0, totalSeconds: 0));
      userData.currentPlaylists = [];
      userData.currentTracks = [];
      userData.publish();
      expect(controller.playlists, isEmpty);
      expect(controller.hasLoadError, isFalse);
    },
  );

  test(
    'completed empty snapshot is distinct from pending and failed reads',
    () async {
      final bridge = _PlaylistBridge();
      final userData = _PlaylistUserData(bridge);
      final controller = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(userData.dispose);
      addTearDown(controller.dispose);
      expect(controller.playlists, isEmpty);
      expect(controller.isLoading, isTrue);
      await controller.load();
      expect(controller.playlists, isEmpty);
      expect(controller.isLoading, isFalse);
      expect(controller.hasLoadError, isFalse);
    },
  );

  testWidgets('mobile playlists show late cache before snapshot completion', (
    tester,
  ) async {
    final bridge = _PlaylistBridge();
    final completion = Completer<void>();
    final userData = _PlaylistUserData(bridge)
      ..readSnapshot = () => completion.future;
    final events = MashinCoreBridgeEvents(coreBridge: bridge);
    addTearDown(userData.dispose);
    addTearDown(events.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: PlaylistsPageMobile(
            coreBridge: bridge,
            coreEvents: events,
            userDataController: userData,
            onOpenPlaylist: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Keine Wiedergabelisten vorhanden.'), findsNothing);
    expect(find.text('Playlist'), findsNothing);
    userData.currentPlaylists = [playlist];
    userData.currentTracks = [track];
    userData.publish();
    await tester.pump();
    expect(completion.isCompleted, isFalse);
    expect(find.text('Playlist'), findsOneWidget);
    expect(find.text('1 Titel • 2m'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final position = tester.getCenter(find.byType(CircularProgressIndicator));
    expect(position.dy, tester.getCenter(find.text('Playlists')).dy);
    expect(position.dx, lessThan(tester.getCenter(find.byIcon(Icons.add_outlined)).dx));
    completion.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Playlist'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.getCenter(find.byIcon(Icons.cloud_off_outlined)), position);
    expect(
      find.text('Wiedergabelisten konnten nicht geladen werden.'),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a track update rebuilds only its playlist subtitle', (
    tester,
  ) async {
    final bridge = _PlaylistBridge();
    final data = UserData(coreBridge: bridge);
    final events = MashinCoreBridgeEvents(coreBridge: bridge);
    addTearDown(data.dispose);
    addTearDown(events.dispose);

    Future<void> publish(int duration) {
      bridge.snapshot = {
        'playlists': [
          for (final name in ['Alpha', 'Beta'])
            {
              'item_id': name,
              'name': name,
              'provider': 'library',
              'items': [
                {
                  'item_id': 'song',
                  'provider': 'library',
                  'name': 'Song',
                  'duration': name == 'Alpha' ? duration : 60,
                },
              ],
            },
        ],
      };
      return data.refreshLibrarySnapshot();
    }

    await publish(120);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: PlaylistsPageMobile(
            coreBridge: bridge,
            coreEvents: events,
            userDataController: data,
            onOpenPlaylist: (_) {},
          ),
        ),
      ),
    );
    final title = tester.widget<Text>(find.text('Alpha'));
    final otherSummary = tester.widget<Text>(find.text('1 Titel • 1m'));
    await tester.pumpAndSettle();
    expect(bridge.snapshotReads, 1);
    expect(find.text('1 Titel • 2m'), findsOneWidget);
    await publish(180);
    await tester.pumpAndSettle();
    expect(find.text('1 Titel • 3m'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Alpha')), same(title));
    expect(tester.widget<Text>(find.text('1 Titel • 1m')), same(otherSummary));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  // Large collections exercise the real overview, including its fixed-height rows.
  Future<_PlaylistUserData> mountLargeOverview(
    WidgetTester tester, {
    required ThemeData theme,
    required ValueChanged<Playlist> onOpen,
    String Function(int index)? proxyIdFor,
    String coverPath = '',
  }) async {
    final bridge = _PlaylistBridge();
    final data = _PlaylistUserData(bridge)
      ..currentPlaylists = List.generate(
        1000,
        (index) => Playlist(
          itemId: '$index',
          provider: 'library',
          name: 'Mix $index',
          isEditable: true,
          metadata: proxyIdFor == null
              ? null
              : MediaItemMetadata(
                  genres: const [],
                  images: [
                    MediaItemImage(
                      type: 'thumb',
                      path: coverPath,
                      provider: 'builtin',
                      remotelyAccessible: false,
                      proxyId: proxyIdFor(index),
                    ),
                  ],
                ),
        ),
      )
      ..currentTracks = [track];
    final events = MashinCoreBridgeEvents(coreBridge: bridge);
    addTearDown(data.dispose);
    addTearDown(events.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: PlaylistsPageMobile(
            coreBridge: bridge,
            coreEvents: events,
            userDataController: data,
            onOpenPlaylist: onOpen,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return data;
  }

  testWidgets(
    'mobile playlist selection updates only changed rows and exits on deselect all',
    (tester) async {
      final selection = SelectionController.instance;
      addTearDown(selection.onClose);
      Playlist? opened;
      final data = await mountLargeOverview(
        tester,
        theme: AppTheme.light(),
        onOpen: (playlist) => opened = playlist,
      );
      await tester.longPress(find.text('Mix 0'));
      await tester.pumpAndSettle();
      expect(selection.selectedCount, 1);
      data.requestedPlaylists.clear();
      await tester.tap(find.text('Mix 1'));
      await tester.pumpAndSettle();
      expect(selection.selectedCount, 2);
      expect(data.requestedPlaylists.difference({'1'}), isEmpty);
      expect(opened, isNull);
      selection.onToggleAll();
      await tester.pumpAndSettle();
      expect(selection.selectedCount, 1000);
      expect(selection.allSelected, isTrue);
      selection.onToggleAll();
      await tester.pumpAndSettle();
      expect(selection.isVisible, isFalse);
      await tester.tap(find.text('Mix 0'));
      expect(opened, same(data.currentPlaylists.first));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'mobile overview reads only nearby summaries during long scrolls',
    (tester) async {
      Playlist? opened;
      final data = await mountLargeOverview(
        tester,
        theme: AppTheme.dark(),
        onOpen: (playlist) => opened = playlist,
      );
      expect(data.requestedPlaylists, contains('0'));
      expect(data.requestedPlaylists.length, lessThan(20));
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(data.requestedPlaylists, contains('999'));
      expect(data.requestedPlaylists.length, lessThan(40));
      await tester.tap(find.text('Mix 999'));
      expect(opened, same(data.currentPlaylists.last));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'successive playlist swipes keep momentum over embedded covers and menus',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final path = 'data:image/jpeg;base64,${'A' * 131072}';
      final reads = <MediaItemImage>[];
      MediaImage.configureImageLoader((request, _) async {
        reads.add(request.image);
        return const ImageReadSnapshot();
      });
      addTearDown(() => MediaImage.configureImageLoader(null));
      await mountLargeOverview(
        tester,
        theme: AppTheme.light(),
        coverPath: path,
        proxyIdFor: (index) => index.toRadixString(16).padLeft(64, '0'),
        onOpen: (_) => fail('A swipe must not open a playlist'),
      );
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(5000);
      await tester.pumpAndSettle();
      reads.clear();
      final cover = tester.getCenter(
        find.byType(MediaArtwork).hitTestable().at(5),
      );
      final menu = tester.getCenter(
        find.byIcon(Icons.more_vert_outlined).hitTestable().at(5),
      );
      for (final (start, delta) in [
        (cover, -24.0),
        (menu, -24.0),
        (cover, 24.0),
        (menu, 24.0),
      ]) {
        final gesture = await tester.startGesture(start);
        for (final ms in [12, 24, 36]) {
          await tester.pump(const Duration(milliseconds: 12));
          await gesture.moveBy(
            Offset(0, delta),
            timeStamp: Duration(milliseconds: ms),
          );
        }
        await tester.pump(const Duration(milliseconds: 6));
        final atRelease = position.pixels;
        await gesture.up(timeStamp: const Duration(milliseconds: 42));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 64));
        expect((atRelease - position.pixels) * delta.sign, greaterThan(60));
        expect(position.isScrollingNotifier.value, isTrue);
        expect(find.text('Umbenennen'), findsNothing);
        expect(SelectionController.instance.isVisible, isFalse);
      }
      await tester.pumpAndSettle();
      expect(position.isScrollingNotifier.value, isFalse);
      expect(reads, isNotEmpty);
      expect(reads.every((image) => identical(image.path, path)), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a fast fling loads the final playlist covers and preserves taps',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String proxyId(int index) => index.toRadixString(16).padLeft(64, '0');
      final reads = <String>{};
      MediaImage.configureImageLoader((request, _) async {
        reads.add(request.image.proxyId!);
        return const ImageReadSnapshot();
      });
      addTearDown(() => MediaImage.configureImageLoader(null));
      Playlist? opened;
      final data = await mountLargeOverview(
        tester,
        theme: AppTheme.light(),
        onOpen: (playlist) => opened = playlist,
        proxyIdFor: proxyId,
      );
      expect(reads, contains(proxyId(0)));
      final viewport = find.byType(CustomScrollView);
      await tester.fling(viewport, const Offset(0, -420), 6500);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      final titles = find
          .byWidgetPredicate(
            (widget) =>
                widget is Text && widget.data?.startsWith('Mix ') == true,
          )
          .hitTestable();
      final visible = tester
          .widgetList<Text>(titles)
          .map((title) => int.parse(title.data!.substring(4)))
          .toList();
      expect(visible.first, greaterThan(20));
      expect(reads, containsAll(visible.map(proxyId)));
      expect(reads.length, lessThan(data.requestedPlaylists.length));
      await tester.tap(titles.first);
      expect(opened, same(data.currentPlaylists[visible.first]));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'playlist summaries do not rescan retained tracks while rendering',
    () async {
      final bridge = _PlaylistBridge();
      final tracks = _CountingTracks(List.filled(1000, track));
      final userData = _PlaylistUserData(bridge)
        ..currentPlaylists = [playlist]
        ..currentTracks = tracks
        ..publish();
      final controller = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(userData.dispose);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.hasTracks([playlist, playlist]), isTrue);
      expect(controller.tracksFor([playlist]), same(tracks));
      expect(tracks.reads, 0);
      var notifications = 0;
      controller.addListener(() => notifications++);
      for (var index = 0; index < 100; index++) {
        expect(controller.summaryFor(playlist), (
          trackCount: 1000,
          totalSeconds: 120000,
        ));
      }
      userData.publish();
      final reopened = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(reopened.dispose);
      expect(reopened.summaryFor(playlist).totalSeconds, 120000);
      expect(tracks.reads, 1000);
      expect(notifications, 0);
    },
  );

  test(
    'track edits update summaries without invalidating the playlist inventory',
    () async {
      final bridge = _PlaylistBridge();
      final userData = _PlaylistUserData(bridge)
        ..currentPlaylists = [playlist]
        ..currentTracks = [track]
        ..publish();
      final controller = PlaylistsController(
        coreBridge: bridge,
        userDataController: userData,
      );
      addTearDown(userData.dispose);
      var isControllerDisposed = false;
      addTearDown(() {
        if (!isControllerDisposed) controller.dispose();
      });
      await controller.load();
      var notifications = 0;
      controller.addListener(() => notifications++);
      userData.currentTracks = [track, track];
      userData.publish();
      expect(controller.summaryFor(playlist), (
        trackCount: 2,
        totalSeconds: 240,
      ));
      expect(notifications, 0);
      userData.currentTracks = [];
      userData.publish();
      expect(controller.summaryFor(playlist), (trackCount: 0, totalSeconds: 0));
      expect(notifications, 0);
      userData.currentTracks = [track];
      userData.publish();
      userData.currentPlaylists = [];
      userData.publish();
      expect(notifications, 1);
      expect(controller.summaryFor(playlist), (trackCount: 0, totalSeconds: 0));
      controller.dispose();
      isControllerDisposed = true;
      userData.currentPlaylists = [playlist];
      userData.publish();
      expect(notifications, 1);
    },
  );
}
