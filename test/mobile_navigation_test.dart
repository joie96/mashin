import 'dart:async';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mashin/app/navigation/app_router.dart';
import 'package:mashin/app/session/app_session_controller.dart';
import 'package:mashin/app/shell/mobile_shell.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_userdata.dart';
import 'package:mashin/features/playerbar/playback_seek_slider.dart';
import 'package:mashin/features/playerbar/playerbar_overlay_mobile.dart';
import 'package:mashin/features/queue/queue_overlay_mobile.dart';
import 'package:mashin/features/shared/context_menu/context_menu_controller.dart';
import 'package:mashin/features/shared/context_menu/context_menu_mobile.dart';
import 'package:mashin/features/shared/selection/mobile_section_selection.dart';
import 'package:mashin/features/shared/widgets/media_image.dart';
import 'package:mashin/features/shared/widgets/sliding_overlay.dart';

class _Bridge extends Fake implements MashinCoreBridge {
  final queues = StreamController<Queue>.broadcast(sync: true);
  final players = StreamController<PlayerState>.broadcast(sync: true);
  int nextRequests = 0;
  int previousRequests = 0;
  bool shouldRejectNext = false;

  // Keep command completion independent of the player's queue confirmation.
  @override
  Future<void> transportNext() async {
    nextRequests++;
    if (shouldRejectNext) throw StateError('Playback unavailable');
  }

  @override
  Future<void> transportPrevious() async {
    previousRequests++;
  }

  @override
  Future<void> refreshQueue() async {}

  @override
  Future<void> refreshPlayerState() async {}

  // Supply queue snapshots through the same subscriptions as a live session.
  @override
  Stream<Queue> get queueChanges => queues.stream;

  @override
  Stream<PlayerState> get playerStateChanges => players.stream;

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  void log(LogLevelPreference level, String category, String message) {}
}

class _Session extends Fake implements AppSessionController {
  @override
  final _Bridge coreBridge = _Bridge();
  @override
  late final coreEvents = MashinCoreBridgeEvents(coreBridge: coreBridge);
  @override
  UserData? userDataController;
  @override
  bool get isLoading => false;
  @override
  bool get isAuthenticated => true;
  @override
  List<String> get selectedRemotePlayerIds => const [];
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

// Exercise the shell and the nested page's Back handler together.
Future<GoRouter> _pumpMobileShell(
  WidgetTester tester,
  List<RouteBase> routes, {
  _Session? playbackSession,
}) async {
  final session = playbackSession ?? _Session();
  final navigator = GlobalKey<NavigatorState>();
  final observer = ShellNavigationObserver();
  final router = GoRouter(
    initialLocation: AppRoutes.home,
    routes: [
      ShellRoute(
        navigatorKey: navigator,
        observers: [observer],
        builder: (context, state, child) => MobileShell(
          session: session,
          navigatorKey: navigator,
          navigationObserver: observer,
          child: child,
        ),
        routes: routes,
      ),
    ],
  );
  addTearDown(session.coreBridge.queues.close);
  addTearDown(session.coreBridge.players.close);
  addTearDown(session.coreEvents.dispose);
  addTearDown(observer.dispose);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  );
  await tester.pumpAndSettle();
  return router;
}

// Exercise the compact player at phone width without starting audio playback.
Queue _trackQueue(int index, {RepeatMode repeatMode = RepeatMode.off}) => Queue(
  currentIndex: index,
  repeatMode: repeatMode,
  items: [
    for (final name in ['First', 'Second', 'Third'])
      QueueItem(
        queueItemId: name,
        duration: 180,
        image: MediaItemImage(
          type: 'thumb',
          path: 'cover-$name',
          provider: 'builtin',
          remotelyAccessible: false,
        ),
        mediaItem: Track(
          itemId: name,
          provider: 'library',
          name: name,
          duration: 180,
          artists: [
            Artist(itemId: name, provider: 'library', name: 'Artist $name'),
          ],
        ),
      ),
  ],
);

Future<_Bridge> _pumpPlayerBar(WidgetTester tester, Queue queue) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final session = _Session();
  await session.coreEvents.start();
  session.coreBridge.queues.add(queue);
  await _pumpMobileShell(tester, [
    GoRoute(path: AppRoutes.home, builder: (_, _) => const Text('Home')),
  ], playbackSession: session);
  return session.coreBridge;
}

