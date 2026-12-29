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

Clip _makeClip(String id, String name, {int startSample = 0, int len = 44100}) {
  final buf = Float32List(len);
  for (int i = 0; i < len; i++) {
    buf[i] = (i % 200 < 100) ? 0.4 : -0.4;
  }
  return Clip(id: id, name: name, samples: buf, startSample: startSample);
}

void main() {
  group('ProjectController Phase 1', () {
    test('removeClip deletes only targeted clip and restoreClip brings it back',
        () {
      final ctrl = ProjectController(initializeAudio: false);
      final trackId = ctrl.tracks.first.id;
      final c1 = _makeClip('c1', 'Toma 1', startSample: 0);
      final c2 = _makeClip('c2', 'Toma 2', startSample: 60000);
      ctrl.addTrack(name: 'Voz 2', clips: [c1, c2]);
      final targetTrackId = ctrl.tracks.last.id;

      final removed = ctrl.removeClip(targetTrackId, 'c1');
      expect(removed?.id, 'c1');
      expect(ctrl.tracks.length, 2);
      expect(ctrl.tracks.last.clips.map((c) => c.id).toList(), ['c2']);

      ctrl.restoreClip(targetTrackId, removed!);
      expect(ctrl.tracks.last.clips.map((c) => c.id).toList(), ['c2', 'c1']);

      // Track 1 untouched
      expect(ctrl.tracks.first.id, trackId);
      ctrl.dispose();
    });

    test('renameClip updates clip name', () {
      final ctrl = ProjectController(initializeAudio: false);
      final c1 = _makeClip('c1', 'Toma 1');
      final trk = ctrl.addTrack(name: 'Beat', clips: [c1]);

      ctrl.renameClip(trk.id, 'c1', 'Coro principal');
      expect(ctrl.tracks.last.clips.first.name, 'Coro principal');
      ctrl.dispose();
    });

    test('setZoom clamps between 15 and 600', () {
      final ctrl = ProjectController(initializeAudio: false);
      ctrl.setZoom(5.0);
      expect(ctrl.pixelsPerSecond, 15.0);
      ctrl.setZoom(1200.0);
      expect(ctrl.pixelsPerSecond, 600.0);
      ctrl.setZoom(180.0);
      expect(ctrl.pixelsPerSecond, 180.0);
      ctrl.dispose();
    });

    test('toggleMonitor flips monitorEnabled', () async {
      final ctrl = ProjectController(initializeAudio: false);
      expect(ctrl.monitorEnabled, isFalse);
      await ctrl.toggleMonitor();
      expect(ctrl.monitorEnabled, isTrue);
      await ctrl.toggleMonitor();
      expect(ctrl.monitorEnabled, isFalse);
      ctrl.dispose();
    });
  });

  testWidgets('HomeScreen deletes clip with undo and supports pinch-to-zoom',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);
    final c1 = _makeClip('clip_a', 'Intro', startSample: 0, len: 88200);
    final c2 = _makeClip('clip_b', 'Verso', startSample: 132300, len: 88200);
    ctrl.addTrack(name: 'Voz 2', clips: [c1, c2]);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: ctrl),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Tap "Intro" clip to select it and show contextual bar
    await tester.tap(find.text('Intro'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar'), findsOneWidget);

    // Delete only "Intro"; "Verso" must remain
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(find.text('Verso'), findsOneWidget);
    expect(find.text('Deshacer'), findsOneWidget);
    expect(ctrl.tracks.last.clips.length, 1);

    // Undo restores "Intro"
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(ctrl.tracks.last.clips.length, 2);

    // Simulate two-finger pinch-to-zoom out then in on timeline
    final double initialPps = ctrl.pixelsPerSecond;
    final p1 = await tester.startGesture(const Offset(300, 260), pointer: 1);
    final p2 = await tester.startGesture(const Offset(420, 260), pointer: 2);
    await tester.pump();

    // Move fingers apart -> zoom in
    await p1.moveTo(const Offset(240, 260));
    await p2.moveTo(const Offset(540, 260));
    await tester.pump();
    final double zoomedInPps = ctrl.pixelsPerSecond;
    expect(zoomedInPps, greaterThan(initialPps));

    // Move fingers closer -> zoom out
    await p1.moveTo(const Offset(340, 260));
    await p2.moveTo(const Offset(390, 260));
    await tester.pump();
    expect(ctrl.pixelsPerSecond, lessThan(zoomedInPps));

    await p1.up();
    await p2.up();
    await tester.pump();

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
