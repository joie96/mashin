import 'package:mashin/features/shared/widgets/media_provider_icon.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderObject, RenderProxyBox, ScrollCacheExtent;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_query_scope.dart';
import 'package:mashin/features/shared/detail_page_lifecycle.dart';
import 'package:mashin/features/shared/widgets/media_image.dart';
import 'package:mashin/features/shared/widgets/media_list_section_desktop.dart';
import 'package:mashin/features/shared/widgets/media_list_section_mobile.dart';
import 'package:mashin/features/shared/widgets/media_row_section_desktop.dart';
import 'package:mashin/features/shared/widgets/media_row_section_mobile.dart';
import 'package:mashin/features/shared/widgets/media_slide_section_desktop.dart';
import 'package:mashin/features/shared/widgets/media_slide_section_mobile.dart';
import 'package:mashin/features/shared/widgets/media_artwork.dart';
import 'package:mashin/features/shared/widgets/media_table_section_desktop.dart';
import 'package:mashin/features/shared/widgets/media_table_section_mobile.dart';

void main() {
  Future<Uint8List> bitmap(Color color) async {
    final recorder = ui.PictureRecorder();
    Canvas(
      recorder,
    ).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = color);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return bytes!.buffer.asUint8List();
  }

  tearDown(() {
    MediaImage.configureArtworkLoader(null);
    MediaImage.configureImageLoader(null);
    ProviderManifestRegistry.clear();
    MediaItemImage.configureProxyBaseUrl(null);
  });

  test('compact image sources reuse only matching requests and sessions', () {
    final image = MediaItemImage(
      type: 'thumb',
      path: '',
      provider: 'builtin',
      remotelyAccessible: false,
      proxyId: 'a' * 64,
    );
    MediaImage.configureImageLoader((_, _) async => ImageReadSnapshot());
    final source = image.getProxyPath(size: 256, ownerUri: 'first')!;
    expect(image.getProxyPath(size: 256, ownerUri: 'first'), same(source));
    expect(image.getProxyPath(size: 80, ownerUri: 'first'), isNot(source));
    expect(image.getProxyPath(size: 256, ownerUri: 'other'), isNot(source));
    expect(
      image.getProxyPath(size: 256, ownerUri: 'first', position: 1),
      isNot(source),
    );
    MediaImage.configureImageLoader((_, _) async => ImageReadSnapshot());
    expect(image.getProxyPath(size: 256, ownerUri: 'first'), isNot(source));
  });

  testWidgets(
    'remounts share compact image metadata but validate bytes separately',
    (tester) async {
      final reads = <ImageRequest>[];
      Future<ImageReadSnapshot> load(ImageRequest request, bool refresh) async {
        reads.add(request);
        return const ImageReadSnapshot();
      }

      const image = MediaItemImage(
        type: 'thumb',
        path: '  cover.png ',
        provider: 'library',
        remotelyAccessible: false,
      );
      Future<void> mount(String source) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaImage(
              source: source,
              fit: BoxFit.cover,
              fallback: const SizedBox(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }

      MediaImage.configureImageLoader(load);
      final source = image.getProxyPath(size: 80)!;
      expect(image.getProxyPath(size: 80), same(source));
      await mount(source);
      await mount(source);
      expect(reads, hasLength(2));
      expect(reads.first.image.path, 'cover.png');
      expect(reads.last.image, same(reads.first.image));

      // An evicted source must still be readable from its serialized request.
      for (var index = 0; index < 600; index++) {
        image.getProxyPath(size: 80, ownerUri: 'item-$index');
      }
      await mount(source);
      expect(reads, hasLength(3));
      expect(reads.last.toJson(), reads.first.toJson());
      expect(reads.last.image, isNot(same(reads.first.image)));

      MediaImage.configureImageLoader(load);
      await mount(source);
      expect(reads, hasLength(3));
      await mount(image.getProxyPath(size: 80)!);
      expect(reads, hasLength(4));
    },
  );

  for (final hasDarkBytes in [true, false]) {
    testWidgets(
      'playlist artwork follows the theme, dark available=$hasDarkBytes',
      (tester) async {
        final lightBytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
        final darkBytes = (await tester.runAsync(() => bitmap(Colors.blue)))!;
        final lightProxy = 'a' * 64;
        final darkProxy = 'b' * 64;
        final stem = 'theme-v1-${'c' * 64}';
        final requested = <String?>[];
        MediaImage.configureImageLoader((request, _) async {
          final proxy = request.image.proxyId;
          requested.add(proxy);
          return ImageReadSnapshot(
            bytes: switch (proxy) {
              _ when proxy == lightProxy => lightBytes,
              _ when proxy == darkProxy && hasDarkBytes => darkBytes,
              _ => null,
            },
          );
        });
        final playlist = Playlist.fromJson({
          'item_id': 'mood',
          'provider': 'lastfm_recommendations_enhanced',
          'metadata': {
            'images': [
              for (final (suffix, proxy) in [
                ('', lightProxy),
                ('-dark', darkProxy),
              ])
                {
                  'type': 'thumb',
                  'provider': 'lastfm_recommendations_enhanced',
                  'path': '$stem$suffix.png',
                  'proxy_id': proxy,
                },
            ],
          },
        });
        final source = playlist.imageUriForSize(256)!;
        Future<void> switchTheme(ThemeData theme) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Center(
                child: SizedBox.square(
                  dimension: 64,
                  child: MediaImage(
                    source: source,
                    fit: BoxFit.cover,
                    fallback: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Uint8List displayedBytes() =>
            (tester.widget<Image>(find.byType(Image)).image as MemoryImage)
                .bytes;

        await switchTheme(ThemeData.light());
        expect(requested, [lightProxy]);
        expect(displayedBytes(), lightBytes);
        await switchTheme(ThemeData.dark());
        expect(requested, contains(darkProxy));
        expect(displayedBytes(), hasDarkBytes ? darkBytes : lightBytes);
        await switchTheme(ThemeData.light());
        expect(displayedBytes(), lightBytes);
      },
    );
  }

  for (final variant in [
    'mobile-slide',
    'desktop-slide',
    'mobile-list',
    'desktop-list',
    'mobile-row',
    'desktop-row',
    'mobile-table',
    'desktop-table',
  ]) {
    testWidgets(
      'section refresh keeps loaded image widgets mounted, variant=$variant',
      (tester) async {
        final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
        var reads = 0;
        MediaImage.configureImageLoader((request, refresh) async {
          reads++;
          return ImageReadSnapshot(bytes: bytes);
        });
        final bridge = _UnusedCoreBridge();
        final events = MashinCoreBridgeEvents(coreBridge: bridge);
        addTearDown(events.dispose);
        final items = [
          Track.fromJson({
            'media_type': 'track',
            'item_id': 'one',
            'provider': 'library',
            'name': 'Retained track',
            'duration': 120,
            'artists': [],
            'metadata': {
              'images': [
                {
                  'type': 'thumb',
                  'path': '',
                  'provider': 'builtin',
                  'proxy_id': 'a' * 64,
                },
              ],
            },
          }),
        ];
        Widget section(bool isLoading, {List<Track>? sectionItems}) {
          final content = switch (variant) {
            'mobile-slide' => MediaSlideSectionMobile<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
            ),
            'desktop-slide' => MediaSlideSectionDesktop<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
            ),
            'mobile-list' => MediaListSectionMobile<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
              coreBridge: bridge,
            ),
            'desktop-list' => MediaListSectionDesktop<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
            ),
            'mobile-row' => MediaRowSectionMobile<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
              coreBridge: bridge,
              coreEvents: events,
            ),
            'desktop-row' => MediaRowSectionDesktop<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
              coreBridge: bridge,
              coreEvents: events,
            ),
            'mobile-table' => MediaTableSectionMobile<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
              coreBridge: bridge,
              coreEvents: events,
            ),
            'desktop-table' => MediaTableSectionDesktop<Track>(
              title: 'Tracks',
              items: sectionItems ?? items,
              isLoading: isLoading,
              emptyText: 'Empty',
              coreBridge: bridge,
              coreEvents: events,
            ),
            _ => throw StateError('Unsupported section variant'),
          };
          return MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: variant == 'mobile-table'
                  ? CustomScrollView(slivers: [content])
                  : content,
            ),
          );
        }

        await tester.pumpWidget(section(true, sectionItems: []));
        await tester.pump();
        expect(find.byType(MediaImage), findsNothing);
        expect(reads, 0);
        await tester.pumpWidget(section(false));
        await tester.pumpAndSettle();
        if (variant == 'mobile-list') {
          final artwork = find.byType(MediaArtwork);
          expect(artwork, findsOneWidget);
          expect(
            find.descendant(of: artwork, matching: find.byType(IconButton)),
            findsNothing,
          );
          await tester.tap(artwork);
          await tester.pumpAndSettle();
          expect(bridge.playedItems, items);
        }
        final imageStates = tester.stateList(find.byType(MediaImage)).toList();
        final decodedImageStates = tester
            .stateList(find.byType(Image))
            .toList();
        final imageBytes = tester
            .widgetList<Image>(find.byType(Image))
            .map((image) => (image.image as MemoryImage).bytes)
            .toList();
        final initialReads = reads;
        expect(imageStates, isNotEmpty);
        expect(initialReads, greaterThan(0));
        await tester.pumpWidget(section(true));
        await tester.pumpAndSettle();
        expect(find.text('Retained track'), findsWidgets);
        expect(
          tester.stateList(find.byType(MediaImage)),
          orderedEquals(imageStates.map(same)),
        );
        expect(
          tester.stateList(find.byType(Image)),
          orderedEquals(decodedImageStates.map(same)),
        );
        expect(
          tester
              .widgetList<Image>(find.byType(Image))
              .map((image) => (image.image as MemoryImage).bytes),
          orderedEquals(imageBytes.map(same)),
        );
        expect(reads, initialReads);
        await tester.pumpWidget(section(false));
        await tester.pumpAndSettle();
        expect(
          tester.stateList(find.byType(MediaImage)),
          orderedEquals(imageStates.map(same)),
        );
        expect(reads, initialReads);
        await tester.pumpWidget(section(false, sectionItems: []));
        await tester.pumpAndSettle();
        expect(find.text('Empty'), findsOneWidget);
        expect(find.byType(MediaImage), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'mobile playlist covers retain loaded states and resume at scroll end',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final reads = <String, int>{};
      MediaImage.configureImageLoader((request, refresh) async {
        final proxyId = request.image.proxyId;
        if (proxyId != null) {
          reads.update(proxyId, (value) => value + 1, ifAbsent: () => 1);
        }
        return ImageReadSnapshot(bytes: bytes);
      });
      final encodeSource = MediaItemImage.cachedImageSource!;
      final prepared = <String?>[];
      MediaItemImage.cachedImageSource = (request) {
        prepared.add(request.image.proxyId);
        return encodeSource(request);
      };
      final bridge = _UnusedCoreBridge();
      final events = MashinCoreBridgeEvents(coreBridge: bridge);
      final scroll = ScrollController();
      addTearDown(events.dispose);
      addTearDown(scroll.dispose);
      Playlist playlist(String itemId, String proxyId) => Playlist.fromJson({
        'item_id': itemId,
        'provider': 'library',
        'name': itemId,
        'metadata': {
          'images': [
            {
              'type': 'thumb',
              'path': '',
              'provider': 'builtin',
              'proxy_id': proxyId,
            },
          ],
        },
      });
      final first = playlist('first', 'a' * 64);
      final second = playlist('second', 'b' * 64);
      var shouldDefer = false;
      final physics = _ControlledDeferredLoadingPhysics(() => shouldDefer);
      Widget table(List<Playlist> items) => MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: CustomScrollView(
            controller: scroll,
            physics: physics,
            slivers: [
              MediaTableSectionMobile<Playlist>(
                title: '',
                items: items,
                isLoading: false,
                emptyText: 'Empty',
                maxItemsPerPage: 0,
                coreBridge: bridge,
                coreEvents: events,
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 1200)),
            ],
          ),
        ),
      );
      final coverImages = find.descendant(
        of: find.byType(MediaArtwork),
        matching: find.byType(MediaImage),
      );
      await tester.pumpWidget(table([first]));
      await tester.pumpAndSettle();
      expect(coverImages, findsOneWidget);
      final firstState = tester.state(coverImages);
      final firstReads = reads['a' * 64];
      expect(firstReads, greaterThan(0));
      shouldDefer = true;
      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      expect(scroll.position.isScrollingNotifier.value, isTrue);
      await tester.pumpWidget(table([first, second]));
      await tester.pump(const Duration(milliseconds: 250));
      expect(coverImages, findsOneWidget);
      expect(tester.state(coverImages), same(firstState));
      expect(prepared, ['a' * 64]);
      expect(reads['a' * 64], firstReads);
      expect(reads['b' * 64], isNull);
      shouldDefer = false;
      await gesture.up();
      await tester.pumpAndSettle();
      expect(coverImages, findsNWidgets(2));
      expect(prepared, ['a' * 64, 'b' * 64]);
      expect(tester.stateList(coverImages).first, same(firstState));
      expect(reads['a' * 64], firstReads);
      expect(reads['b' * 64], 1);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('settled covers release scroll listeners and still revalidate', (
    tester,
  ) async {
    final controller = _ListenerCountingScrollController();
    final changes = StreamController<String>.broadcast(sync: true);
    final reads = <Completer<ImageReadSnapshot>>[];
    addTearDown(controller.dispose);
    addTearDown(changes.close);
    MediaImage.configureImageLoader((request, refresh) {
      final read = Completer<ImageReadSnapshot>();
      reads.add(read);
      return read.future;
    }, sourceChanges: changes.stream);
    final proxyId = 'c' * 64;
    final source = MediaItemImage(
      type: 'thumb',
      path: '',
      provider: 'builtin',
      remotelyAccessible: false,
      proxyId: proxyId,
    ).getProxyPath()!;
    Future<void> mount(Widget child) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            controller: controller,
            itemExtent: 80,
            children: [
              child,
              for (var index = 0; index < 12; index++) const SizedBox.shrink(),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(const SizedBox.shrink());
    final baseline = controller.listenerCount;
    await mount(
      MediaImage(
        source: source,
        fit: BoxFit.cover,
        fallback: const SizedBox.shrink(),
      ),
    );
    expect(reads, hasLength(1));
    reads.single.complete(const ImageReadSnapshot());
    await tester.pumpAndSettle();
    expect(controller.listenerCount, baseline);
    changes.add(proxyId);
    await tester.pumpAndSettle();
    expect(reads, hasLength(2));
    reads.last.completeError(StateError('Temporary image failure'));
    await tester.pumpAndSettle();
    expect(controller.listenerCount, greaterThan(baseline));
    controller.jumpTo(10);
    await tester.pumpAndSettle();
    expect(reads, hasLength(3));
    reads.last.complete(const ImageReadSnapshot());
    await tester.pumpAndSettle();
    expect(controller.listenerCount, baseline);
    await mount(const SizedBox.shrink());
    changes.add(proxyId);
    await tester.pumpAndSettle();
    expect(reads, hasLength(3));
  });

  testWidgets('a mounted preload promotes without waiting for a scroll', (
    tester,
  ) async {
    final priorities = <bool>[];
    var cancellations = 0;
    MediaImage.configureImageLoader((request, refresh) {
      priorities.add(request.isBackground);
      if (!request.isBackground) {
        return Future.value(const ImageReadSnapshot());
      }
      return CoreQueryScope.current!.execute(
        () => Completer<ImageReadSnapshot>().future,
        onCancel: () => cancellations++,
      );
    });
    final source = MediaItemImage(
      type: 'thumb',
      path: '',
      provider: 'builtin',
      remotelyAccessible: false,
      proxyId: 'd' * 64,
    ).getProxyPath()!;
    Future<void> mount({required bool isBackground}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            itemExtent: 80,
            children: [
              MediaImage(
                source: source,
                fit: BoxFit.cover,
                fallback: const SizedBox.shrink(),
                isBackground: isBackground,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(isBackground: true);
    expect(priorities, [true]);
    await mount(isBackground: false);
    expect(priorities, [true, false]);
    expect(cancellations, 1);
  });

  testWidgets('warm image defers native validation until scroll end', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    var reads = 0;
    MediaImage.configureImageLoader((request, refresh) async {
      reads++;
      return ImageReadSnapshot(bytes: bytes);
    });
    final source = MediaItemImage(
      type: 'thumb',
      path: '',
      provider: 'builtin',
      remotelyAccessible: false,
      proxyId: 'a' * 64,
    ).getProxyPath()!;
    final revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          children: [
            SizedBox(
              height: 200,
              child: ValueListenableBuilder<int>(
                valueListenable: revision,
                builder: (context, value, child) => MediaImage(
                  key: ValueKey(value),
                  source: source,
                  fit: BoxFit.cover,
                  fallback: const SizedBox.shrink(),
                ),
              ),
            ),
            const SizedBox(height: 1200),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final provider = tester.widget<Image>(find.byType(Image)).image;
    expect(reads, 1);
    final gesture = await tester.startGesture(const Offset(200, 300));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    revision.value++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<Image>(find.byType(Image)).image, provider);
    expect(reads, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(reads, 2);
  });

  for (final isNested in [false, true]) {
    testWidgets(
      'prefetched images promote when entering the viewport, nested=$isNested',
      (tester) async {
        final controller = ScrollController();
        final reads = <String, List<bool>>{};
        final canceled = <String>[];
        MediaImage.configureImageLoader((request, refresh) {
          final id = request.image.proxyId!;
          reads.putIfAbsent(id, () => []).add(request.isBackground);
          return CoreQueryScope.current!.execute(
            () => Completer<ImageReadSnapshot>().future,
            onCancel: () => canceled.add(id),
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                height: 100,
                width: 100,
                child: ListView.builder(
                  controller: controller,
                  scrollCacheExtent: const ScrollCacheExtent.viewport(5),
                  itemExtent: 100,
                  itemCount: 8,
                  itemBuilder: (_, index) {
                    final image = MediaImage(
                      source: MediaItemImage(
                        type: 'thumb',
                        path: '',
                        provider: 'builtin',
                        remotelyAccessible: false,
                        proxyId: '$index' * 64,
                      ).getProxyPath()!,
                      fit: BoxFit.cover,
                      fallback: const SizedBox.shrink(),
                    );
                    if (!isNested) return image;
                    return ListView(
                      scrollDirection: Axis.horizontal,
                      children: [SizedBox(width: 100, child: image)],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(reads['0' * 64], [false]);
        expect(reads['1' * 64], [true]);
        expect(reads['3' * 64], isNull);
        controller.jumpTo(100);
        await tester.pump();
        await tester.pump();
        expect(reads['1' * 64], [true, false]);
        expect(canceled, contains('1' * 64));
        controller.jumpTo(300);
        await tester.pump();
        await tester.pump();
        expect(reads['3' * 64], [false]);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      },
    );
  }

  for (final sourceKind in [
    'proxy',
    'pending-refresh',
    'pending-metadata',
    'artwork',
    'pending-artwork',
    'empty-artwork',
    'provider-icon',
  ]) {
    testWidgets('$sourceKind skips redundant scroll geometry', (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final controller = ScrollController();
      final metadata = Completer<MediaItemImage?>();
      final refresh = Completer<ImageReadSnapshot>();
      final updates = StreamController<CatalogUpdate>.broadcast(sync: true);
      addTearDown(controller.dispose);
      addTearDown(updates.close);
      var geometryChecks = 0;
      var imageReads = 0;
      var artworkReads = 0;
      final proxy = MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'builtin',
        remotelyAccessible: false,
        proxyId: 'a' * 64,
      );
      MediaImage.configureArtworkLoader((_) async {
        artworkReads++;
        if (sourceKind == 'pending-artwork' ||
            sourceKind == 'pending-metadata') {
          return metadata.future;
        }
        return sourceKind == 'empty-artwork' ? null : proxy;
      }, catalogUpdates: updates.stream);
      MediaImage.configureImageLoader((_, isRefresh) async {
        if (isRefresh) return refresh.future;
        imageReads++;
        return ImageReadSnapshot(
          bytes: bytes,
          hasRefresh: sourceKind == 'pending-refresh',
        );
      });
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(domain: 'source', iconSvg: '<svg/>', raw: {}),
      );
      final source = switch (sourceKind) {
        'proxy' || 'pending-refresh' => proxy.getProxyPath()!,
        'provider-icon' => ProviderManifestRegistry.iconSourceForProvider(
          'source',
        )!,
        _ => Artist.fromJson({
          'item_id': 'one',
          'provider': 'library',
          'name': 'Artist',
          'provider_mappings': [
            {
              'provider_domain': 'source',
              'provider_instance': 'source--one',
              'item_id': 'other',
            },
          ],
        }).imageUriForSize(80)!,
      };
      void publishArtwork(String proxyId) => updates.add(
        CatalogUpdate(
          kind: CatalogQueryKind.providerItem,
          itemId: 'other',
          provider: 'source--one',
          mediaType: MediaType.artist,
          item: Artist.fromJson({
            'item_id': 'other',
            'provider': 'source--one',
            'name': 'Artist',
            'metadata': {
              'images': [
                {
                  'type': 'thumb',
                  'provider': 'source',
                  'path': '',
                  'proxy_id': proxyId,
                },
              ],
            },
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 100,
              child: ListView(
                controller: controller,
                itemExtent: 100,
                scrollCacheExtent: const ScrollCacheExtent.viewport(5),
                children: [
                  _ViewportTransformProbe(
                    onTransform: () => geometryChecks++,
                    child: MediaImage(
                      source: source,
                      fit: BoxFit.cover,
                      fallback: const SizedBox.shrink(),
                    ),
                  ),
                  for (var index = 0; index < 7; index++)
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ),
      );
      if (sourceKind == 'pending-artwork') {
        await tester.pump();
        publishArtwork('a' * 64);
      }
      await tester.pumpAndSettle();
      final initialChecks = geometryChecks;
      expect(initialChecks, greaterThan(0));
      final initialImageReads = imageReads;
      final initialArtworkReads = artworkReads;
      for (final offset in [100.0, 300.0, 0.0]) {
        controller.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(find.byType(MediaImage, skipOffstage: false), findsOneWidget);
        expect(geometryChecks, initialChecks);
        expect(imageReads, initialImageReads);
        expect(artworkReads, initialArtworkReads);
      }
      if (sourceKind == 'pending-metadata') {
        expect(imageReads, 0);
        metadata.complete(proxy);
        await tester.pumpAndSettle();
      }
      if (sourceKind == 'pending-refresh') {
        refresh.complete(ImageReadSnapshot(bytes: bytes));
        await tester.pumpAndSettle();
      }
      expect(imageReads, sourceKind == 'empty-artwork' ? 0 : 1);
      if (sourceKind == 'pending-artwork') {
        expect(metadata.isCompleted, isFalse);
        controller.jumpTo(300);
        await tester.pumpAndSettle();
        publishArtwork('b' * 64);
        await tester.pumpAndSettle();
        expect(imageReads, 1);
        expect(geometryChecks, greaterThan(initialChecks));
        controller.jumpTo(0);
        await tester.pumpAndSettle();
        expect(imageReads, 2);
        metadata.complete(proxy);
        await tester.pumpAndSettle();
        expect(imageReads, 2);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final boundary in ['source', 'cache']) {
    testWidgets('$boundary invalidation resumes with current scroll geometry', (
      tester,
    ) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final controller = ScrollController();
      final changes = StreamController<String>.broadcast(sync: true);
      final invalidations = StreamController<void>.broadcast(sync: true);
      addTearDown(controller.dispose);
      addTearDown(changes.close);
      addTearDown(invalidations.close);
      final reads = <bool>[];
      MediaImage.configureImageLoader(
        (request, _) async {
          reads.add(request.isBackground);
          return ImageReadSnapshot(bytes: bytes);
        },
        sourceChanges: changes.stream,
        invalidations: invalidations.stream,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 100,
              child: ListView(
                controller: controller,
                itemExtent: 100,
                scrollCacheExtent: const ScrollCacheExtent.viewport(5),
                children: [
                  MediaImage(
                    source: MediaItemImage(
                      type: 'thumb',
                      path: '',
                      provider: 'builtin',
                      remotelyAccessible: false,
                      proxyId: 'a' * 64,
                    ).getProxyPath()!,
                    fit: BoxFit.cover,
                    fallback: const SizedBox.shrink(),
                  ),
                  for (var index = 0; index < 7; index++)
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, [false]);
      controller.jumpTo(300);
      await tester.pumpAndSettle();
      expect(find.byType(MediaImage, skipOffstage: false), findsOneWidget);
      if (boundary == 'source') {
        changes.add('a' * 64);
      } else {
        invalidations.add(null);
      }
      await tester.pumpAndSettle();
      expect(reads, [false]);
      controller.jumpTo(100);
      await tester.pumpAndSettle();
      expect(reads, [false, true]);
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(reads, [false, true]);
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }

  for (final isDark in [false, true]) {
    for (final hasArtwork in [false, true]) {
      testWidgets(
        'desktop slide placeholder uses neutral color with dark=$isDark artwork=$hasArtwork',
        (tester) async {
          final theme = isDark ? AppTheme.dark() : AppTheme.light();
          MediaImage.configureImageLoader(
            (_, _) async => ImageReadSnapshot(bytes: null),
          );
          final item = Artist.fromJson({
            'item_id': 'one',
            'provider': 'library',
            'name': 'Artist',
            if (hasArtwork)
              'metadata': {
                'images': [
                  {
                    'type': 'thumb',
                    'path': '',
                    'provider': 'builtin',
                    'remotely_accessible': false,
                    'proxy_id': 'a' * 64,
                  },
                ],
              },
          });
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: MediaSlideSectionDesktop<Artist>(
                  title: 'Artists',
                  items: [item],
                  isLoading: false,
                  emptyText: 'Empty',
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byType(MediaImage),
            hasArtwork ? findsNWidgets(2) : findsNothing,
          );
          final placeholder = tester.widget<Icon>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Icon &&
                  widget.icon == Icons.person_outlined &&
                  widget.size == 46,
            ),
          );
          final context = tester.element(
            find.byType(MediaSlideSectionDesktop<Artist>),
          );
          expect(placeholder.color, context.mashinColors.textSecondary);
          expect(placeholder.color, isNot(context.mashinColors.accent));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  testWidgets('unsupported server paths render a placeholder', (tester) async {
    MediaItemImage.configureProxyBaseUrl('https://music.example');
    for (final source in [
      '/server/cover.jpg',
      'https://cdn.example/cover.jpg',
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: source,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      expect(find.text('fallback'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    }
  });

  testWidgets('native image decoding respects the presentation dimensions', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    MediaImage.configureImageLoader(
      (_, _) async => ImageReadSnapshot(bytes: bytes),
    );
    final image = MediaItemImage.fromJson({
      'type': 'thumb',
      'path': '',
      'provider': 'builtin',
      'proxy_id': 'a' * 64,
    });
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: image.getProxyPath(size: 80)!,
          fit: BoxFit.cover,
          cacheWidth: 80,
          cacheHeight: 80,
          fallback: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final provider =
        tester.widget<Image>(find.byType(Image)).image as ResizeImage;
    expect(provider.width, 80);
    expect(provider.height, 80);
    expect(tester.takeException(), isNull);
  });

  // Embedded playlist covers must reach the native loader without being
  // serialized into a second URI during row layout.
  testWidgets('mobile playlist thumbnails reuse the embedded image model', (
    tester,
  ) async {
    final requests = <ImageRequest>[];
    final path = 'data:image/jpeg;base64,${'A' * 131072}';
    final image = MediaItemImage(
      type: 'thumb',
      path: path,
      provider: 'builtin',
      remotelyAccessible: false,
      proxyId: 'a' * 64,
    );
    Future<ImageReadSnapshot> read(ImageRequest request, bool refresh) async {
      requests.add(request);
      return const ImageReadSnapshot();
    }

    Future<void> mount(String id, int size) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaArtwork(
            item: Playlist(
              itemId: id,
              provider: 'library',
              uri: 'library://playlist/$id',
              name: 'Mix',
              isEditable: true,
              metadata: MediaItemMetadata(genres: const [], images: [image]),
            ),
            imageSize: size,
            fallbackIcon: Icons.music_note,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    MediaImage.configureImageLoader(read);
    await mount('first', 80);
    final cover = tester.widget<MediaImage>(find.byType(MediaImage));
    expect(identical(cover.source, path), isTrue);
    expect(requests.single.image, same(image));
    expect(requests.single.ownerUri, 'library://playlist/first');
    expect(requests.single.size, 80);
    await mount('second', 120);
    expect(requests, hasLength(2));
    expect(requests.last.image, same(image));
    expect(requests.last.ownerUri, 'library://playlist/second');
    expect(requests.last.size, 160);
    MediaImage.configureImageLoader(read);
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
    expect(requests.last.ownerUri, 'library://playlist/second');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('persisted inline references retain their native model slot', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final requests = <ImageRequest>[];
    MediaImage.configureImageLoader((request, refresh) async {
      requests.add(request);
      expect(refresh, isFalse);
      return ImageReadSnapshot(bytes: bytes);
    });
    final image = MediaItemImage.fromJson({
      'type': 'thumb',
      'provider': 'builtin',
      'cached_inline': {'owner_uri': 'library://playlist/42', 'position': 1},
    });
    expect(image.path, isEmpty);
    expect(image.proxyId, isNull);
    final source = image.getProxyPath(
      size: 160,
      ownerUri: 'library://playlist/other',
    );
    expect(source, isNotNull);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: source!,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      bytes,
    );
    expect(requests, hasLength(1));
    expect(
      requests.single.image.cachedInline!.ownerUri,
      'library://playlist/42',
    );
    expect(requests.single.image.cachedInline!.position, 1);
    expect((requests.single.toJson()['image'] as Map)['cached_inline'], {
      'owner_uri': 'library://playlist/42',
      'position': 1,
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'remounted images reuse bytes immediately while native validation is pending',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final pending = Completer<ImageReadSnapshot>();
      var reads = 0;
      MediaImage.configureImageLoader((request, refresh) async {
        reads++;
        return reads == 1 ? ImageReadSnapshot(bytes: bytes) : pending.future;
      });
      final source = MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'builtin',
        remotelyAccessible: false,
        proxyId: 'a' * 64,
      ).getProxyPath()!;
      Widget image() => MaterialApp(
        home: MediaImage(
          source: source,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      );
      await tester.pumpWidget(image());
      await tester.pumpAndSettle();
      final original =
          tester.widget<Image>(find.byType(Image)).image as MemoryImage;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(image());
      expect(find.byType(Image), findsOneWidget);
      expect(reads, 2);
      final restored =
          tester.widget<Image>(find.byType(Image)).image as MemoryImage;
      expect(restored.bytes, same(original.bytes));
      pending.complete(ImageReadSnapshot(bytes: Uint8List.fromList(bytes)));
      await tester.pumpAndSettle();
      final validated =
          tester.widget<Image>(find.byType(Image)).image as MemoryImage;
      expect(validated.bytes, same(original.bytes));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'proxy presentation survives transport changes but isolates sizes',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final pending = Completer<ImageReadSnapshot>();
      final requests = <ImageRequest>[];
      MediaImage.configureImageLoader((request, refresh) async {
        requests.add(request);
        return requests.length == 1
            ? ImageReadSnapshot(bytes: bytes)
            : pending.future;
      });
      Widget image(String path, int size) => MaterialApp(
        home: MediaImage(
          source: MediaItemImage(
            type: 'thumb',
            path: path,
            provider: 'builtin',
            remotelyAccessible: false,
            proxyId: 'a' * 64,
          ).getProxyPath(size: size)!,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      );
      await tester.pumpWidget(image('old-path', 40));
      await tester.pumpAndSettle();
      final original =
          tester.widget<Image>(find.byType(Image)).image as MemoryImage;
      await tester.pumpWidget(image('updated-path', 40));
      expect(find.text('fallback'), findsNothing);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        same(original.bytes),
      );
      expect(requests, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(image('new-path', 40));
      expect(find.byType(Image), findsOneWidget);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        same(original.bytes),
      );
      expect(requests, hasLength(3));
      expect(requests.last.image.path, 'new-path');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(image('new-path', 512));
      expect(find.text('fallback'), findsOneWidget);
      expect(requests, hasLength(4));
      expect(requests.last.size, 512);
      pending.complete(ImageReadSnapshot(bytes: bytes));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('retained images have no entry limit within the byte budget', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final pending = Completer<ImageReadSnapshot>();
    var isBlocked = false;
    MediaImage.configureImageLoader(
      (request, refresh) async => isBlocked
          ? pending.future
          : ImageReadSnapshot(bytes: Uint8List.fromList(bytes)),
    );
    Widget image(int index) => MaterialApp(
      home: MediaImage(
        source: MediaItemImage(
          type: 'thumb',
          path: '',
          provider: 'builtin',
          remotelyAccessible: false,
          proxyId: index.toRadixString(16).padLeft(64, '0'),
        ).getProxyPath()!,
        fit: BoxFit.cover,
        fallback: const Text('fallback'),
      ),
    );
    for (var index = 0; index < 256; index++) {
      await tester.pumpWidget(image(index));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(image(0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(image(256));
    await tester.pumpAndSettle();
    isBlocked = true;
    await tester.pumpWidget(image(1));
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpWidget(image(0));
    expect(find.byType(Image), findsOneWidget);
    pending.complete(ImageReadSnapshot(bytes: bytes));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('retained image bytes stay within the presentation byte budget', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final padded = Uint8List(16 * 1024 * 1024 + bytes.length)
      ..setRange(0, bytes.length, bytes);
    final pending = Completer<ImageReadSnapshot>();
    var isBlocked = false;
    MediaImage.configureImageLoader(
      (request, refresh) async => isBlocked
          ? pending.future
          : ImageReadSnapshot(bytes: Uint8List.fromList(padded)),
    );
    Widget image(int index) => MaterialApp(
      home: MediaImage(
        source: MediaItemImage(
          type: 'thumb',
          path: '',
          provider: 'builtin',
          remotelyAccessible: false,
          proxyId: index.toRadixString(16).padLeft(64, '0'),
        ).getProxyPath()!,
        fit: BoxFit.cover,
        fallback: const Text('fallback'),
      ),
    );
    for (var index = 0; index < 8; index++) {
      await tester.pumpWidget(image(index));
      await tester.pumpAndSettle();
    }
    isBlocked = true;
    await tester.pumpWidget(image(0));
    expect(find.text('fallback'), findsOneWidget);
    await tester.pumpWidget(image(1));
    expect(find.byType(Image), findsOneWidget);
    pending.complete(ImageReadSnapshot(bytes: bytes));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a source change retires all its retained sizes and preserves other covers',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final pending = Completer<ImageReadSnapshot>();
      final changes = StreamController<String>.broadcast(sync: true);
      addTearDown(changes.close);
      var isBlocked = false;
      MediaImage.configureImageLoader(
        (_, _) async =>
            isBlocked ? pending.future : ImageReadSnapshot(bytes: bytes),
        sourceChanges: changes.stream,
      );
      final changed = 'a' * 64;
      final other = 'b' * 64;
      Widget covers() => MaterialApp(
        home: Row(
          children: [
            for (final (proxyId, size) in [
              (changed, 80),
              (changed, 256),
              (other, 80),
            ])
              Expanded(
                child: MediaImage(
                  source: MediaItemImage(
                    type: 'thumb',
                    path: '',
                    provider: 'library',
                    remotelyAccessible: false,
                    proxyId: proxyId,
                  ).getProxyPath(size: size)!,
                  fit: BoxFit.cover,
                  fallback: Text('Missing $size'),
                ),
              ),
          ],
        ),
      );
      await tester.pumpWidget(covers());
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNWidgets(3));
      await tester.pumpWidget(const SizedBox());
      isBlocked = true;
      changes.add(changed);
      changes.add(changed);
      await tester.pumpWidget(covers());
      expect(find.text('Missing 80'), findsOneWidget);
      expect(find.text('Missing 256'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      pending.complete(ImageReadSnapshot(bytes: bytes));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNWidgets(3));
    },
  );

  testWidgets(
    'source invalidation discards retained bytes even without a visible subscriber',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final pending = Completer<ImageReadSnapshot>();
      final changes = StreamController<String>.broadcast(sync: true);
      var reads = 0;
      MediaImage.configureImageLoader((request, refresh) async {
        reads++;
        return reads == 1 ? ImageReadSnapshot(bytes: bytes) : pending.future;
      }, sourceChanges: changes.stream);
      final proxyId = 'a' * 64;
      final source = MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'builtin',
        remotelyAccessible: false,
        proxyId: proxyId,
      ).getProxyPath()!;
      Widget image() => MaterialApp(
        home: MediaImage(
          source: source,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      );
      await tester.pumpWidget(image());
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      changes.add(proxyId);
      await tester.pumpWidget(image());
      expect(find.text('fallback'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      pending.complete(ImageReadSnapshot(bytes: bytes));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await changes.close();
    },
  );

  testWidgets(
    'image cache clearing reloads the same source and rejects late refresh',
    (tester) async {
      final original = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final replacement = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final pending = Completer<ImageReadSnapshot>();
      final invalidations = StreamController<void>.broadcast(sync: true);
      final requests = <bool>[];
      MediaImage.configureImageLoader((request, refresh) async {
        requests.add(refresh);
        if (refresh) return pending.future;
        return requests.length == 1
            ? ImageReadSnapshot(bytes: original, hasRefresh: true)
            : ImageReadSnapshot(bytes: replacement);
      }, invalidations: invalidations.stream);
      final source = const MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'builtin',
        remotelyAccessible: false,
        proxyId:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      ).getProxyPath()!;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: source,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      await tester.pump();
      expect(requests, [false, true]);
      invalidations.add(null);
      await tester.pumpAndSettle();
      expect(requests, [false, true, false]);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        replacement,
      );
      pending.complete(ImageReadSnapshot(bytes: original));
      await tester.pumpAndSettle();
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        replacement,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await invalidations.close();
    },
  );

  testWidgets(
    'proxy source notifications reload only matching visible images',
    (tester) async {
      final original = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final replacement = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final changes = StreamController<String>.broadcast(sync: true);
      final pending = Completer<ImageReadSnapshot>();
      final reads = <String>[];
      MediaImage.configureImageLoader((request, refresh) async {
        final proxyId = request.image.proxyId!;
        reads.add(proxyId);
        if (reads.length > 2) return pending.future;
        return ImageReadSnapshot(bytes: original);
      }, sourceChanges: changes.stream);
      String source(String proxyId) => MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'builtin',
        remotelyAccessible: false,
        proxyId: proxyId,
      ).getProxyPath()!;
      final first = 'a' * 64;
      final other = 'b' * 64;
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: [
              MediaImage(
                source: source(first),
                fit: BoxFit.cover,
                fallback: const Text('first'),
              ),
              MediaImage(
                source: source(other),
                fit: BoxFit.cover,
                fallback: const Text('other'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      changes.add(first);
      await tester.pump();
      expect(reads, [first, other, first]);
      expect(
        (tester.widgetList<Image>(find.byType(Image)).first.image
                as MemoryImage)
            .bytes,
        original,
      );
      pending.complete(ImageReadSnapshot(bytes: replacement));
      await tester.pumpAndSettle();
      final displayed = tester.widgetList<Image>(find.byType(Image)).toList();
      expect((displayed.first.image as MemoryImage).bytes, replacement);
      expect((displayed.last.image as MemoryImage).bytes, original);
      await tester.pumpWidget(const SizedBox.shrink());
      await changes.close();
    },
  );

  testWidgets('remounted inline slots retain bytes across content revisions', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final pending = Completer<ImageReadSnapshot>();
    final requests = <ImageRequest>[];
    MediaImage.configureImageLoader((request, refresh) async {
      requests.add(request);
      return requests.length == 1
          ? ImageReadSnapshot(bytes: bytes)
          : pending.future;
    });
    Widget image(String hash, {String owner = 'library://playlist/42'}) =>
        MaterialApp(
          home: MediaImage(
            source: MediaItemImage(
              type: 'thumb',
              path: '',
              provider: 'builtin',
              remotelyAccessible: false,
              cachedInline: CachedInlineImage(
                ownerUri: owner,
                position: 0,
                contentHash: hash,
              ),
            ).getProxyPath(size: 160, ownerUri: owner)!,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        );
    await tester.pumpWidget(image('old-content'));
    await tester.pumpAndSettle();
    final original =
        tester.widget<Image>(find.byType(Image)).image as MemoryImage;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(image('new-content'));
    expect(find.text('fallback'), findsNothing);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      same(original.bytes),
    );
    expect(requests, hasLength(2));
    expect(requests.last.image.cachedInline!.contentHash, 'new-content');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      image('new-content', owner: 'library://playlist/43'),
    );
    expect(find.text('fallback'), findsOneWidget);
    pending.complete(ImageReadSnapshot(bytes: bytes));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('same-slot content changes reload visible native images', (
    tester,
  ) async {
    final original = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final replacement = (await tester.runAsync(() => bitmap(Colors.green)))!;
    final pending = Completer<ImageReadSnapshot>();
    final hashes = <String?>[];
    MediaImage.configureImageLoader((request, refresh) async {
      expect(refresh, isFalse);
      final hash = request.image.cachedInline!.contentHash;
      hashes.add(hash);
      if (hash == 'failed-content') {
        return const ImageReadSnapshot(cacheError: 'synthetic read failure');
      }
      return hash == 'new-content'
          ? pending.future
          : ImageReadSnapshot(bytes: original);
    });
    String source(String hash) => MediaItemImage.fromJson({
      'type': 'thumb',
      'provider': 'builtin',
      'proxy_id': 'a' * 64,
      'cached_inline': {
        'owner_uri': 'library://playlist/42',
        'position': 0,
        'content_hash': hash,
      },
    }).getProxyPath(size: 160, ownerUri: 'library://playlist/42')!;
    Widget image(String hash) => MaterialApp(
      home: MediaImage(
        source: source(hash),
        fit: BoxFit.cover,
        fallback: const Text('fallback'),
      ),
    );
    await tester.pumpWidget(image('old-content'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(image('old-content'));
    await tester.pumpAndSettle();
    expect(hashes, ['old-content']);
    await tester.pumpWidget(image('new-content'));
    await tester.pump();
    expect(hashes, ['old-content', 'new-content']);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      original,
    );
    pending.complete(ImageReadSnapshot(bytes: replacement));
    await tester.pumpAndSettle();
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      replacement,
    );
    await tester.pumpWidget(image('failed-content'));
    await tester.pumpAndSettle();
    expect(hashes, ['old-content', 'new-content', 'failed-content']);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      replacement,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('local native bytes precede refresh and retain their variant', (
    tester,
  ) async {
    MediaItemImage.configureProxyBaseUrl('https://music.example');
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final updated = (await tester.runAsync(() => bitmap(Colors.green)))!;
    final pending = Completer<ImageReadSnapshot>();
    final requests = <ImageRequest>[];
    MediaImage.configureImageLoader((request, refresh) async {
      requests.add(request);
      return refresh
          ? pending.future
          : ImageReadSnapshot(bytes: bytes, hasRefresh: true);
    });
    final source = const MediaItemImage(
      type: 'thumb',
      path: 'server/path',
      provider: 'builtin',
      remotelyAccessible: false,
      proxyId:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    ).getProxyPath(size: 160, ownerUri: 'library://album/7')!;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: source,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      ),
    );
    await tester.pump();
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      bytes,
    );
    expect(requests, hasLength(2));
    expect(requests.first.size, 160);
    expect(requests.first.ownerUri, 'library://album/7');
    pending.complete(ImageReadSnapshot(bytes: updated));
    await tester.pumpAndSettle();
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      updated,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('inline SVG and data URI icons remain renderable', (
    tester,
  ) async {
    const svg =
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="red"/></svg>';
    for (final source in [
      svg,
      Uri.dataFromString(svg, mimeType: 'image/svg+xml').toString(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: source,
            fit: BoxFit.contain,
            fallback: const Text('fallback'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(find.text('fallback'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  Artist artist() => Artist.fromJson({
    'item_id': 'one',
    'provider': 'library',
    'name': 'Artist',
    'provider_mappings': [
      {
        'provider_domain': 'source',
        'provider_instance': 'source--one',
        'item_id': 'other',
      },
    ],
  });

  test('missing artwork sources follow the item, size and session', () {
    MediaImage.configureArtworkLoader((_) async => null);
    final item = artist();
    final source = item.imageUriForSize(80)!;
    expect(item.imageUriForSize(80), same(source));
    expect(item.imageUriForSize(256), isNot(source));
    expect(artist().imageUriForSize(80), isNot(same(source)));
    MediaImage.configureArtworkLoader((_) async => null);
    expect(item.imageUriForSize(80), isNot(source));
  });

  testWidgets('resolved artwork survives remount while metadata is pending', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final pending = Completer<MediaItemImage?>();
    var reads = 0;
    MediaImage.configureArtworkLoader((_) async {
      reads++;
      if (reads > 1) return pending.future;
      return MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'source',
        remotelyAccessible: false,
        proxyId: 'a' * 64,
      );
    });
    MediaImage.configureImageLoader(
      (_, _) async => ImageReadSnapshot(bytes: bytes),
    );
    final source = artist().imageUriForSize(256)!;
    Widget image() => MaterialApp(
      home: MediaImage(
        source: source,
        fit: BoxFit.cover,
        fallback: const Text('fallback'),
      ),
    );
    await tester.pumpWidget(image());
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(image());
    expect(reads, 2);
    expect(find.text('fallback'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('fallback'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('artwork identity survives metadata revisions and remounts', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final pending = Completer<MediaItemImage?>();
    final requests = <String>[];
    MediaImage.configureArtworkLoader((item) async {
      requests.add(item.name);
      if (requests.length > 1) return pending.future;
      return MediaItemImage(
        type: 'thumb',
        path: '',
        provider: 'source',
        remotelyAccessible: false,
        proxyId: 'a' * 64,
      );
    });
    MediaImage.configureImageLoader(
      (_, _) async => ImageReadSnapshot(bytes: bytes),
    );
    Widget image(String name, {String itemId = 'one'}) => MaterialApp(
      home: MediaImage(
        source: Artist.fromJson({
          'item_id': itemId,
          'provider': 'library',
          'name': name,
          'provider_mappings': [
            {
              'provider_domain': 'source',
              'provider_instance': 'source--one',
              'item_id': 'other',
            },
          ],
        }).imageUriForSize(256)!,
        fit: BoxFit.cover,
        fallback: const Text('fallback'),
      ),
    );
    await tester.pumpWidget(image('Original'));
    await tester.pumpAndSettle();
    final original =
        tester.widget<Image>(find.byType(Image)).image as MemoryImage;
    await tester.pumpWidget(image('Updated'));
    expect(find.text('fallback'), findsNothing);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      same(original.bytes),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(image('Remounted'));
    expect(find.text('fallback'), findsNothing);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      same(original.bytes),
    );
    expect(requests, ['Original', 'Updated', 'Remounted']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(image('Different', itemId: 'two'));
    expect(find.text('fallback'), findsOneWidget);
    pending.complete(null);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only a rendered image requests missing artwork', (tester) async {
    MediaItemImage.configureProxyBaseUrl('https://music.example');
    final pending = Completer<MediaItemImage?>();
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    MediaImage.configureImageLoader(
      (_, _) async => ImageReadSnapshot(bytes: bytes),
    );
    var requests = 0;
    MediaImage.configureArtworkLoader((_) {
      requests++;
      return pending.future;
    });
    final source = artist().imageUriForSize(256)!;
    expect(requests, 0);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: source,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      ),
    );
    expect(requests, 1);
    expect(find.text('fallback'), findsOneWidget);
    pending.complete(
      const MediaItemImage(
        type: 'thumb',
        path: 'https://example.test/cover.png',
        provider: 'source',
        remotelyAccessible: true,
        proxyId: 'observed-cover',
      ),
    );
    await tester.pump();
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as MemoryImage).bytes, bytes);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cached mapping artwork starts bytes before metadata refresh', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final metadata = Completer<MediaItemImage?>();
    final updates = StreamController<CatalogUpdate>.broadcast(sync: true);
    final requests = <ImageRequest>[];
    MediaImage.configureArtworkLoader(
      (_) => metadata.future,
      catalogUpdates: updates.stream,
    );
    MediaImage.configureImageLoader((request, _) async {
      requests.add(request);
      return ImageReadSnapshot(bytes: bytes);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: artist().imageUriForSize(256)!,
          fit: BoxFit.cover,
          fallback: const Text('fallback'),
        ),
      ),
    );
    final mapped = Artist.fromJson({
      'item_id': 'other',
      'provider': 'source--one',
      'name': 'Mapped',
      'metadata': {
        'images': [
          {
            'type': 'thumb',
            'provider': 'source',
            'path': 'cached',
            'proxy_id': 'a' * 64,
          },
        ],
      },
    });
    updates.add(
      CatalogUpdate(
        kind: CatalogQueryKind.providerItem,
        itemId: 'other',
        provider: 'unrelated',
        mediaType: MediaType.artist,
        item: mapped,
      ),
    );
    await tester.pump();
    expect(requests, isEmpty);
    updates.add(
      CatalogUpdate(
        kind: CatalogQueryKind.providerItem,
        itemId: 'other',
        provider: 'source--one',
        mediaType: MediaType.artist,
        item: mapped,
      ),
    );
    await tester.pump();
    expect(metadata.isCompleted, isFalse);
    expect(requests, hasLength(1));
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      bytes,
    );
    metadata.completeError(StateError('offline refresh'));
    await tester.pump();
    expect(
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
      bytes,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await updates.close();
  });

  testWidgets('disposed image rejects late artwork', (tester) async {
    final pending = Completer<MediaItemImage?>();
    MediaImage.configureArtworkLoader((_) => pending.future);
    final source = artist().imageUriForSize(256)!;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: source,
          fit: BoxFit.cover,
          fallback: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(
      const MediaItemImage(
        type: 'thumb',
        path: 'https://example.test/late.png',
        provider: 'source',
        remotelyAccessible: true,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mapping revisions cancel old bytes and confirmed emptiness removes artwork',
    (tester) async {
      final red = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final green = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final metadata = Completer<MediaItemImage?>();
      final updates = StreamController<CatalogUpdate>.broadcast(sync: true);
      final changes = StreamController<CatalogReadChange>.broadcast(sync: true);
      MediaImage.configureArtworkLoader(
        (_) => metadata.future,
        catalogUpdates: updates.stream,
        catalogReadChanges: changes.stream,
      );
      final reads = <String>[];
      var canceled = 0;
      MediaImage.configureImageLoader((request, refresh) {
        if (refresh) {
          return CoreQueryScope.current!.execute(
            () => Completer<ImageReadSnapshot>().future,
            onCancel: () {
              canceled++;
            },
          );
        }
        reads.add(request.image.path);
        return Future.value(
          ImageReadSnapshot(
            bytes: request.image.path == 'first' ? red : green,
            hasRefresh: true,
          ),
        );
      });
      final item = Artist.fromJson({
        'item_id': 'one',
        'provider': 'library',
        'name': 'Artist',
        'provider_mappings': [
          {
            'provider_domain': 'source',
            'provider_instance': 'source--one',
            'item_id': 'first',
          },
          {
            'provider_domain': 'source',
            'provider_instance': 'source--one',
            'item_id': 'second',
          },
        ],
      });
      void publish(String id, {bool hasImage = true}) => updates.add(
        CatalogUpdate(
          kind: CatalogQueryKind.providerItem,
          itemId: id,
          provider: 'source--one',
          mediaType: MediaType.artist,
          item: Artist.fromJson({
            'item_id': id,
            'provider': 'source--one',
            'name': id,
            'metadata': {
              'images': [
                if (hasImage)
                  {
                    'type': 'thumb',
                    'provider': 'source',
                    'path': id,
                    'proxy_id': (id == 'first' ? 'a' : 'b') * 64,
                  },
              ],
            },
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: item.imageUriForSize(256)!,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      publish('second');
      await tester.pump();
      expect(reads, ['second']);
      publish('first');
      await tester.pump();
      expect(reads, ['second', 'first']);
      expect(canceled, 1);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        red,
      );
      publish('first');
      await tester.pump();
      expect(reads, hasLength(2));
      publish('first', hasImage: false);
      await tester.pump();
      expect(reads, hasLength(2));
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        red,
      );
      void confirm(String id, CatalogReadKnowledge knowledge) => changes.add(
        CatalogReadChange(
          kind: CatalogQueryKind.providerItem,
          phase: CatalogLoadPhase.refreshing,
          knowledge: knowledge,
          freshness: CatalogFreshness.stale,
          itemId: id,
          provider: 'source--one',
          mediaType: MediaType.artist,
        ),
      );
      confirm('first', CatalogReadKnowledge.partial);
      await tester.pump();
      expect(reads, hasLength(2));
      confirm('first', CatalogReadKnowledge.observedResponse);
      await tester.pump();
      expect(reads, ['second', 'first', 'second']);
      expect(canceled, 2);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        green,
      );
      publish('second', hasImage: false);
      confirm('second', CatalogReadKnowledge.observedResponse);
      await tester.pump();
      expect(canceled, 3);
      expect(find.byType(Image), findsNothing);
      expect(find.text('fallback'), findsOneWidget);
      metadata.complete(null);
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await updates.close();
      await changes.close();
    },
  );

  testWidgets(
    'image-less early mapping does not hide a successful terminal artwork',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final metadata = Completer<MediaItemImage?>();
      final updates = StreamController<CatalogUpdate>.broadcast(sync: true);
      MediaImage.configureArtworkLoader(
        (_) => metadata.future,
        catalogUpdates: updates.stream,
      );
      MediaImage.configureImageLoader(
        (_, _) async => ImageReadSnapshot(bytes: bytes),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: artist().imageUriForSize(256)!,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      updates.add(
        CatalogUpdate(
          kind: CatalogQueryKind.providerItem,
          itemId: 'other',
          provider: 'source--one',
          mediaType: MediaType.artist,
          item: Artist.fromJson({
            'item_id': 'other',
            'provider': 'source--one',
            'name': 'Empty',
          }),
        ),
      );
      await tester.pump();
      expect(find.text('fallback'), findsOneWidget);
      metadata.complete(
        const MediaItemImage(
          type: 'thumb',
          provider: 'source',
          path: 'cover',
          remotelyAccessible: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        bytes,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await updates.close();
    },
  );

  testWidgets('hidden images do not subscribe until visible', (tester) async {
    var requests = 0;
    MediaImage.configureArtworkLoader((_) async {
      requests++;
      return null;
    });
    final source = artist().imageUriForSize(256)!;
    Widget image(bool isVisible) => MaterialApp(
      home: TickerMode(
        enabled: isVisible,
        child: MediaImage(
          source: source,
          fit: BoxFit.cover,
          fallback: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpWidget(image(false));
    expect(requests, 0);
    await tester.pumpWidget(image(true));
    await tester.pump();
    expect(requests, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final boundary in ['hide', 'dispose', 'invalidate']) {
    testWidgets('early artwork and byte owners retire at $boundary', (
      tester,
    ) async {
      final red = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final green = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final updates = StreamController<CatalogUpdate>.broadcast(sync: true);
      final changes = StreamController<CatalogReadChange>.broadcast(sync: true);
      final metadata = <Completer<MediaItemImage?>>[];
      final lateBytes = Completer<ImageReadSnapshot>();
      var metadataCanceled = 0;
      var imageCanceled = 0;
      MediaImage.configureArtworkLoader(
        (_) {
          final pending = Completer<MediaItemImage?>();
          metadata.add(pending);
          return CoreQueryScope.current!.execute(
            () => pending.future,
            onCancel: () {
              metadataCanceled++;
            },
          );
        },
        catalogUpdates: updates.stream,
        catalogReadChanges: changes.stream,
      );
      MediaImage.configureImageLoader((request, refresh) {
        if (refresh) {
          return CoreQueryScope.current!.execute(
            () => lateBytes.future,
            onCancel: () {
              imageCanceled++;
            },
          );
        }
        return Future.value(
          ImageReadSnapshot(
            bytes: request.image.path == 'cached' ? red : green,
            hasRefresh: request.image.path == 'cached',
          ),
        );
      });
      final source = artist().imageUriForSize(256)!;
      Widget image(bool isVisible) => MaterialApp(
        home: TickerMode(
          enabled: isVisible,
          child: MediaImage(
            source: source,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      void publish(String path) => updates.add(
        CatalogUpdate(
          kind: CatalogQueryKind.providerItem,
          itemId: 'other',
          provider: 'source--one',
          mediaType: MediaType.artist,
          item: Artist.fromJson({
            'item_id': 'other',
            'provider': 'source--one',
            'name': 'Artist',
            'metadata': {
              'images': [
                {'type': 'thumb', 'provider': 'source', 'path': path},
              ],
            },
          }),
        ),
      );
      await tester.pumpWidget(image(true));
      publish('cached');
      await tester.pumpAndSettle();
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        red,
      );
      if (boundary == 'hide') {
        await tester.pumpWidget(image(false));
      } else if (boundary == 'dispose') {
        await tester.pumpWidget(const SizedBox.shrink());
      } else {
        changes.add(
          const CatalogReadChange(
            kind: CatalogQueryKind.providerItem,
            phase: CatalogLoadPhase.invalidated,
            knowledge: CatalogReadKnowledge.unknown,
            freshness: CatalogFreshness.unknown,
            itemId: 'other',
            provider: 'source--one',
            mediaType: MediaType.artist,
          ),
        );
      }
      await tester.pump();
      expect(metadataCanceled, 1);
      expect(imageCanceled, 1);
      if (boundary != 'invalidate') {
        expect(updates.hasListener, isFalse);
        expect(changes.hasListener, isFalse);
      }
      if (boundary == 'hide') {
        await tester.pumpWidget(image(true));
        await tester.pump();
      }
      if (boundary != 'dispose') {
        expect(metadata, hasLength(2));
        publish('fresh');
        await tester.pumpAndSettle();
        expect(
          (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
          green,
        );
      }
      metadata.first.complete(
        const MediaItemImage(
          type: 'thumb',
          provider: 'source',
          path: 'late',
          remotelyAccessible: false,
        ),
      );
      lateBytes.complete(ImageReadSnapshot(bytes: red));
      await tester.pumpAndSettle();
      if (boundary != 'dispose') {
        expect(
          (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
          green,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(updates.hasListener, isFalse);
      expect(changes.hasListener, isFalse);
      expect(tester.takeException(), isNull);
      await updates.close();
      await changes.close();
    });
  }

  testWidgets(
    'refresh failure preserves local bytes and old sessions cannot replace them',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final pending = Completer<ImageReadSnapshot>();
      MediaImage.configureImageLoader(
        (_, refresh) async => refresh
            ? pending.future
            : ImageReadSnapshot(bytes: bytes, hasRefresh: true),
      );
      final source = const MediaItemImage(
        type: 'thumb',
        path: 'data:image/png;base64,unused',
        provider: 'builtin',
        remotelyAccessible: false,
      ).getProxyPath(ownerUri: 'library://album/7')!;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: source,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      await tester.pump();
      pending.completeError(StateError('refresh failed'));
      await tester.pump();
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        bytes,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());

      final late = Completer<ImageReadSnapshot>();
      MediaImage.configureImageLoader((_, _) => late.future);
      final oldSource = const MediaItemImage(
        type: 'thumb',
        path: '<svg/>',
        provider: 'builtin',
        remotelyAccessible: false,
      ).getProxyPath()!;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: oldSource,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      MediaImage.configureImageLoader(
        (_, _) async => const ImageReadSnapshot(),
      );
      late.complete(ImageReadSnapshot(bytes: bytes));
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final hasRefresh in [false, true]) {
    testWidgets(
      'back navigation retains images without repeating local reads, refresh=$hasRefresh',
      (tester) async {
        final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
        final navigator = GlobalKey<NavigatorState>();
        var localReads = 0;
        var refreshReads = 0;
        var canceled = 0;
        MediaImage.configureImageLoader((request, refresh) {
          if (!refresh) {
            localReads++;
            return Future.value(
              ImageReadSnapshot(bytes: bytes, hasRefresh: hasRefresh),
            );
          }
          refreshReads++;
          return CoreQueryScope.current!.execute(
            () => Completer<ImageReadSnapshot>().future,
            onCancel: () => canceled++,
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            navigatorObservers: [detailPageRouteObserver],
            home: MediaImage(
              source: MediaItemImage(
                type: 'thumb',
                path: '',
                provider: 'builtin',
                remotelyAccessible: false,
                proxyId: 'a' * 64,
              ).getProxyPath()!,
              fit: BoxFit.cover,
              fallback: const Text('fallback'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final original =
            tester.widget<Image>(find.byType(Image)).image as MemoryImage;
        await tester.runAsync(
          () =>
              precacheImage(original, tester.element(find.byType(MediaImage))),
        );
        await tester.pump();
        expect(localReads, 1);
        expect(refreshReads, hasRefresh ? 1 : 0);
        for (var visit = 1; visit <= 2; visit++) {
          unawaited(
            navigator.currentState!.push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('Detail')),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(canceled, hasRefresh ? visit : 0);
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
          expect(find.text('fallback'), findsNothing);
          expect(
            (tester.widget<Image>(find.byType(Image)).image as MemoryImage)
                .bytes,
            same(original.bytes),
          );
          expect(localReads, 1);
          expect(refreshReads, hasRefresh ? visit + 1 : 0);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        expect(canceled, hasRefresh ? 3 : 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'hidden refresh cancels only its subscriber and resumes on visibility',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      var started = 0;
      var canceled = 0;
      MediaImage.configureImageLoader((_, refresh) {
        if (!refresh) {
          return Future.value(
            ImageReadSnapshot(bytes: bytes, hasRefresh: true),
          );
        }
        started++;
        return CoreQueryScope.current!.execute(
          () => Completer<ImageReadSnapshot>().future,
          onCancel: () {
            canceled++;
          },
        );
      });
      final source = const MediaItemImage(
        type: 'thumb',
        path: '<svg/>',
        provider: 'builtin',
        remotelyAccessible: false,
      ).getProxyPath(ownerUri: 'library://album/7')!;
      Widget image(bool visible) => MaterialApp(
        home: TickerMode(
          enabled: visible,
          child: MediaImage(
            source: source,
            fit: BoxFit.cover,
            fallback: const Text('fallback'),
          ),
        ),
      );
      await tester.pumpWidget(image(true));
      await tester.pump();
      expect(started, 1);
      await tester.pumpWidget(image(false));
      expect(canceled, 1);
      await tester.pumpWidget(image(true));
      await tester.pump();
      expect(started, 2);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(canceled, 2);
      expect(tester.takeException(), isNull);
    },
  );

  test('embedded base64 covers cross the native boundary unchanged', () {
    final path = 'data:image/jpeg;charset=binary;base64,${'A' * 131072}';
    final request = ImageRequest(
      image: MediaItemImage(
        type: 'thumb',
        provider: 'builtin',
        path: path,
        remotelyAccessible: false,
      ),
    );
    final wire = request.toJson()['image'] as Map<String, Object?>;
    expect(identical(wire['path'], path), isTrue);
  });

  test(
    'percent-encoded inline content crosses the native boundary as base64',
    () {
      const svg = '<svg xmlns="http://www.w3.org/2000/svg"/>';
      final request = ImageRequest(
        image: MediaItemImage(
          type: 'thumb',
          provider: 'builtin',
          path: Uri.dataFromString(svg, mimeType: 'image/svg+xml').toString(),
          remotelyAccessible: false,
        ),
      );
      final wire = request.toJson()['image'] as Map<String, Object?>;
      final uri = UriData.parse(wire['path']! as String);
      expect(uri.isBase64, isTrue);
      expect(uri.contentAsString(), svg);
      expect(
        ImageReadSnapshot.fromJson({
          'bytes': null,
          'cacheError': 'read-only',
          'hasRefresh': false,
        }).cacheError,
        'read-only',
      );
    },
  );

  testWidgets('adjacent playlist covers retain their embedded source', (
    tester,
  ) async {
    final requests = <ImageRequest>[];
    MediaImage.configureImageLoader((request, _) async {
      requests.add(request);
      return const ImageReadSnapshot();
    });
    final image = MediaItemImage(
      type: 'thumb',
      path: 'data:image/jpeg;base64,${'A' * 131072}',
      provider: 'builtin',
      remotelyAccessible: false,
    );
    final playlist = Playlist(
      itemId: '44',
      provider: 'library',
      name: 'Mix',
      uri: 'library://playlist/44',
      isEditable: true,
      metadata: MediaItemMetadata(genres: const [], images: [image]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaPageImagePreload(
          items: [playlist, playlist, playlist],
          pageStart: 1,
          pageSize: 1,
          imageSize: 256,
          child: const SizedBox.square(dimension: 80),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final request = requests.single;
    expect(request.image, same(image));
    expect(request.ownerUri, playlist.uri);
    expect(request.isBackground, isTrue);
    expect(request.size, 256);
  });

  testWidgets(
    'neighbor pages preload only adjacent images and cancel refreshes',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final requests = <ImageRequest>[];
      var canceled = 0;
      MediaImage.configureImageLoader((request, refresh) {
        if (refresh) {
          return CoreQueryScope.current!.execute(
            () => Completer<ImageReadSnapshot>().future,
            onCancel: () => canceled++,
          );
        }
        requests.add(request);
        return Future.value(ImageReadSnapshot(bytes: bytes, hasRefresh: true));
      });
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(
          domain: 'spotify',
          iconImages: ['default'],
          raw: {},
        ),
      );
      final items = List.generate(
        8,
        (index) => Artist.fromJson({
          'item_id': '$index',
          'provider': 'spotify--one',
          'name': 'Artist $index',
          'metadata': {
            'images': [
              {
                'type': 'thumb',
                'path': '',
                'provider': 'spotify',
                'remotely_accessible': false,
                'proxy_id': index.toRadixString(16).padLeft(64, '0'),
              },
            ],
          },
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaPageImagePreload(
              items: items,
              pageStart: 2,
              pageSize: 2,
              imageSize: 256,
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, hasLength(5));
      expect(requests.every((request) => request.isBackground), isTrue);
      expect(
        requests
            .where((request) => request.providerIconRole == null)
            .map((request) => request.image.proxyId)
            .toSet(),
        {
          for (final index in [0, 1, 4, 5])
            index.toRadixString(16).padLeft(64, '0'),
        },
      );
      expect(
        requests
            .where((request) => request.providerIconRole == null)
            .every((request) => request.size == 256),
        isTrue,
      );
      expect(canceled, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(canceled, 5);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Column(
              children: [
                MediaImage(
                  source: items[4].imageUriForSize(256)!,
                  fit: BoxFit.cover,
                  fallback: const Text('fallback'),
                ),
                const MediaProviderIcon(
                  providerId: 'spotify--one',
                  providerLabel: 'Spotify',
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('fallback'), findsNothing);
      expect(find.byIcon(Icons.radio_button_checked_outlined), findsNothing);
      expect(find.byType(Image), findsNWidgets(2));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(canceled, 7);
    },
  );

  for (final section in ['list', 'row', 'table']) {
    testWidgets('desktop $section fades with prepared adjacent artwork', (
      tester,
    ) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final requests = <ImageRequest>[];
      MediaImage.configureImageLoader((request, _) async {
        requests.add(request);
        return ImageReadSnapshot(bytes: bytes);
      });
      final bridge = _UnusedCoreBridge();
      final events = MashinCoreBridgeEvents(coreBridge: bridge);
      addTearDown(events.dispose);
      final pageSize = switch (section) {
        'list' => 6,
        'row' => 5,
        _ => 3,
      };
      String proxy(int index) => index.toRadixString(16).padLeft(64, '0');
      final tracks = List.generate(
        pageSize * 2 + 1,
        (index) => Track(
          itemId: '$index',
          provider: 'library',
          name: 'Song $index',
          duration: 123,
          artists: const [],
          image: MediaItemImage(
            type: 'thumb',
            path: '',
            provider: 'builtin',
            remotelyAccessible: false,
            proxyId: proxy(index),
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: switch (section) {
              'list' => MediaListSectionDesktop<Track>(
                title: 'Songs',
                items: tracks,
                isLoading: false,
                emptyText: '',
              ),
              'row' => MediaRowSectionDesktop<Track>(
                title: 'Songs',
                items: tracks,
                isLoading: false,
                emptyText: '',
                coreBridge: bridge,
              ),
              _ => MediaTableSectionDesktop<Track>(
                title: 'Songs',
                items: tracks,
                isLoading: false,
                emptyText: '',
                maxItemsPerPage: pageSize,
                coreBridge: bridge,
                coreEvents: events,
              ),
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pendingPage = requests.where((request) => request.isBackground);
      expect(pendingPage.map((request) => request.image.proxyId).toSet(), {
        for (var index = pageSize; index < pageSize * 2; index++) proxy(index),
      });
      expect(
        pendingPage.every(
          (request) =>
              request.size ==
              MediaItemImage.mapToAllowedSize(section == 'row' ? 256 : 80),
        ),
        isTrue,
      );
      final first = find.text('Song 0');
      final next = find.text('Song $pageSize');
      final origin = tester.getTopLeft(first);
      final title = tester.getTopLeft(find.text('Songs'));
      await tester.tap(find.byIcon(Icons.chevron_right_outlined));
      await tester.pump();
      final isTable = section == 'table';
      final phase = Duration(milliseconds: isTable ? 140 : 220);
      final half = (isTable ? Curves.easeOut : Curves.easeInOutCubic).transform(
        0.5,
      );
      double opacity(Finder page) => tester
          .widgetList<Opacity>(
            find.ancestor(of: page, matching: find.byType(Opacity)),
          )
          .singleWhere((widget) => widget.opacity < 1)
          .opacity;

      await tester.pump(phase ~/ 2);
      expect(next, findsNothing);
      expect(opacity(first), closeTo(1 - half, 0.001));
      expect(
        tester.getTopLeft(first).dx,
        closeTo(origin.dx - (isTable ? 0 : 50 * half), 0.01),
      );
      await tester.pump(phase);
      expect(first, findsNothing);
      expect(opacity(next), closeTo(half, 0.001));
      expect(
        tester.getTopLeft(next).dx,
        closeTo(origin.dx + (isTable ? 0 : 50 * (1 - half)), 0.01),
      );
      expect(tester.getTopLeft(find.text('Songs')), title);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(next), origin);
      expect(first, findsNothing);
      await tester.tap(find.byIcon(Icons.chevron_left_outlined));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(first), origin);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('desktop row preserves icon state around the page animation', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    MediaImage.configureImageLoader(
      (_, _) async => ImageReadSnapshot(bytes: bytes),
    );
    ProviderManifestRegistry.registerOne(
      const ProviderManifest(
        domain: 'spotify',
        iconImages: ['default'],
        raw: {},
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: MediaRowSectionDesktop<Artist>(
              title: '',
              isLoading: false,
              items: List.generate(
                3,
                (index) => Artist.fromJson({
                  'item_id': '$index',
                  'provider': 'spotify--one',
                  'name': 'Artist $index',
                }),
              ),
              emptyText: 'Empty',
              coreBridge: _UnusedCoreBridge(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final firstIconState = tester.state(find.byType(MediaProviderIcon));
    await tester.tap(find.byIcon(Icons.chevron_right_outlined));
    await tester.pump();
    final icons = find.byType(MediaProviderIcon);
    expect(tester.state(icons), same(firstIconState));
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.state(icons), same(firstIconState));
    await tester.pump(const Duration(milliseconds: 110));
    final nextIconState = tester.state(icons);
    expect(nextIconState, isNot(same(firstIconState)));
    expect(find.byIcon(Icons.radio_button_checked_outlined), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(MediaProviderIcon)), same(nextIconState));
    expect(find.byIcon(Icons.radio_button_checked_outlined), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'provider icon sources are shared only within a manifest and loader session',
    () async {
      MediaImage.configureImageLoader(
        (_, _) async => const ImageReadSnapshot(),
      );
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(domain: 'source', iconSvg: '<svg/>', raw: {}),
      );
      final first = ProviderManifestRegistry.iconSourceForProvider(
        'source--one',
      );
      expect(first, isNotNull);
      expect(
        ProviderManifestRegistry.iconSourceForProvider('source--two'),
        same(first),
      );
      expect(
        await ProviderManifestRegistry.getProviderIconData('source'),
        same(first),
      );
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(
          domain: 'source',
          iconSvg: '<svg>new</svg>',
          raw: {},
        ),
      );
      final updated = ProviderManifestRegistry.iconSourceForProvider('source');
      expect(updated, isNot(first));
      MediaImage.configureImageLoader(
        (_, _) async => const ImageReadSnapshot(),
      );
      expect(
        ProviderManifestRegistry.iconSourceForProvider('source'),
        isNot(updated),
      );
    },
  );

  testWidgets('provider icons use the native loader with their manifest slot', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final requests = <ImageRequest>[];
    MediaImage.configureImageLoader((request, _) async {
      requests.add(request);
      return ImageReadSnapshot(bytes: bytes);
    });
    ProviderManifestRegistry.registerOne(
      const ProviderManifest(domain: 'spotify', iconSvg: '<svg/>', raw: {}),
    );
    final source = await ProviderManifestRegistry.getProviderIconData(
      'spotify--one',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: source!,
          fit: BoxFit.contain,
          fallback: const Text('fallback'),
        ),
      ),
    );
    await tester.pump();
    expect(requests.single.providerIconRole, 'icon_svg');
    expect(requests.single.image.provider, 'spotify');
    expect(requests.single.ownerUri, isNull);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('default provider icons open local bytes before icon metadata', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
    final metadata = Completer<String?>();
    var metadataReads = 0;
    final requests = <ImageRequest>[];
    MediaImage.configureImageLoader((request, _) async {
      requests.add(request);
      return ImageReadSnapshot(bytes: bytes);
    });
    ProviderManifestRegistry.configureIconLoader((_) {
      metadataReads++;
      return metadata.future;
    });
    ProviderManifestRegistry.registerOne(
      const ProviderManifest(
        domain: 'spotify',
        iconImages: ['default'],
        raw: {},
      ),
    );
    String? source;
    unawaited(
      ProviderManifestRegistry.getProviderIconData('spotify--one').then((
        value,
      ) {
        source = value;
      }),
    );
    await tester.pump();
    expect(source, isNotNull);
    expect(metadataReads, 0);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaImage(
          source: source!,
          fit: BoxFit.contain,
          fallback: const Text('fallback'),
        ),
      ),
    );
    await tester.pump();
    expect(requests.single.providerIconRole, 'default');
    expect(requests.single.image.provider, 'spotify');
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'table default icon shows native bytes without metadata and cancels hidden refresh',
    (tester) async {
      final bytes = (await tester.runAsync(() => bitmap(Colors.red)))!;
      var metadataReads = 0;
      var reads = 0;
      var canceled = 0;
      ProviderManifestRegistry.configureIconLoader((_) {
        metadataReads++;
        return Completer<String?>().future;
      });
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(
          domain: 'spotify',
          iconImages: ['default'],
          raw: {},
        ),
      );
      MediaImage.configureImageLoader((request, refresh) {
        expect(request.providerIconRole, 'default');
        expect(request.image.provider, 'spotify');
        if (refresh) {
          return CoreQueryScope.current!.execute(
            () => Completer<ImageReadSnapshot>().future,
            onCancel: () {
              canceled++;
            },
          );
        }
        reads++;
        return Future.value(ImageReadSnapshot(bytes: bytes, hasRefresh: true));
      });
      Widget icon(bool isVisible) => MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: TickerMode(
            enabled: isVisible,
            child: const MediaProviderIcon(
              providerId: 'spotify--one',
              providerLabel: 'Spotify',
            ),
          ),
        ),
      );
      await tester.pumpWidget(icon(true));
      await tester.pumpAndSettle();
      expect(metadataReads, 0);
      expect(reads, 1);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        bytes,
      );
      expect(tester.getSize(find.byType(MediaImage)), const Size(16, 16));
      await tester.pumpWidget(icon(false));
      expect(canceled, 1);
      await tester.pumpWidget(icon(true));
      await tester.pump();
      expect(reads, 1);
      expect(metadataReads, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(canceled, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'table icon manifest revisions retain bytes until the new local read completes',
    (tester) async {
      final red = (await tester.runAsync(() => bitmap(Colors.red)))!;
      final green = (await tester.runAsync(() => bitmap(Colors.green)))!;
      final pending = Completer<ImageReadSnapshot>();
      var reads = 0;
      MediaImage.configureImageLoader((_, _) async {
        reads++;
        return reads == 1 ? ImageReadSnapshot(bytes: red) : pending.future;
      });
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(domain: 'spotify', iconSvg: '<svg/>', raw: {}),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: MediaProviderIcon(
              providerId: 'spotify--one',
              providerLabel: 'Spotify',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        red,
      );
      ProviderManifestRegistry.registerOne(
        const ProviderManifest(
          domain: 'spotify',
          iconSvg: '<svg>new</svg>',
          raw: {},
        ),
      );
      await tester.pump();
      expect(reads, 2);
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        red,
      );
      pending.complete(ImageReadSnapshot(bytes: green));
      await tester.pumpAndSettle();
      expect(
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        green,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _ViewportTransformProbe extends SingleChildRenderObjectWidget {
  const _ViewportTransformProbe({
    required this.onTransform,
    required super.child,
  });

  final VoidCallback onTransform;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _ViewportTransformProbeRenderBox(onTransform);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _ViewportTransformProbeRenderBox renderObject,
  ) {
    renderObject.onTransform = onTransform;
  }
}

class _ViewportTransformProbeRenderBox extends RenderProxyBox {
  _ViewportTransformProbeRenderBox(this.onTransform);

  VoidCallback onTransform;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    onTransform();
    super.applyPaintTransform(child, transform);
  }
}

class _ListenerCountingScrollController extends ScrollController {
  int get listenerCount =>
      (position as _ListenerCountingScrollPosition).listeners.length;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _ListenerCountingScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _ListenerCountingScrollPosition extends ScrollPositionWithSingleContext {
  _ListenerCountingScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final listeners = <VoidCallback>{};

  // Compare active listeners to the same viewport without a cover.
  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners.remove(listener);
    super.removeListener(listener);
  }
}

class _ControlledDeferredLoadingPhysics extends ClampingScrollPhysics {
  const _ControlledDeferredLoadingPhysics(this.shouldDefer, {super.parent});

  final bool Function() shouldDefer;

  @override
  _ControlledDeferredLoadingPhysics applyTo(ScrollPhysics? ancestor) =>
      _ControlledDeferredLoadingPhysics(
        shouldDefer,
        parent: buildParent(ancestor),
      );

  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) => shouldDefer();
}

class _UnusedCoreBridge extends Fake implements MashinCoreBridgeApi {
  List<MediaItem>? playedItems;

  @override
  Future<void> queuePlayMedia(
    List<MediaItem> items, {
    QueueOption option = QueueOption.replace,
    int? startItem,
    bool shuffle = false,
    String? providerInstance,
  }) async {
    playedItems = items;
  }
}
