import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/audio/dsp/metronome.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/state/project_controller.dart';
import 'package:pocket_studio/storage/project_storage.dart';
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

double _peakInRange(List<double> buf, int start, int end) {
  double mx = 0.0;
  for (int i = start; i < end && i < buf.length; i++) {
    final v = buf[i].abs();
    if (v > mx) mx = v;
  }
  return mx;
}

void main() {
  test('generateMetronomeBarSamples has exact length and accented downbeat', () {
    for (final bpm in [90, 120, 140]) {
      final expected = barLengthSamples(bpm);
      final buf = generateMetronomeBarSamples(bpm: bpm);
      expect(buf.length, expected);
      for (int i = 0; i < buf.length; i++) {
        expect(buf[i].isFinite, isTrue);
        expect(buf[i].abs(), lessThanOrEqualTo(1.0));
      }

      final beatLen = expected ~/ 4;
      final beat0Peak = _peakInRange(buf, 0, 2000);
      final beat1Peak = _peakInRange(buf, beatLen, beatLen + 2000);
      final silencePeak = _peakInRange(buf, beatLen ~/ 2, beatLen - 100);
      expect(beat0Peak, greaterThan(beat1Peak));
      expect(beat1Peak, greaterThan(0.2));
      expect(silencePeak, closeTo(0.0, 1e-6));
    }
  });

  test('ProjectController manages BPM clamping and metronome toggle', () async {
    final ctrl = ProjectController(initializeAudio: false);
    expect(ctrl.bpm, 120);
    expect(ctrl.metronomeEnabled, isFalse);
    expect(ctrl.countInEnabled, isTrue);

    ctrl.setBpm(300);
    expect(ctrl.bpm, 240);
    expect(ctrl.hasUnsavedChanges, isTrue);

    ctrl.setBpm(10);
    expect(ctrl.bpm, 40);

    await ctrl.toggleMetronome();
    expect(ctrl.metronomeEnabled, isTrue);
    ctrl.setCountInEnabled(false);
    expect(ctrl.countInEnabled, isFalse);
    ctrl.dispose();
  });

  test('LocalProjectStorage persists BPM value', () async {
    final tempRoot = await Directory.systemTemp.createTemp('canlab_bpm_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final storage = LocalProjectStorage(rootDirProvider: () async => tempRoot);
    await storage.saveProject(
      const Project(id: 'p_bpm', name: 'Trap', bpm: 135),
    );
    final loaded = await storage.loadProject('p_bpm');
    expect(loaded.bpm, 135);
  });

  testWidgets('HomeScreen narrow 360x640 renders BPM pill and opens sheet',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authBackend = _FakeAuthBackend();
    final auth = AuthController(authBackend)..continueAsGuest();
    final ctrl = ProjectController(initializeAudio: false);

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

    expect(find.text('120'), findsOneWidget);
    await tester.tap(find.text('120'));
    await tester.pumpAndSettle();

    expect(find.text('Metrónomo y BPM'), findsOneWidget);
    await tester.tap(find.text('+5'));
    await tester.pumpAndSettle();
    expect(ctrl.bpm, 125);
    expect(find.text('125 BPM'), findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(ctrl.metronomeEnabled, isTrue);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
