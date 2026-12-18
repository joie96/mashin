import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/app/theme/app_theme.dart';
import 'package:mashin/features/core/core_bridge.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_userdata.dart';
import 'package:mashin/features/shared/context_menu/context_menu_controller.dart';
import 'package:mashin/features/shared/context_menu/context_menu_desktop.dart';
import 'package:mashin/features/shared/context_menu/context_menu_mobile.dart';
import 'package:mashin/features/shared/context_menu/context_menu_tv.dart';
import 'package:mashin/features/shared/context_menu/playlist_menu_actions.dart';
import 'package:mashin/features/shared/context_menu/playlist_menu_button.dart';

class _PlaylistBridge extends Fake implements MashinCoreBridgeApi {
  String? playlistId;

  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();

  @override
  Future<Map<String, dynamic>> getUserData() async => {
    'playlists': [
      if (playlistId != null)
        {
          'name': playlistId,
          'item_id': playlistId,
          'provider': 'library',
          'is_editable': true,
        },
    ],
  };
}

class _PlaylistSnapshot extends UnmodifiableListView<Playlist> {
  _PlaylistSnapshot()
    : super(
        List.generate(
          1000,
          (index) => Playlist(
            itemId: 'id-$index',
            provider: 'library',
            name: 'Playlist $index',
            isEditable: true,
          ),
        ),
      );

  final reads = <int>[];

  @override
  Playlist operator [](int index) {
    reads.add(index);
    return super[index];
  }
}

const _tracks = [
  Track(
    itemId: '1',
    provider: 'library',
    name: 'One',
    duration: 10,
    artists: [],
  ),
  Track(
    itemId: '2',
    provider: 'library',
    name: 'Two',
    duration: 20,
    artists: [],
  ),
];

void main() {
  testWidgets(
    'playlist availability updates just the add button and uses the latest target',
    (tester) async {
      final bridge = _PlaylistBridge();
      final userData = UserData(coreBridge: bridge);
      addTearDown(userData.dispose);
      var parentBuilds = 0;
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                parentBuilds++;
                return PlaylistMenuButton(
                  userDataController: userData,
                  track: _tracks.first,
                  showMenu: ({required context, required actions}) async {
                    selected = actions.single.label;
                  },
                  builder: (onPressed) => TextButton(
                    onPressed: onPressed,
                    child: const Text('Add'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      final button = find.byType(TextButton);
      final initialBuilds = parentBuilds;
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      for (final id in ['first', 'second']) {
        bridge.playlistId = id;
        await userData.refreshLibrarySnapshot();
        await tester.pump();
        final editable = userData.editablePlaylists;
        expect(editable.single.itemId, id);
        expect(userData.editablePlaylists, same(editable));
        await tester.tap(button);
        expect(selected, id);
      }
      bridge.playlistId = null;
      await userData.refreshLibrarySnapshot();
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      expect(parentBuilds, initialBuilds);
    },
  );

  test(
    'a playlist action resolves only its target and keeps track order',
    () async {
      final snapshot = _PlaylistSnapshot();
      final additions = <(String, List<Track>)>[];
      final actions = PlaylistMenuActions(
        playlists: snapshot,
        tracks: _tracks,
        addPlaylistTracks: (id, tracks) async => additions.add((id, tracks)),
        icon: Icons.playlist_play,
      );
      final parent = ContextMenuAction.submenu(
        label: 'Add',
        icon: Icons.playlist_add,
        children: actions,
      );
      expect(parent.hasSubmenu, isTrue);
      expect(parent.submenu.length, 1000);
      expect(snapshot.reads, isEmpty);
      final last = parent.submenu.last;
      expect(last.label, 'Playlist 999');
      expect(last.icon, Icons.playlist_play);
      expect(snapshot.reads, [999]);
      expect(additions, isEmpty);
      await last.execute();
      expect(additions, [('id-999', _tracks)]);
      expect(() => actions.clear(), throwsUnsupportedError);
    },
  );

  for (final presenter in const <ContextMenuPresenter>[
    MobileContextMenuPresenter(),
    DesktopContextMenuPresenter(),
  ]) {
    testWidgets('${presenter.runtimeType} reaches the last playlist lazily', (
      tester,
    ) async {
      final snapshot = _PlaylistSnapshot();
      String? target;
      final actions = PlaylistMenuActions(
        playlists: snapshot,
        tracks: _tracks,
        addPlaylistTracks: (id, tracks) async {
          target = id;
        },
      );
      await tester.pumpWidget(
        _menuLauncher((context) {
          return presenter.showContextMenu(context: context, actions: actions);
        }),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Playlist 0'), findsOneWidget);
      expect(snapshot.reads, hasLength(lessThan(100)));
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      scroll.position.jumpTo(500);
      await tester.pumpAndSettle();
      expect(snapshot.reads, hasLength(lessThan(100)));

      // Mobile tiles allow multiline labels. A direct jump to the end can
      // require laying out intermediate rows to determine their actual height.
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlist 999'));
      await tester.pumpAndSettle();
      expect(target, 'id-999');
      if (presenter is DesktopContextMenuPresenter) {
        expect(snapshot.reads, hasLength(lessThan(200)));
      }
    });
  }

  testWidgets(
    'TV focus follows the remote beyond the first visible playlists',
    (tester) async {
      final snapshot = _PlaylistSnapshot();
      String? target;
      final actions = PlaylistMenuActions(
        playlists: snapshot,
        tracks: _tracks,
        addPlaylistTracks: (id, tracks) async {
          target = id;
        },
      );
      await tester.pumpWidget(
        _menuLauncher((context) async {
          final selected = await showTvContextMenu(
            context: context,
            title: 'Add',
            actions: actions,
          );
          await selected?.execute();
        }),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(snapshot.reads, hasLength(lessThan(100)));
      for (var index = 0; index < 20; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(target, 'id-20');
    },
  );
}

Widget _menuLauncher(Future<void> Function(BuildContext) openMenu) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => openMenu(context),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}
