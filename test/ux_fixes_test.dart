import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/state/project_controller.dart';
import 'package:pocket_studio/ui/home_screen.dart';
import 'package:provider/provider.dart';

class _FakeAuthBackend implements AuthBackend {
  final _ctrl = StreamController<AuthUser?>.broadcast();

  @override
  bool get isConfigured => false;

  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> get authStateChanges => _ctrl.stream;

  @override
  Future<AuthUser?> signInWithGoogle() async => null;

  @override
  Future<void> signOut() async {}

  Future<void> dispose() => _ctrl.close();
}

Widget _wrapHome(AuthController auth, ProjectController ctrl) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: ctrl),
    ],
    child: const MaterialApp(home: HomeScreen()),
  );
}

void main() {
  testWidgets('pinch-to-zoom works ONLY inside the track timeline lane',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);
    ctrl.addTrack(
      name: 'Voz 2',
      clips: [
        Clip(
          id: 'c1',
          name: 'Toma',
          samples: Float32List(44100 * 5),
          startSample: 0,
        ),
      ],
    );
    // Keep only 1 track so empty area below is clearly testable
    ctrl.removeTrack(ctrl.tracks.first.id);

    await tester.pumpWidget(_wrapHome(auth, ctrl));
    await tester.pumpAndSettle();

    final double basePps = ctrl.pixelsPerSecond;

    // 1) Pinch on left track header (x=30..90, y=140) -> MUST NOT zoom
    var p1 = await tester.startGesture(const Offset(30, 140), pointer: 10);
    var p2 = await tester.startGesture(const Offset(90, 140), pointer: 11);
    await p1.moveTo(const Offset(10, 140));
    await p2.moveTo(const Offset(120, 140));
    await tester.pump();
    await p1.up();
    await p2.up();
    await tester.pump();
    expect(ctrl.pixelsPerSecond, basePps);

    // 2) Pinch in empty space below tracks (y=520) -> MUST NOT zoom
    p1 = await tester.startGesture(const Offset(260, 520), pointer: 12);
    p2 = await tester.startGesture(const Offset(380, 520), pointer: 13);
    await p1.moveTo(const Offset(200, 520));
    await p2.moveTo(const Offset(520, 520));
    await tester.pump();
    await p1.up();
    await p2.up();
    await tester.pump();
    expect(ctrl.pixelsPerSecond, basePps);

    // 3) Pinch inside the track timeline lane (x=260..380, y=140) -> MUST zoom
    p1 = await tester.startGesture(const Offset(260, 140), pointer: 14);
    p2 = await tester.startGesture(const Offset(380, 140), pointer: 15);
    await tester.pump();
    await p1.moveTo(const Offset(200, 140));
    await p2.moveTo(const Offset(500, 140));
    await tester.pump();
    final double zoomedIn = ctrl.pixelsPerSecond;
    expect(zoomedIn, greaterThan(basePps));

    await p1.moveTo(const Offset(300, 140));
    await p2.moveTo(const Offset(350, 140));
    await tester.pump();
    expect(ctrl.pixelsPerSecond, lessThan(zoomedIn));
    await p1.up();
    await p2.up();
    await tester.pump();

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });

  testWidgets('narrow 360x640 screen scrolls over unselected long clip cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);
    final firstId = ctrl.tracks.first.id;
    ctrl.addTrack(
      name: 'Beat Largo',
      clips: [
        Clip(
          id: 'beat1',
          name: 'Instrumental',
          samples: Float32List(44100 * 45),
          startSample: 0,
        ),
      ],
    );
    ctrl.removeTrack(firstId);

    await tester.pumpWidget(_wrapHome(auth, ctrl));
    await tester.pumpAndSettle();

    // Header stays visible, no visible scrollbar, & no overflow exceptions
    expect(find.byType(Scrollbar), findsNothing);
    expect(find.text('Beat Largo'), findsOneWidget);
    final double beforeScrollDx = tester.getTopLeft(find.text('Instrumental')).dx;

    // Swipe left directly across the unselected clip to scroll horizontally
    await tester.dragFrom(const Offset(280, 140), const Offset(-200, 0));
    await tester.pumpAndSettle();

    final double afterClipScrollDx =
        tester.getTopLeft(find.text('Instrumental')).dx;
    expect(afterClipScrollDx, lessThan(beforeScrollDx));
    // Pinned header did not move off-screen
    expect(tester.getTopLeft(find.text('Beat Largo')).dx, greaterThanOrEqualTo(0));

    // Swipe left in empty space below tracks -> also scrolls horizontally
    await tester.dragFrom(const Offset(260, 480), const Offset(-180, 0));
    await tester.pumpAndSettle();
    final double afterEmptyRightScrollDx =
        tester.getTopLeft(find.text('Instrumental')).dx;
    expect(afterEmptyRightScrollDx, lessThan(afterClipScrollDx));

    // Swipe left in empty space below left track header -> also scrolls horizontally
    await tester.dragFrom(const Offset(60, 480), const Offset(-140, 0));
    await tester.pumpAndSettle();
    final double afterEmptyLeftScrollDx =
        tester.getTopLeft(find.text('Instrumental')).dx;
    expect(afterEmptyLeftScrollDx, lessThan(afterEmptyRightScrollDx));
    expect(tester.getTopLeft(find.text('Beat Largo')).dx, greaterThanOrEqualTo(0));

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });

  testWidgets('1-tap pencil button renames a track', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);

    await tester.pumpWidget(_wrapHome(auth, ctrl));
    await tester.pumpAndSettle();

    expect(find.text('Voz 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Renombrar pista').first);
    await tester.pumpAndSettle();

    expect(find.text('Renombrar pista'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Coro Principal');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(ctrl.tracks.first.name, 'Coro Principal');
    expect(find.text('Coro Principal'), findsOneWidget);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });

  test('removeTrack and restoreTrack preserve index and clips', () {
    final ctrl = ProjectController(initializeAudio: false);
    final firstId = ctrl.tracks.first.id;
    ctrl.restoreClip(
      firstId,
      Clip(
        id: 'c_keep',
        name: 'Toma 1',
        samples: Float32List(1024),
        startSample: 0,
      ),
    );
    ctrl.addTrack(name: 'Pista 2');

    expect(ctrl.tracks.length, 2);
    final removed = ctrl.removeTrack(firstId);
    expect(removed, isNotNull);
    expect(removed!.$2, 0);
    expect(removed.$1.id, firstId);
    expect(ctrl.tracks.length, 1);

    ctrl.restoreTrack(removed.$1, removed.$2);
    expect(ctrl.tracks.length, 2);
    expect(ctrl.tracks[0].id, firstId);
    expect(ctrl.tracks[0].clips.length, 1);
    expect(ctrl.tracks[0].clips.first.id, 'c_keep');

    ctrl.dispose();
  });

  testWidgets('track delete undo restores track and auto-dismisses after 3s',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);

    await tester.pumpWidget(_wrapHome(auth, ctrl));
    await tester.pumpAndSettle();

    expect(find.text('Voz 1'), findsOneWidget);

    // Delete track -> SnackBar with Deshacer appears, tap Deshacer -> restored
    await tester.tap(find.byTooltip('Eliminar pista').first);
    await tester.pumpAndSettle();
    expect(ctrl.tracks, isEmpty);
    expect(find.text('Deshacer'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(ctrl.tracks.length, 1);
    expect(find.text('Voz 1'), findsOneWidget);

    // Delete again without tapping Deshacer -> stays at 2s, gone after 3s
    await tester.tap(find.byTooltip('Eliminar pista').first);
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Deshacer'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);
    expect(ctrl.tracks, isEmpty);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });

  testWidgets('clip delete undo auto-dismisses after 3s', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);
    final trackId = ctrl.tracks.first.id;
    ctrl.restoreClip(
      trackId,
      Clip(
        id: 'c1',
        name: 'Toma Vocal',
        samples: Float32List(44100 * 2),
        startSample: 0,
      ),
    );
    ctrl.selectClip(trackId, 'c1');

    await tester.pumpWidget(_wrapHome(auth, ctrl));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(ctrl.tracks.first.clips, isEmpty);
    expect(find.text('Deshacer'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Deshacer'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Deshacer'), findsNothing);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
