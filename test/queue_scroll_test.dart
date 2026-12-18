import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_events.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/queue/queue_overlay_desktop.dart';
import 'package:mashin/features/queue/queue_overlay_mobile.dart';
import 'package:mashin/features/shared/selection/selection_controller.dart';
import 'package:mashin/features/shared/widgets/media_table_scroll_controller.dart';

class _Bridge extends Fake implements MashinCoreBridge {
  final removals = <List<String>>[];

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  Future<void> deleteQueueItems(List<String> itemIds) async {
    removals.add(itemIds);
  }
}

// Counting titles distinguishes displayed rows from the complete ranking pass.
class _QueueTrack extends Track {
  _QueueTrack(this.index, this.readTitles)
    : super(
        itemId: 'track-$index',
        provider: 'library',
        name: 'Title $index',
        duration: 180,
        artists: const [],
      );

  final int index;
  final Set<int> readTitles;

  @override
  String get name {
    readTitles.add(index);
    return super.name;
  }
}

void main() {
  testWidgets('a late queue can supply its cursor before the first layout', (
    tester,
  ) async {
    final controller = MediaTableScrollController(
      currentIndex: 24,
      itemCount: 0,
    );
    expect(controller.initialScrollOffset, 0);
    controller.followCurrentRow(currentIndex: 24, itemCount: 100);
    expect(controller.initialScrollOffset, 23 * mediaTableRowExtent);
    controller.dispose();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a table clamps the last row and ignores stale cursors', (
    tester,
  ) async {
    final controller = MediaTableScrollController(
      currentIndex: 99,
      itemCount: 100,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          controller: controller,
          itemExtent: mediaTableRowExtent,
          itemCount: 100,
          itemBuilder: (_, index) => Text('Row $index'),
        ),
      ),
    );
    expect(controller.offset, controller.position.maxScrollExtent);
    expect(find.text('Row 99').hitTestable(), findsOneWidget);

    controller.followCurrentRow(currentIndex: 75, itemCount: 100);
    controller.followCurrentRow(currentIndex: 12, itemCount: 100);
    await tester.pumpAndSettle();
    expect(controller.offset, 11 * mediaTableRowExtent);
    controller.followCurrentRow(currentIndex: 13, itemCount: 100);
    await tester.pump();
    controller.followCurrentRow(currentIndex: 12, itemCount: 100);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(controller.offset, 11 * mediaTableRowExtent);
    controller.followCurrentRow(currentIndex: 77, itemCount: 100);
    controller.followCurrentRow(currentIndex: 100, itemCount: 100);
    await tester.pumpAndSettle();
    expect(controller.offset, 11 * mediaTableRowExtent);
    controller.followCurrentRow(currentIndex: 0, itemCount: 0);
    await tester.pumpAndSettle();
    expect(controller.offset, 11 * mediaTableRowExtent);
    controller.followCurrentRow(currentIndex: 0, itemCount: 1);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  });

  testWidgets(
    'desktop queue selection leaves playback mounted and targets all selected rows',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = _Bridge();
      final events = MashinCoreBridgeEvents(coreBridge: bridge);
      addTearDown(events.dispose);
      final readTitles = <int>{};
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: QueueOverlayDesktop(
              trackTitle: 'Playback',
              trackSubtitle: '',
              trackCoverUrl: null,
              dontStopTheMusicEnabled: false,
              queueTrackCountText: '3 Tracks',
              queueTotalDurationText: '9 min',
              queueItems: [
                for (var index = 0; index < 3; index++)
                  QueueItem(
                    queueItemId: 'queue-$index',
                    mediaItem: _QueueTrack(index, readTitles),
                  ),
              ],
              currentQueueIndex: 0,
              coreBridge: bridge,
              coreEvents: events,
              onToggleDontStopTheMusic: () async {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final playback = tester.widget(find.text('Playback'));
      await tester.tap(find.text('Title 0'), kind: PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text('Title 2'), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.widget(find.text('Playback')), same(playback));
      await tester.tap(
        find.text('Title 2'),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aus Queue entfernen'));
      await tester.pumpAndSettle();
      expect(bridge.removals.single, ['queue-0', 'queue-2']);
      expect(SelectionController.instance.isVisible, isFalse);
      await tester.tap(find.text('Title 0'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final rowMenus = find.descendant(
        of: find.byType(SliverFixedExtentList),
        matching: find.byIcon(Icons.more_vert_outlined),
      );
      expect(rowMenus, findsNWidgets(3));
      await tester.tap(rowMenus.at(1), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aus Queue entfernen'));
      await tester.pumpAndSettle();
      expect(bridge.removals.last, ['queue-1']);
      expect(SelectionController.instance.isVisible, isFalse);
    },
  );

  for (final isMobile in [true, false]) {
    testWidgets(
      'queue opens at the current track and follows playback locally, mobile=$isMobile',
      (tester) async {
        tester.view.physicalSize = isMobile
            ? const Size(390, 844)
            : const Size(1600, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final bridge = _Bridge();
        final events = MashinCoreBridgeEvents(coreBridge: bridge);
        addTearDown(events.dispose);
        final readTitles = <int>{};
        final items = List.generate(
          5000,
          (index) => QueueItem(
            queueItemId: 'queue-$index',
            mediaItem: _QueueTrack(index, readTitles),
          ),
        );
        Future<void> showQueue(int? index) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: isMobile
                    ? QueueOverlayMobile(
                        queueTrackCountText: '5000 Tracks',
                        queueTotalDurationText: '250 h',
                        queueItems: items,
                        currentQueueIndex: index,
                        coreBridge: bridge,
                        coreEvents: events,
                        onDismissDragUpdate: (_) {},
                        onDismissDragEnd: (_) {},
                      )
                    : QueueOverlayDesktop(
                        trackTitle: 'Playback',
                        trackSubtitle: '',
                        trackCoverUrl: null,
                        dontStopTheMusicEnabled: false,
                        queueTrackCountText: '5000 Tracks',
                        queueTotalDurationText: '250 h',
                        queueItems: items,
                        currentQueueIndex: index,
                        coreBridge: bridge,
                        coreEvents: events,
                        onToggleDontStopTheMusic: () async {},
                        onClose: () {},
                      ),
              ),
            ),
          );
        }

        await showQueue(3600);
        final controller = tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .controller!;
        final initialOffset = controller.offset;
        await tester.pumpAndSettle(const Duration(milliseconds: 16));
        expect(find.text('Title 3600').hitTestable(), findsOneWidget);
        expect(readTitles.length, lessThan(30));
        expect(readTitles, isNot(contains(0)));
        expect(initialOffset, controller.offset);

        await showQueue(3601);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          controller.offset,
          inExclusiveRange(initialOffset, initialOffset + mediaTableRowExtent),
        );
        await tester.pumpAndSettle();
        expect(controller.offset, initialOffset + mediaTableRowExtent);

        controller.jumpTo(0);
        await tester.pumpAndSettle();
        await showQueue(3601);
        await tester.pumpAndSettle();
        expect(controller.offset, 0);
        expect(find.text('Title 0').hitTestable(), findsOneWidget);

        readTitles.clear();
        await showQueue(4999);
        await tester.pumpAndSettle(const Duration(milliseconds: 16));
        expect(find.text('Title 4999').hitTestable(), findsOneWidget);
        expect(controller.offset, controller.position.maxScrollExtent);
        expect(readTitles.length, lessThan(50));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