// Record which destinations were built independently of their transitions.
Future<GoRouter> _pumpMenuRoutes(WidgetTester tester, {Set<String>? built}) =>
    _pumpMobileShell(tester, [
      for (final section in AppSection.values)
        GoRoute(
          path: AppRoutes.locationFor(section),
          builder: (_, _) {
            built?.add(section.name);
            return MobileShell.guardRouteBack(Text(section.name));
          },
        ),
    ]);

Animation<double> _iconOpacity(WidgetTester tester, IconData icon) => tester
    .widget<FadeTransition>(
      find
          .ancestor(
            of: find.byIcon(icon),
            matching: find.byType(FadeTransition),
          )
          .first,
    )
    .opacity;

void main() {
  final trackBar = find.byKey(const ValueKey('mobile-player-track-swipe'));
  final trackProgress = find.descendant(
    of: trackBar,
    matching: find.byType(PlaybackProgressBuilder),
  );
  final progressFill = find.descendant(
    of: trackProgress,
    matching: find.byType(ColoredBox),
  );

  testWidgets('track swipe follows the finger and waits for a delayed queue', (
    tester,
  ) async {
    final covers = <ImageRequest>[];
    MediaImage.configureImageLoader((request, _) async {
      covers.add(request);
      return ImageReadSnapshot(bytes: null);
    });
    addTearDown(() => MediaImage.configureImageLoader(null));
    final bridge = await _pumpPlayerBar(tester, _trackQueue(1));
    expect(
      covers.map((request) => (request.image.path, request.isBackground)),
      unorderedEquals([
        ('cover-First', true),
        ('cover-Second', false),
        ('cover-Third', true),
      ]),
    );
    final nextTitle = tester.element(find.text('Third'));
    bridge.players.add(
      const PlayerState(currentQueueItemId: 'Second', positionMillis: 90000),
    );
    await tester.pump();
    final width = tester.getSize(trackBar).width;
    final start = tester.getTopLeft(find.text('Second')).dx;
    final startFill = tester.getRect(progressFill);
    expect(startFill.width, closeTo((width - 64) / 2, 0.1));
    final button = tester.getCenter(find.byIcon(Icons.play_arrow_sharp));
    final gesture = await tester.startGesture(tester.getCenter(trackBar));
    await gesture.moveBy(const Offset(-24, 0));
    await gesture.moveBy(Offset(-width * 0.4, 0));
    await tester.pump();
    final outgoing = tester.getTopLeft(find.text('Second')).dx;
    final incoming = tester.getTopLeft(find.text('Third')).dx;
    expect(outgoing, lessThan(start));
    expect(incoming - outgoing, closeTo(width, 0.1));
    expect(incoming, lessThan(tester.getTopRight(trackBar).dx));
    expect(progressFill, findsOneWidget);
    expect(
      tester.getTopLeft(progressFill).dx - startFill.left,
      closeTo(outgoing - start, 0.1),
    );
    expect(tester.getSize(progressFill).width, startFill.width);
    expect(bridge.nextRequests, 0);
    await gesture.up();
    await tester.pump();
    expect(bridge.nextRequests, 1);
    bridge.players.add(
      const PlayerState(currentQueueItemId: 'Third', positionMillis: 5000),
    );
    await tester.pump();
    expect(tester.getSize(progressFill).width, startFill.width);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.element(find.text('Third')), same(nextTitle));
    expect(covers, hasLength(3));
    expect(tester.getTopLeft(find.text('Third')).dx, closeTo(start, 0.1));
    expect(find.text('Artist Third').hitTestable(), findsOneWidget);
    await tester.drag(trackBar, const Offset(-160, 0));
    expect(bridge.nextRequests, 1);
    bridge.queues.add(_trackQueue(2));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Third')).dx, closeTo(start, 0.1));
    expect(tester.getTopLeft(progressFill).dx, closeTo(startFill.left, 0.1));
    expect(tester.getSize(progressFill).width, closeTo((width - 64) / 36, 0.1));
    expect(tester.getCenter(find.byIcon(Icons.play_arrow_sharp)), button);
    expect(find.byType(PlayerBarOverlayMobile), findsNothing);
  });

  testWidgets(
    'track swipe keeps moving when previous is confirmed immediately',
    (tester) async {
      final bridge = await _pumpPlayerBar(tester, _trackQueue(1));
      bridge.players.add(
        const PlayerState(currentQueueItemId: 'Second', positionMillis: 90000),
      );
      await tester.pump();
      final startFill = tester.getRect(progressFill);
      final start = tester.getTopLeft(find.text('Second')).dx;
      await tester.drag(trackBar, const Offset(135, 0));
      expect(bridge.previousRequests, 1);
      bridge.queues.add(_trackQueue(0));
      await tester.pump();
      final incoming = tester.getTopLeft(find.text('First')).dx;
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        tester.getTopLeft(find.text('First')).dx,
        inExclusiveRange(incoming, start),
      );
      final outgoing = tester.getTopLeft(find.text('Second')).dx;
      expect(outgoing, greaterThan(start));
      expect(
        tester.getTopLeft(progressFill).dx - startFill.left,
        closeTo(outgoing - start, 0.1),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('First')).dx, closeTo(start, 0.1));
      expect(tester.getSize(progressFill).width, 0);
      bridge.players.add(
        const PlayerState(currentQueueItemId: 'First', positionMillis: 30000),
      );
      await tester.pump();
      expect(
        tester.getSize(progressFill).width,
        closeTo(startFill.width / 3, 0.1),
      );
      expect(bridge.nextRequests, 0);
    },
  );

  testWidgets(
    'track swipe recovers from short, cancelled and failed gestures',
    (tester) async {
      final bridge = await _pumpPlayerBar(tester, _trackQueue(1));
      final start = tester.getTopLeft(find.text('Second')).dx;
      await tester.drag(trackBar, const Offset(-45, 0));
      await tester.pumpAndSettle();
      expect(bridge.nextRequests, 0, reason: 'short drag');
      final gesture = await tester.startGesture(tester.getCenter(trackBar));
      await gesture.moveBy(const Offset(-25, 0));
      await gesture.moveBy(const Offset(-125, 0));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(bridge.nextRequests, 0);
      expect(tester.getTopLeft(find.text('Second')).dx, closeTo(start, 0.1));
      bridge.shouldRejectNext = true;
      await tester.fling(trackBar, const Offset(-65, 0), 1200);
      await tester.pumpAndSettle();
      expect(bridge.nextRequests, 1);
      expect(tester.getTopLeft(find.text('Second')).dx, closeTo(start, 0.1));
      bridge.shouldRejectNext = false;
      await tester.drag(trackBar, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(bridge.nextRequests, 2);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Second')).dx, closeTo(start, 0.1));
    },
  );

  testWidgets('track swipe respects queue boundaries and repeat all', (
    tester,
  ) async {
    final bridge = await _pumpPlayerBar(tester, _trackQueue(2));
    final start = tester.getTopLeft(find.text('Third')).dx;
    await tester.drag(trackBar, const Offset(-185, 0));
    await tester.pumpAndSettle();
    expect(bridge.nextRequests, 1);
    expect(tester.getTopLeft(find.text('Third')).dx, closeTo(start, 0.1));
    bridge.queues.add(_trackQueue(2, repeatMode: RepeatMode.all));
    await tester.pump();
    await tester.drag(trackBar, const Offset(-185, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('First')).dx, closeTo(start, 0.1));
    bridge.queues.add(_trackQueue(0, repeatMode: RepeatMode.all));
    await tester.pumpAndSettle();
    expect(bridge.nextRequests, 2);
    expect(tester.getTopLeft(find.text('First')).dx, closeTo(start, 0.1));
  });

  testWidgets('an external track change cancels an active track swipe', (
    tester,
  ) async {
    final bridge = await _pumpPlayerBar(tester, _trackQueue(1));
    final start = tester.getTopLeft(find.text('Second')).dx;
    final gesture = await tester.startGesture(tester.getCenter(trackBar));
    await gesture.moveBy(const Offset(-145, 0));
    await tester.pump();
    bridge.queues.add(_trackQueue(0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(bridge.nextRequests, 0);
    expect(tester.getTopLeft(find.text('First')).dx, closeTo(start, 0.1));
    await tester.tap(trackBar);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerBarOverlayMobile), findsOneWidget);
  });

  testWidgets(
    'a menu drag keeps actions mounted and usable after snapping back',
    (tester) async {
      var selections = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    const MobileContextMenuPresenter().showContextMenu(
                      context: context,
                      actions: [
                        ContextMenuAction(
                          label: 'Play',
                          icon: Icons.play_arrow,
                          onSelected: () {
                            selections++;
                          },
                        ),
                      ],
                    ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final list = tester.widget<ListView>(find.byType(ListView));
      final action = find.text('Play');
      final start = tester.getCenter(action);
      final drag = await tester.startGesture(start);
      for (var index = 0; index < 3; index++) {
        await drag.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.widget(find.byType(ListView)), same(list));
      }
      expect(tester.getCenter(action).dy, greaterThan(start.dy));
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(action), start);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(selections, 1);
      expect(action, findsNothing);
    },
  );

  testWidgets(
    'overlay drag frames move the panel without rebuilding its content',
    (tester) async {
      final progress = ValueNotifier<double>(0);
      addTearDown(progress.dispose);
      var builds = 0;
      var closeRequests = 0;
      late ValueChanged<double> drag;
      late ValueChanged<double> finish;
      Widget panel({required bool isOpen}) => MaterialApp(
        theme: AppTheme.light(),
        home: SlidingOverlay(
          isOpen: isOpen,
          openProgress: progress,
          dismissThreshold: 120,
          onClose: () => closeRequests++,
          onAnimationEnd: () {},
          buildContent: (update, end) {
            drag = update;
            finish = end;
            builds++;
            return const SizedBox.expand(key: ValueKey('content'));
          },
        ),
      );
      final content = find.byKey(const ValueKey('content'));
      await tester.pumpWidget(panel(isOpen: false));
      final initialBuilds = builds;
      final height = tester.getSize(content).height;
      for (final fraction in [0.1, 0.3, 0.6]) {
        progress.value = fraction;
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(content).dy,
          closeTo((1 - fraction) * height, 1),
        );
      }
      expect(builds, initialBuilds);
      await tester.pumpWidget(panel(isOpen: true));
      await tester.pumpAndSettle();
      final openedBuilds = builds;
      for (var index = 0; index < 5; index++) {
        drag(10);
        await tester.pump();
      }
      expect(tester.getTopLeft(content).dy, greaterThan(0));
      finish(0);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(content).dy, 0);
      expect(closeRequests, 0);
      drag(160);
      finish(0);
      expect(closeRequests, 1);
      expect(builds, openedBuilds);
    },
  );

  testWidgets('Back clears the selection before leaving the current section', (
    tester,
  ) async {
    final selection = MobileSectionSelectionState<String>()
      ..updateItems(
        ['First', 'Second'],
        onSelectionMenuTap: null,
        onSelectionChanged: null,
      );
    addTearDown(selection.dispose);
    final router = await _pumpMobileShell(tester, [
      for (final section in [AppSection.home, AppSection.playlists])
        GoRoute(
          path: AppRoutes.locationFor(section),
          builder: (_, _) => MobileShell.guardRouteBack(Text(section.name)),
        ),
    ]);
    final playerBar = find.byKey(const ValueKey('mobile-player-track-swipe'));

    Future<void> checkSelectionBack(String section) async {
      final bar = tester.widget(playerBar);
      selection.select(0);
      await tester.pumpAndSettle();
      selection.toggle(1);
      await tester.pumpAndSettle();
      expect(tester.widget(playerBar), same(bar));
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(selection.isSelectionModeActive, isFalse);
      expect(find.text(section), findsOneWidget);
      expect(tester.widget(playerBar), same(bar));
    }

    router.push<void>(AppRoutes.playlists);
    await tester.pumpAndSettle();
    await checkSelectionBack('playlists');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await checkSelectionBack('home');
    expect(router.canPop(), isFalse);
  });

  testWidgets('player and queue gestures preserve the shell and Back order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpMobileShell(tester, [
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => MobileShell.guardRouteBack(const Text('Home')),
      ),
    ]);
    final bar = find.byKey(const ValueKey('mobile-player-track-swipe'));
    final player = find.byType(PlayerBarOverlayMobile);
    final queue = find.byType(QueueOverlayMobile);
    Future<void> swipeUp(Finder target, {Finder? openingPanel}) async {
      final gesture = await tester.startGesture(tester.getCenter(target));
      await gesture.moveBy(const Offset(0, -50));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -50));
      await tester.pumpAndSettle();
      if (openingPanel != null) {
        final openingY = tester.getTopLeft(openingPanel).dy;
        await gesture.moveBy(const Offset(0, 6));
        await tester.pump();
        expect(tester.getTopLeft(openingPanel).dy, greaterThan(openingY));
      }
      final barWidget = tester.widget(bar);
      for (var index = 0; index < 5; index++) {
        await gesture.moveBy(const Offset(0, -40));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.widget(bar), same(barWidget));
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await swipeUp(bar);
    expect(player, findsOneWidget);
    final queueTitle = find.text('Warteschlange');
    await swipeUp(
      find.byType(MobileOverlayDragHandle),
      openingPanel: queueTitle,
    );
    expect(queue, findsOneWidget);
    final queueList = find.descendant(
      of: queue,
      matching: find.byType(CustomScrollView),
    );
    final listBeforeDrag = tester.widget(queueList);
    final handle = find.descendant(
      of: queue,
      matching: find.byType(MobileOverlayDragHandle),
    );
    final queueDrag = await tester.startGesture(tester.getCenter(handle));
    await queueDrag.moveBy(const Offset(0, 40));
    await tester.pump();
    await queueDrag.moveBy(const Offset(0, 16));
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.widget<MobileOverlayDragHandle>(handle).isDragging, isTrue);
    expect(tester.widget(queueList), same(listBeforeDrag));
    await queueDrag.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<MobileOverlayDragHandle>(handle).isDragging, isFalse);
    expect(tester.widget(queueList), same(listBeforeDrag));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(queue, findsNothing);
    expect(player, findsOneWidget);
    await tester.drag(
      find.byType(MobileOverlayDragHandle),
      const Offset(0, 240),
    );
    await tester.pumpAndSettle();
    expect(player, findsNothing);
    expect(bar, findsOneWidget);
  });

  testWidgets('a downward player swipe survives small upward corrections', (
    tester,
  ) async {
    await _pumpPlayerBar(tester, const Queue());
    await tester.tap(trackBar);
    await tester.pumpAndSettle();
    final player = find.byType(PlayerBarOverlayMobile);
    final handle = find.descendant(
      of: player,
      matching: find.byType(MobileOverlayDragHandle),
    );
    final queue = find.byType(QueueOverlayMobile);
    final start = tester.getCenter(handle);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 125));
    await tester.pump(const Duration(milliseconds: 50));
    final pulledY = tester.getCenter(handle).dy;
    expect(pulledY - start.dy, greaterThan(110));

    await gesture.moveBy(const Offset(0, -4));
    await tester.pumpAndSettle();
    expect(tester.getCenter(handle).dy, closeTo(pulledY - 4 * 0.92, 0.1));
    expect(queue, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(player, findsNothing);
    expect(trackBar.hitTestable(), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets(
    'reversing a downward player swipe returns to the player, not the queue',
    (tester) async {
      await _pumpPlayerBar(tester, const Queue());
      await tester.tap(trackBar);
      await tester.pumpAndSettle();
      final player = find.byType(PlayerBarOverlayMobile);
      final handle = find.descendant(
        of: player,
        matching: find.byType(MobileOverlayDragHandle),
      );
      // There is room to reverse past the starting point from the artwork.
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PageView)),
      );
      final start = tester.getCenter(handle);
      await gesture.moveBy(const Offset(0, 30));
      await gesture.moveBy(const Offset(0, 130));
      await tester.pump();
      expect(tester.getCenter(handle).dy - start.dy, greaterThan(110));

      await gesture.moveBy(const Offset(0, -180));
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(0, -185));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(handle), start);
      expect(find.byType(QueueOverlayMobile), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  // Pushing a new route must not reconstruct the library underneath it.
  testWidgets(
    'media routes retain their own content and update changed inputs',
    (tester) async {
      final session = _Session();
      final data = UserData(coreBridge: session.coreBridge);
      final replacement = UserData(coreBridge: session.coreBridge);
      session.userDataController = data;
      final visits = <String>[];
      Widget page(String id) {
        visits.add(id);
        return Text(id);
      }

      LibraryPageBuilder library(String name) =>
          ({
            required coreBridge,
            required coreEvents,
            required userDataController,
            required onOpenArtist,
            required onOpenAlbum,
            required onOpenPlaylist,
          }) => page(name);
      DetailPageBuilder detail(String name) =>
          ({
            required coreBridge,
            required coreEvents,
            required userDataController,
            required itemId,
            required providerInstanceIdOrDomain,
            required onOpenArtist,
            required onOpenAlbum,
          }) => page('$name/$itemId');
      final router = createAppRouter(
        session,
        buildShell: MobileShell.new,
        wrapPage: MobileShell.guardRouteBack,
        buildHome: library('home'),
        buildExplore: library('explore'),
        buildFavorites: library('favorites'),
        buildArtist: detail('artist'),
        buildAlbum: detail('album'),
        buildSettings: (_) => const SizedBox.shrink(),
        buildPlaylists:
            ({
              required coreBridge,
              required coreEvents,
              required userDataController,
              required onOpenPlaylist,
            }) => page('lists'),
        buildPlaylist:
            ({
              required coreBridge,
              required coreEvents,
              required userDataController,
              required itemId,
              required providerInstanceIdOrDomain,
              required onOpenArtist,
              required onOpenAlbum,
              required onPlaylistDeleted,
            }) => page('list/$itemId'),
        buildSearch:
            ({
              required coreBridge,
              required coreEvents,
              required userDataController,
              required query,
              required onOpenArtist,
              required onOpenAlbum,
              required onOpenPlaylist,
            }) => page('search/$query'),
      );
      addTearDown(session.coreEvents.dispose);
      addTearDown(data.dispose);
      addTearDown(replacement.dispose);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
      );
      await tester.pumpAndSettle();
      for (final path in ['/explore', '/artist/test/1', '/album/test/2']) {
        router.push<void>(path);
        await tester.pumpAndSettle();
      }
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('artist/1'), findsOneWidget);
      expect(visits, ['home', 'explore', 'artist/1', 'album/2']);
      router.go('/search?q=a');
      await tester.pumpAndSettle();
      router.go('/search?q=b');
      await tester.pumpAndSettle();
      expect(find.text('search/b'), findsOneWidget);
      session.userDataController = replacement;
      router.push<void>('/favorites');
      await tester.pumpAndSettle();
      expect(visits.where((name) => name == 'search/b'), hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('mobile navigation builds the route during selection', (
    tester,
  ) async {
    final built = <String>{};
    final router = await _pumpMenuRoutes(tester, built: built);
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pump();
    expect(built, {'home', 'explore'});
    final opacity = _iconOpacity(tester, Icons.explore);
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacity.value, inExclusiveRange(0, 1));
    expect(find.text('explore'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 64));
    expect(opacity.value, greaterThan(0.8));
    await tester.pumpAndSettle();
    expect(find.text('explore'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.home), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite_border_outlined));
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(built, {'home', 'explore', 'settings'});
    expect(find.byIcon(Icons.settings), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(router.canPop(), isFalse);

    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.tap(find.byIcon(Icons.home));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(router.canPop(), isFalse);

    await tester.tap(find.byIcon(Icons.favorite_border_outlined));
    router.go(AppRoutes.playlists);
    await tester.pumpAndSettle();
    expect(find.text('playlists'), findsOneWidget);
    expect(find.byIcon(Icons.queue_music), findsOneWidget);
    expect(built, isNot(contains('favorites')));
  });

  testWidgets('a second tap during the animation keeps Back in sync', (
    tester,
  ) async {
    final router = await _pumpMenuRoutes(tester);
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pump();
    final opacity = _iconOpacity(tester, Icons.explore);
    final firstOpacity = opacity.value;
    expect(firstOpacity, inExclusiveRange(0, 1));
    // A long first layout must not consume the entire icon animation.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 16));
    expect(opacity.value, inExclusiveRange(firstOpacity, 1));
    await tester.tap(find.byIcon(Icons.queue_music_outlined));
    await tester.pump();
    expect(find.text('playlists'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.queue_music), findsOneWidget);
    await tester.tap(find.byIcon(Icons.queue_music));
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('explore'), findsOneWidget);
    expect(find.byIcon(Icons.explore), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('reduced motion selects the destination on its first frame', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpMenuRoutes(tester);
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pump();
    expect(find.text('explore'), findsOneWidget);
    expect(_iconOpacity(tester, Icons.explore).value, 1);
    expect(find.byIcon(Icons.explore_outlined), findsNothing);
    await tester.pumpAndSettle();
  });
}
