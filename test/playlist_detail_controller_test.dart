import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/navigation/app_router.dart';
import 'package:mashin/app/session/preferred_provider_controller.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_query_scope.dart';
import 'package:mashin/features/core/core_userdata.dart';
import 'package:mashin/features/playlist/playlist_detail_controller.dart';
import 'package:mashin/features/playlist/playlist_detail_page_desktop.dart';
import 'package:mashin/features/playlist/playlist_detail_page_mobile.dart';
import 'package:mashin/features/shared/detail_page_lifecycle.dart';
import 'package:mashin/features/shared/item_provider_selection.dart';
import 'package:mashin/features/shared/widgets/media_image.dart';

void main() {
  setUp(() {
    PreferredProviderController.instance.initialize(
      preferredProvider: null,
      persist: (_) async {},
    );
  });
  tearDown(PreferredProviderController.instance.reset);

  for (final isDesktop in [false, true]) {
    testWidgets('playlist sort menu and confirmation, desktop=$isDesktop', (
      tester,
    ) async {
      final support = isDesktop ? null : Completer<bool>();
      final bridge = _PlaylistSortBridge(sortSupport: support?.future);
      final events = MashinCoreBridgeEvents(coreBridge: bridge);
      final userData = UserData(coreBridge: bridge);
      addTearDown(() async {
        userData.dispose();
        events.dispose();
        await bridge.updates.close();
      });
      ItemProviderSelection.forItem(bridge.playlist).initialize();
      final route = Uri.parse(AppRoutes.playlist(bridge.playlist));
      expect(route.pathSegments, ['playlist', 'builtin', 'mix']);
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [detailPageRouteObserver],
          theme: AppTheme.dark(),
          home: Scaffold(
            body: isDesktop
                ? PlaylistDetailPageDesktop(
                    coreBridge: bridge,
                    coreEvents: events,
                    itemId: '44',
                    providerInstanceIdOrDomain: 'library',
                    userDataController: userData,
                  )
                : PlaylistDetailPageMobile(
                    coreBridge: bridge,
                    coreEvents: events,
                    itemId: route.pathSegments[2],
                    providerInstanceIdOrDomain: route.pathSegments[1],
                    userDataController: userData,
                  ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> openSort() async {
        await tester.tap(find.byIcon(Icons.more_vert_outlined).first);
        await tester.pumpAndSettle();
        expect(find.text('Inhalt sortieren'), findsOneWidget);
        await tester.tap(find.text('Inhalt sortieren'));
        await tester.pumpAndSettle();
      }

      if (support != null) {
        await tester.tap(find.byIcon(Icons.more_vert_outlined).first);
        await tester.pumpAndSettle();
        expect(find.text('Inhalt sortieren'), findsNothing);
        support.complete(true);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Inhalt sortieren'));
        await tester.pumpAndSettle();
      } else {
        await openSort();
      }
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('dauerhaft'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(bridge.sortRequests, isEmpty);

      await openSort();
      if (isDesktop) {
        await tester.tap(find.byType(DropdownButton<PlaylistSortField>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dauer').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Absteigend'));
      } else {
        await tester.tap(find.text('Dauer'));
        await tester.pump();
        await tester.tap(find.text('Dauer'));
      }
      await tester.tap(find.text('Sortieren'));
      await tester.pump();
      expect(bridge.sortRequests.single, (
        '44',
        PlaylistSortField.duration,
        true,
      ));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      final sorted = [...bridge.playlistTracks.reversed];
      bridge.playlistTracks = sorted;
      bridge.sortCompletion.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(userData.tracksForPlaylist('44').map((track) => track.itemId), [
        'long',
        'short',
      ]);

      bridge.sortCompletion = Completer<void>();
      await openSort();
      await tester.tap(find.text('Sortieren'));
      await tester.pump();
      bridge.playlistTracks = [...sorted.reversed];
      bridge.sortCompletion.completeError(StateError('playlist changed'));
      await tester.pumpAndSettle();
      expect(userData.tracksForPlaylist('44').first.itemId, 'short');
      expect(
        find.textContaining('Sortierung nicht abgeschlossen'),
        findsOneWidget,
      );
      expect(find.text('Sortieren'), findsNothing);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (name, details) in <(String, Map<String, dynamic>)>[
      (
        'foreign owner',
        {
          'access': {'owner': 'other-user', 'sharing': 'private'},
        },
      ),
      (
        'shared with editing rights',
        {
          'access': {
            'owner': 'user',
            'sharing': 'selected',
            'collaborative': true,
          },
        },
      ),
      ('without ownership information', {'access': null}),
      ('dynamic', {'is_dynamic': true}),
      ('read-only', {'is_editable': false}),
      (
        'external provider',
        {
          'provider_mappings': [
            {
              'item_id': 'mix',
              'provider_domain': 'external',
              'provider_instance': 'external',
            },
          ],
        },
      ),
    ]) {
      testWidgets('sort is hidden for $name playlists, desktop=$isDesktop', (
        tester,
      ) async {
        // The retained snapshot still has the old private metadata for this ID.
        final bridge = _PlaylistSortBridge(playlistDetails: details);
        final events = MashinCoreBridgeEvents(coreBridge: bridge);
        final userData = UserData(coreBridge: bridge);
        addTearDown(() async {
          userData.dispose();
          events.dispose();
          await bridge.updates.close();
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: isDesktop
                  ? PlaylistDetailPageDesktop(
                      coreBridge: bridge,
                      coreEvents: events,
                      itemId: '44',
                      providerInstanceIdOrDomain: 'library',
                      userDataController: userData,
                    )
                  : PlaylistDetailPageMobile(
                      coreBridge: bridge,
                      coreEvents: events,
                      itemId: 'mix',
                      providerInstanceIdOrDomain: 'builtin',
                      userDataController: userData,
                    ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_vert_outlined).first);
        await tester.pumpAndSettle();
        expect(find.text('Als Nächstes spielen'), findsOneWidget);
        expect(find.text('Inhalt sortieren'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets(
      'track updates reuse embedded playlist artwork, desktop=$isDesktop',
      (tester) async {
        final metadata = Completer<Playlist>();
        final bridge = _PlaylistBridge(metadata: metadata);
        final events = MashinCoreBridgeEvents(coreBridge: bridge);
        final cover = MediaItemImage(
          type: 'thumb',
          path: 'data:image/jpeg;base64,${'A' * 131072}',
          provider: 'builtin',
          remotelyAccessible: false,
        );
        final reads = <ImageRequest>[];
        MediaImage.configureImageLoader((request, _) async {
          reads.add(request);
          return const ImageReadSnapshot();
        });
        addTearDown(() async {
          MediaImage.configureImageLoader(null);
          events.dispose();
          await bridge.updates.close();
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: isDesktop
                  ? PlaylistDetailPageDesktop(
                      coreBridge: bridge,
                      coreEvents: events,
                      itemId: '44',
                      providerInstanceIdOrDomain: 'library',
                    )
                  : PlaylistDetailPageMobile(
                      coreBridge: bridge,
                      coreEvents: events,
                      itemId: '44',
                      providerInstanceIdOrDomain: 'library',
                    ),
            ),
          ),
        );
        metadata.complete(
          Playlist(
            itemId: '44',
            provider: 'library',
            name: 'Mix',
            isEditable: true,
            uri: 'library://playlist/44',
            metadata: MediaItemMetadata(genres: const [], images: [cover]),
          ),
        );
        await tester.pump();
        await tester.pump();
        final initialReads = isDesktop ? 2 : 1;
        expect(reads, hasLength(initialReads));
        for (final request in reads) {
          expect(request.image, same(cover));
          expect(request.ownerUri, 'library://playlist/44');
          expect(request.size, 512);
        }
        bridge.tracks.complete([]);
        await tester.pumpAndSettle();
        expect(reads, hasLength(initialReads));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test('private provider route observes library track updates', () async {
    final bridge = _PlaylistSortBridge();
    final userData = UserData(coreBridge: bridge);
    final controller = PlaylistDetailController(
      coreBridge: bridge,
      itemId: 'mix',
      providerInstanceIdOrDomain: 'builtin',
      userDataController: userData,
    );
    addTearDown(() async {
      controller.dispose();
      userData.dispose();
      await bridge.updates.close();
    });
    await controller.loadPlaylist();
    expect(controller.playlist?.itemId, '44');
    bridge.emitTracks(name: 'Aktualisierter Titel');
    expect(controller.tracks.first.name, 'Aktualisierter Titel');
    bridge.emitPhase('refreshing');
    expect(controller.tracksReadState?.phase, CatalogLoadPhase.refreshing);
  });

  test(
    'provider route does not claim a private playlist with the same ID',
    () async {
      final bridge = _PlaylistSortBridge();
      final userData = UserData(coreBridge: bridge);
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'other',
        userDataController: userData,
      );
      addTearDown(() async {
        controller.dispose();
        userData.dispose();
        await bridge.updates.close();
      });
      await controller.loadPlaylist();
      expect(controller.playlist?.provider, 'other');
      expect(controller.isPrivatePlaylist, isFalse);
      expect(controller.canSortPlaylist, isFalse);
    },
  );

  test(
    'playlist favorite eligibility follows loaded dynamic metadata',
    () async {
      final metadata = Completer<Playlist>();
      final bridge = _PlaylistBridge(metadata: metadata);
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.updates.close();
      });
      expect(controller.canTogglePlaylistFavorite, isFalse);
      final loading = controller.loadPlaylist();
      await bridge.metadataRequested.future;
      bridge.emitHeader('Header', isDynamic: true);
      await bridge.requested.future;
      expect(controller.canTogglePlaylistFavorite, isFalse);
      bridge.emitHeader('Header');
      expect(controller.canTogglePlaylistFavorite, isTrue);
      bridge.emitHeader('Header', isDynamic: true);
      expect(controller.canTogglePlaylistFavorite, isFalse);
      metadata.complete(
        Playlist.fromJson({
          'item_id': '44',
          'provider': 'library',
          'name': 'Header',
          'is_dynamic': false,
        }),
      );
      bridge.tracks.complete([]);
      await loading;
      expect(controller.canTogglePlaylistFavorite, isTrue);
    },
  );

  for (final isDynamic in [false, true]) {
    test('playlist favorite command respects isDynamic=$isDynamic', () async {
      final metadata = Completer<Playlist>();
      final bridge = _PlaylistBridge(metadata: metadata);
      final userData = _FavoriteRecordingUserData(coreBridge: bridge);
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
        userDataController: userData,
      );
      addTearDown(() async {
        controller.dispose();
        userData.dispose();
        await bridge.updates.close();
      });
      await controller.togglePlaylistFavorite();
      expect(userData.favoriteRequests, isEmpty);
      final loading = controller.loadPlaylist();
      metadata.complete(
        Playlist.fromJson({
          'item_id': '44',
          'provider': 'library',
          'name': 'Playlist',
          'is_dynamic': isDynamic,
        }),
      );
      bridge.tracks.complete([]);
      await loading;
      expect(controller.playlist, isNotNull);
      await controller.togglePlaylistFavorite();
      expect(userData.favoriteRequests, hasLength(isDynamic ? 0 : 1));
      if (!isDynamic) {
        expect(userData.favoriteRequests.single.$1.single, controller.playlist);
        expect(userData.favoriteRequests.single.$2, isTrue);
      }
      final track = Track.fromJson({
        'item_id': 'track',
        'provider': 'source-a',
        'name': 'Track',
      });
      await controller.toggleItemFavorite(track);
      expect(userData.favoriteRequests.last.$1.single, track);
      expect(userData.favoriteRequests.last.$2, isTrue);
      expect(userData.favoriteRequests, hasLength(isDynamic ? 1 : 2));
    });

    for (final isMobile in [false, true]) {
      testWidgets(
        '${isMobile ? 'mobile' : 'desktop'} playlist favorite controls respect isDynamic=$isDynamic',
        (tester) async {
          await tester.binding.setSurfaceSize(
            isMobile ? const Size(390, 844) : const Size(1280, 900),
          );
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final metadata = Completer<Playlist>();
          final bridge = _PlaylistBridge(metadata: metadata);
          final events = MashinCoreBridgeEvents(coreBridge: bridge);
          addTearDown(() async {
            events.dispose();
            await bridge.updates.close();
          });
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark(),
              home: Scaffold(
                body: isMobile
                    ? PlaylistDetailPageMobile(
                        coreBridge: bridge,
                        coreEvents: events,
                        itemId: '44',
                        providerInstanceIdOrDomain: 'library',
                      )
                    : PlaylistDetailPageDesktop(
                        coreBridge: bridge,
                        coreEvents: events,
                        itemId: '44',
                        providerInstanceIdOrDomain: 'library',
                      ),
              ),
            ),
          );
          metadata.complete(
            Playlist.fromJson({
              'item_id': '44',
              'provider': 'library',
              'name': 'Playlist',
              'is_dynamic': isDynamic,
            }),
          );
          bridge.tracks.complete([]);
          await tester.pumpAndSettle();
          expect(
            find.byIcon(Icons.favorite_border_outlined),
            isDynamic ? findsNothing : findsOneWidget,
          );
          expect(find.byIcon(Icons.favorite), findsNothing);
          await tester.tap(find.byIcon(Icons.more_vert_outlined));
          await tester.pumpAndSettle();
          expect(find.text('Als Nächstes spielen'), findsOneWidget);
          expect(
            find.text('Zu Favoriten hinzufügen'),
            isDynamic ? findsNothing : findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  for (final retirement in ['hidden', 'disposed', 'invalidated']) {
    test(
      'playlist album enrichment ignores late results after $retirement',
      () async {
        final bridge = _PlaylistBridge();
        final controller = PlaylistDetailController(
          coreBridge: bridge,
          itemId: '44',
          providerInstanceIdOrDomain: 'library',
        );
        addTearDown(() async {
          if (retirement != 'disposed') controller.dispose();
          await bridge.updates.close();
        });
        final loading = controller.loadPlaylist();
        await bridge.requested.future;
        bridge.emitTracks(withAlbum: true);
        await Future<void>.delayed(Duration.zero);
        bridge.emitAlbums(2020);
        await Future<void>.delayed(Duration.zero);
        final cached = controller.tracks;
        if (retirement == 'hidden') {
          await controller.setPageVisible(false);
        } else if (retirement == 'disposed') {
          controller.dispose();
        } else {
          bridge.emitPhase(
            'invalidated',
            kind: 'ArtistAlbums',
            itemId: 'artist',
            provider: 'source-a',
          );
          expect(controller.playlist, isNull);
        }
        bridge.emitAlbums(2040);
        bridge.albums.completeError(StateError('late albums'));
        bridge.tracks.completeError(StateError('late tracks'));
        await loading;
        await Future<void>.delayed(Duration.zero);
        if (retirement == 'invalidated') {
          expect(controller.tracks, isEmpty);
        } else {
          expect(identical(controller.tracks, cached), isTrue);
        }
      },
    );
  }

  test(
    'all playlist artists expose cache values while their refreshes remain pending',
    () async {
      final bridge = _PlaylistBridge();
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.updates.close();
      });
      final loading = controller.loadPlaylist();
      await bridge.requested.future;
      bridge.emitTracks(withAlbum: true, artistCount: 5);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.albumRequestCount, 5);
      bridge.emitAlbums(1900, artistId: 'unrelated');
      expect(controller.tracks.first.album?.year, isNull);
      bridge.emitAlbums(2020, artistId: 'artist-4');
      await Future<void>.delayed(Duration.zero);
      expect(controller.tracks.first.album?.year, 2020);
      bridge.emitAlbums(null, artistId: 'artist-4');
      await Future<void>.delayed(Duration.zero);
      expect(controller.tracks.first.album?.year, isNull);
      bridge.emitAlbums(2024, artistId: 'artist-4');
      await Future<void>.delayed(Duration.zero);
      final cached = controller.tracks;
      bridge.albums.completeError(StateError('offline albums'));
      bridge.tracks.completeError(StateError('offline tracks'));
      await loading;
      await Future<void>.delayed(Duration.zero);
      expect(identical(controller.tracks, cached), isTrue);
    },
  );

  test(
    'playlist enriches cached tracks from cached artist albums before either refresh',
    () async {
      final bridge = _PlaylistBridge();
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.updates.close();
      });
      final loading = controller.loadPlaylist();
      await bridge.requested.future;
      bridge.emitTracks(withAlbum: true);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.albumRequestCount, 1);
      expect(bridge.tracks.isCompleted, isFalse);
      for (final year in [2020, 2024]) {
        bridge.emitAlbums(year);
        await Future<void>.delayed(Duration.zero);
        expect(controller.tracks.first.album?.year, year);
        expect(controller.tracks.map((track) => track.position), [1, 4]);
      }
      final cached = controller.tracks;
      bridge.albums.completeError(StateError('offline albums'));
      bridge.tracks.completeError(StateError('offline tracks'));
      await loading;
      await Future<void>.delayed(Duration.zero);
      expect(identical(controller.tracks, cached), isTrue);
    },
  );

  test('track updates retain artist reads and observed album years', () async {
    final bridge = _PlaylistBridge();
    final controller = PlaylistDetailController(
      coreBridge: bridge,
      itemId: '44',
      providerInstanceIdOrDomain: 'library',
    );
    addTearDown(() async {
      controller.dispose();
      await bridge.updates.close();
    });
    final loading = controller.loadPlaylist();
    await bridge.requested.future;
    bridge.emitTracks(withAlbum: true);
    await Future<void>.delayed(Duration.zero);
    bridge.emitAlbums(2024);
    await Future<void>.delayed(Duration.zero);
    bridge.emitTracks(name: 'Refreshed', withAlbum: true);
    await Future<void>.delayed(Duration.zero);
    expect(bridge.albumRequestCount, 1);
    expect(controller.tracks.first.name, 'Refreshed');
    expect(controller.tracks.first.album?.year, 2024);
    bridge.albums.completeError(StateError('offline albums'));
    bridge.tracks.completeError(StateError('offline tracks'));
    await loading;
  });

  test(
    'album bursts publish once and confirmed absence restores source tracks',
    () async {
      final bridge = _PlaylistBridge();
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.updates.close();
      });
      final loading = controller.loadPlaylist();
      await bridge.requested.future;
      bridge.emitTracks(withAlbum: true);
      await Future<void>.delayed(Duration.zero);
      var publications = 0;
      controller.addListener(() => publications++);
      bridge.emitAlbums(2020);
      bridge.emitAlbums(2022);
      bridge.emitAlbums(2024);
      await Future<void>.delayed(Duration.zero);
      expect(publications, 1);
      expect(controller.tracks.map((track) => track.album?.year), [2024, 2024]);
      expect(controller.tracks.map((track) => track.position), [1, 4]);
      bridge.emitAlbums(2024);
      await Future<void>.delayed(Duration.zero);
      expect(publications, 1);
      bridge.emitAlbums(null);
      await Future<void>.delayed(Duration.zero);
      expect(publications, 2);
      expect(
        controller.tracks.every((track) => track.album?.year == null),
        isTrue,
      );
      bridge.albums.completeError(StateError('offline albums'));
      bridge.tracks.completeError(StateError('offline tracks'));
      await loading;
    },
  );

  test(
    'large playlists yield between cache reads without awaiting refreshes',
    () async {
      final bridge = _PlaylistBridge();
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.updates.close();
      });
      final loading = controller.loadPlaylist();
      await bridge.requested.future;
      bridge.emitTracks(withAlbum: true, artistCount: 217);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.albumRequestCount, inInclusiveRange(1, 8));
      for (var turn = 0; turn < 30; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(bridge.albumRequestCount, 217);
      expect(bridge.albums.isCompleted, isFalse);
      bridge.emitAlbums(2024, artistId: 'artist-216');
      await Future<void>.delayed(Duration.zero);
      expect(controller.tracks.first.album?.year, 2024);
      await controller.setPageVisible(false);
      bridge.albums.completeError(StateError('retired albums'));
      bridge.tracks.completeError(StateError('retired tracks'));
      await loading;
    },
  );

  test('track membership changes cancel only retired artist reads', () async {
    final bridge = _PlaylistBridge();
    final controller = PlaylistDetailController(
      coreBridge: bridge,
      itemId: '44',
      providerInstanceIdOrDomain: 'library',
    );
    addTearDown(() async {
      controller.dispose();
      await bridge.updates.close();
    });
    final loading = controller.loadPlaylist();
    await bridge.requested.future;
    bridge.emitTracks(withAlbum: true, artistCount: 5);
    await Future<void>.delayed(Duration.zero);
    bridge.emitAlbums(2024, artistId: 'artist-4');
    await Future<void>.delayed(Duration.zero);
    expect(controller.tracks.first.album?.year, 2024);
    bridge.emitTracks(name: 'Refreshed', withAlbum: true, artistCount: 4);
    await Future<void>.delayed(Duration.zero);
    expect(bridge.albumRequestCount, 5);
    expect(bridge.canceledArtists, ['artist-4']);
    expect(controller.tracks.first.album?.year, isNull);
    bridge.emitAlbums(2040, artistId: 'artist-4');
    await Future<void>.delayed(Duration.zero);
    expect(controller.tracks.first.album?.year, isNull);
    await controller.setPageVisible(false);
    expect(bridge.canceledArtists.toSet(), {
      'artist-0',
      'artist-1',
      'artist-2',
      'artist-3',
      'artist-4',
    });
    bridge.albums.completeError(StateError('retired albums'));
    bridge.tracks.completeError(StateError('retired tracks'));
    await loading;
  });

  for (final shouldFailRefresh in [false, true]) {
    test(
      'cached playlist header starts tracks before metadata refresh, failure=$shouldFailRefresh',
      () async {
        final metadata = Completer<Playlist>();
        final bridge = _PlaylistBridge(metadata: metadata);
        final controller = PlaylistDetailController(
          coreBridge: bridge,
          itemId: '44',
          providerInstanceIdOrDomain: 'library',
        );
        addTearDown(() async {
          controller.dispose();
          await bridge.updates.close();
        });
        final loading = controller.loadPlaylist();
        await bridge.metadataRequested.future;
        bridge.emitHeader('Cached header');
        await bridge.requested.future;
        bridge.emitTracks();
        expect(metadata.isCompleted, isFalse);
        expect(controller.playlistName, 'Cached header');
        expect(controller.isLoadingMetadata, isFalse);
        expect(controller.tracks, hasLength(2));
        final header = controller.playlist;
        var changes = 0;
        controller.addListener(() => changes++);
        bridge.emitHeader('Cached header');
        expect(identical(controller.playlist, header), isTrue);
        expect(changes, 0);
        if (shouldFailRefresh) {
          metadata.completeError(StateError('offline'));
        } else {
          metadata.complete(
            Playlist.fromJson({
              'item_id': '44',
              'provider': 'library',
              'name': 'Server header',
            }),
          );
        }
        bridge.tracks.completeError(StateError('offline'));
        await loading;
        expect(
          controller.playlistName,
          shouldFailRefresh ? 'Cached header' : 'Server header',
        );
        expect(controller.tracks, hasLength(2));
      },
    );
  }

  test(
    'playlist cache is visible early, unchanged content survives a failed refresh',
    () async {
      final bridge = _PlaylistBridge();
      final controller = PlaylistDetailController(
        coreBridge: bridge,
        itemId: '44',
        providerInstanceIdOrDomain: 'library',
      );
      addTearDown(() async {
        controller.dispose();
        await bridge.updates.close();
      });
      final loading = controller.loadPlaylist();
      await bridge.requested.future;
      bridge.emitTracks();
      final tracks = controller.tracks;
      final header = controller.playlist;
      expect(bridge.tracks.isCompleted, isFalse);
      expect(controller.isLoadingTracks, isFalse);
      expect(tracks.map((track) => track.position), [1, 4]);
      var contentChanges = 0;
      var statusChanges = 0;
      controller.addListener(() => contentChanges++);
      controller.readStatusListenable.addListener(() => statusChanges++);
      bridge.emitTracks();
      bridge.emitPhase('refreshing', kind: 'Playlist');
      expect(controller.metadataReadState?.isRefreshing, isTrue);
      bridge.emitPhase('refreshing');
      expect(controller.tracksReadState?.isRefreshing, isTrue);
      bridge.emitPhase('failed');
      expect(controller.tracksReadState?.isRefreshing, isFalse);
      expect(contentChanges, 0);
      expect(statusChanges, 3);
      expect(identical(controller.tracks, tracks), isTrue);
      expect(identical(controller.playlist, header), isTrue);
      bridge.tracks.completeError(StateError('offline'));
      await loading;
      expect(identical(controller.tracks, tracks), isTrue);
      expect(controller.tracksReadState?.phase, CatalogLoadPhase.failed);
      expect(controller.hasPageLoadError, isTrue);
      bridge.emitPhase('ready');
      expect(controller.hasPageLoadError, isFalse);
      await controller.setPageVisible(false);
      expect(controller.metadataReadState, isNull);
      expect(controller.tracksReadState, isNull);
      bridge.emitTracks(name: 'Hidden');
      expect(identical(controller.tracks, tracks), isTrue);
    },
  );

  for (final kind in ['Playlist', 'PlaylistTracks']) {
    test(
      '$kind invalidation rejects pending completions and late events',
      () async {
        final bridge = _PlaylistBridge();
        final controller = PlaylistDetailController(
          coreBridge: bridge,
          itemId: '44',
          providerInstanceIdOrDomain: 'library',
        );
        addTearDown(() async {
          controller.dispose();
          await bridge.updates.close();
        });
        final loading = controller.loadPlaylist();
        await bridge.requested.future;
        bridge.emitTracks();
        final tracks = controller.tracks;
        bridge.emitTracks(name: 'Dynamic', allowDynamicTracks: true);
        expect(identical(controller.tracks, tracks), isTrue);
        bridge.emitPhase('invalidated', kind: kind);
        bridge.emitTracks(name: 'Late');
        bridge.tracks.complete(tracks);
        await loading;
        expect(controller.tracks, isEmpty);
        expect(controller.isLoadingTracks, isFalse);
      },
    );
  }
}

class _PlaylistSortBridge extends _PlaylistBridge {
  _PlaylistSortBridge({this.sortSupport, this.playlistDetails = const {}});

  final Future<bool>? sortSupport;
  final Map<String, dynamic> playlistDetails;
  final sortRequests = <(String, PlaylistSortField, bool)>[];
  Completer<void> sortCompletion = Completer<void>();
  List<Track> playlistTracks = const [
    Track(
      itemId: 'short',
      provider: 'source',
      name: 'Kurz',
      duration: 50,
      artists: [],
    ),
    Track(
      itemId: 'long',
      provider: 'source',
      name: 'Lang',
      duration: 200,
      artists: [],
    ),
  ];
  static const _playlistJson = <String, dynamic>{
    'item_id': '44',
    'provider': 'library',
    'name': 'Private Playlist',
    'is_editable': true,
    'access': {'owner': 'user', 'sharing': 'private'},
    'provider_mappings': [
      {
        'item_id': 'mix',
        'provider_domain': 'builtin',
        'provider_instance': 'builtin',
      },
    ],
  };
  late final playlist = Playlist.fromJson({
    ..._playlistJson,
    ...playlistDetails,
  });

  @override
  Future<Map<String, dynamic>> getUserData() async => {
    'playlists': [
      {
        ..._playlistJson,
        'items': [
          for (final track in playlistTracks)
            {
              'item_id': track.itemId,
              'provider': track.provider,
              'name': track.name,
              'duration': track.duration,
            },
        ],
      },
    ],
  };

  @override
  Future<Playlist> getPlaylist(String itemId, String provider) async =>
      provider == 'other'
      ? Playlist(
          itemId: itemId,
          provider: provider,
          name: 'Fremde Playlist',
          isEditable: false,
        )
      : playlist;

  @override
  Future<List<Track>> getPlaylistTracks(
    String itemId,
    String provider, {
    bool forceRefresh = false,
    bool allowDynamicTracks = false,
  }) async => playlistTracks;

  @override
  Future<bool> supportsPlaylistSort() async => sortSupport ?? true;

  @override
  Future<void> sortPlaylist(String playlistId, PlaylistSort sort) {
    sortRequests.add((playlistId, sort.field, sort.isDescending));
    return sortCompletion.future;
  }
}

class _FavoriteRecordingUserData extends UserData {
  _FavoriteRecordingUserData({required super.coreBridge});

  final favoriteRequests = <(List<MediaItem>, bool)>[];

  @override
  Future<void> refreshLibrarySnapshot() async {}

  @override
  Future<void> setFavorite(Iterable<MediaItem> items, bool isFavorite) async {
    favoriteRequests.add((items.toList(), isFavorite));
  }
}

class _PlaylistBridge implements MashinCoreBridgeApi {
  _PlaylistBridge({this.metadata});

  final Completer<Playlist>? metadata;
  final updates = StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final tracks = Completer<List<Track>>();
  final albums = Completer<List<Album>>();
  int albumRequestCount = 0;
  final List<String> canceledArtists = [];
  final requested = Completer<void>();
  final metadataRequested = Completer<void>();

  @override
  Stream<Map<String, dynamic>> get events => updates.stream;

  void emitHeader(String name, {bool isDynamic = false}) {
    updates.add({
      'type': 'catalog_updated',
      'query': {
        'Playlist': {'item_id': '44', 'provider': 'library'},
      },
      'value': {
        'Playlist': {
          'item_id': '44',
          'provider': 'library',
          'name': name,
          'is_dynamic': isDynamic,
        },
      },
    });
  }

  void emitAlbums(int? year, {String artistId = 'artist'}) {
    updates.add({
      'type': 'catalog_updated',
      'query': {
        'ArtistAlbums': {'provider': 'source-a', 'item_id': artistId},
      },
      'value': {
        'Albums': [
          if (year != null)
            {
              'provider': 'source-a',
              'item_id': 'album',
              'name': 'Album',
              'year': year,
            },
        ],
      },
    });
  }

  void emitTracks({
    String name = 'Cached',
    bool allowDynamicTracks = false,
    bool withAlbum = false,
    int artistCount = 1,
  }) {
    updates.add({
      'type': 'catalog_updated',
      'query': {
        'PlaylistTracks': {
          'item_id': '44',
          'provider': 'library',
          'allow_dynamic_tracks': allowDynamicTracks,
        },
      },
      'value': {
        'Tracks': [
          for (final position in [1, 4])
            {
              'provider': 'source-a',
              'item_id': 'track',
              'name': name,
              'position': position,
              if (withAlbum)
                'album': {
                  'provider': 'source-a',
                  'item_id': 'album',
                  'name': 'Album',
                },
              if (withAlbum)
                'artists': [
                  for (var index = 0; index < artistCount; index++)
                    {
                      'provider': 'source-a',
                      'item_id': artistCount == 1 ? 'artist' : 'artist-$index',
                      'name': 'Artist',
                    },
                ],
            },
        ],
      },
    });
  }

  void emitPhase(
    String phase, {
    String kind = 'PlaylistTracks',
    String itemId = '44',
    String provider = 'library',
  }) {
    updates.add({
      'type': 'catalog_read_changed',
      'query': {
        kind: {
          'item_id': itemId,
          'provider': provider,
          'allow_dynamic_tracks': false,
        },
      },
      'snapshot': {
        'phase': phase,
        'is_refreshing': phase == 'refreshing',
        'knowledge': 'observed_response',
        'freshness': 'unknown',
      },
    });
  }

  @override
  Future<Playlist> getPlaylist(String itemId, String provider) async {
    metadataRequested.complete();
    return metadata?.future ??
        Future.value(
          Playlist.fromJson({
            'item_id': itemId,
            'provider': provider,
            'name': 'Library header',
          }),
        );
  }

  @override
  Future<List<Track>> getPlaylistTracks(
    String itemId,
    String provider, {
    bool forceRefresh = false,
    bool allowDynamicTracks = false,
  }) {
    requested.complete();
    return tracks.future;
  }

  @override
  Future<List<Album>> getArtistAlbums(
    String itemId,
    String provider, {
    bool isBackground = false,
  }) {
    expect(isBackground, isTrue);
    albumRequestCount++;
    return CoreQueryScope.current!.execute(
      () => albums.future,
      onCancel: () => canceledArtists.add(itemId),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
