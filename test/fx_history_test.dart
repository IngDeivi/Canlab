import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/auth/auth_service.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/auth_controller.dart';
import 'package:pocket_studio/state/project_controller.dart';
import 'package:pocket_studio/storage/project_storage.dart';
import 'package:pocket_studio/ui/fx_sheet.dart';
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

void main() {
  test('ProjectController tracks FX history with baseline, cap, and clear', () {
    final ctrl = ProjectController(initializeAudio: false);
    final trackId = ctrl.tracks.first.id;

    // First entry automatically captures baseline
    ctrl.recordTrackFxHistory(
      trackId,
      'HPF: activado',
      const TrackFx(hpfOn: true),
      baselineFx: const TrackFx(),
    );
    expect(ctrl.tracks.first.fxHistory.length, 2);
    expect(ctrl.tracks.first.fxHistory[0].description, 'HPF: activado');
    expect(ctrl.tracks.first.fxHistory[1].description, 'Estado inicial');

    // Push past kMaxFxHistoryEntries -> capped newest-first
    for (int i = 0; i < kMaxFxHistoryEntries + 10; i++) {
      ctrl.recordTrackFxHistory(
        trackId,
        'Cambio $i',
        TrackFx(hpfOn: true, hpfFreq: 80.0 + i),
      );
    }
    expect(ctrl.tracks.first.fxHistory.length, kMaxFxHistoryEntries);
    expect(
      ctrl.tracks.first.fxHistory.first.description,
      'Cambio ${kMaxFxHistoryEntries + 9}',
    );

    ctrl.clearTrackFxHistory(trackId);
    expect(ctrl.tracks.first.fxHistory, isEmpty);

    // Master FX history
    ctrl.recordMasterFxHistory(
      'Ecualizador: activado',
      const MasterFx(eqOn: true),
      baselineMaster: const MasterFx(),
    );
    expect(ctrl.masterFxHistory.length, 2);
    expect(ctrl.masterFxHistory[0].description, 'Ecualizador: activado');
    expect(ctrl.masterFxHistory[1].description, 'Estado inicial');

    ctrl.clearMasterFxHistory();
    expect(ctrl.masterFxHistory, isEmpty);

    ctrl.dispose();
  });

  test('LocalProjectStorage round-trips track and master FX history', () async {
    final tempRoot = await Directory.systemTemp.createTemp('canlab_fxh_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });
    final storage = LocalProjectStorage(rootDirProvider: () async => tempRoot);
    final ts = DateTime.utc(2026, 12, 30, 18, 40, 0);

    final project = Project(
      id: 'proj_fxh',
      name: 'FX History Demo',
      masterFxHistory: [
        FxHistoryEntry(
          id: 'fxh_m1',
          description: 'EQ · Graves: +2.0 dB',
          timestamp: ts,
          fx: const TrackFx(eqOn: true, lowGainDb: 2.0),
        ),
      ],
      tracks: [
        Track(
          id: 'trk_1',
          name: 'Voz',
          fx: const TrackFx(hpfOn: true, hpfFreq: 110.0),
          fxHistory: [
            FxHistoryEntry(
              id: 'fxh_1',
              description: 'HPF · Corte: 110 Hz',
              timestamp: ts,
              fx: const TrackFx(hpfOn: true, hpfFreq: 110.0),
            ),
            FxHistoryEntry(
              id: 'fxh_0',
              description: 'Estado inicial',
              timestamp: ts,
              fx: const TrackFx(),
            ),
          ],
        ),
      ],
    );

    await storage.saveProject(project);
    final loaded = await storage.loadProject('proj_fxh');
    expect(loaded.masterFxHistory.length, 1);
    expect(loaded.masterFxHistory.first.description, 'EQ · Graves: +2.0 dB');
    expect(loaded.masterFxHistory.first.fx.lowGainDb, closeTo(2.0, 1e-6));

    final trk = loaded.tracks.single;
    expect(trk.fxHistory.length, 2);
    expect(trk.fxHistory[0].description, 'HPF · Corte: 110 Hz');
    expect(trk.fxHistory[0].fx.hpfFreq, closeTo(110.0, 1e-6));
    expect(trk.fxHistory[1].description, 'Estado inicial');

    // Backwards compatibility: older project.json without fxHistory keys
    final legacyDir = Directory('${tempRoot.path}/canlab_projects/proj_legacy');
    await legacyDir.create(recursive: true);
    await File('${legacyDir.path}/project.json').writeAsString(jsonEncode({
      'id': 'proj_legacy',
      'name': 'Antiguo',
      'tracks': [
        {'id': 't1', 'name': 'Voz', 'clips': []}
      ],
    }));
    final legacy = await storage.loadProject('proj_legacy');
    expect(legacy.masterFxHistory, isEmpty);
    expect(legacy.tracks.single.fxHistory, isEmpty);
  });

  testWidgets(
      'FxSheet on 360x640 records changes, restores baseline, and clears history',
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

    // Open Track FX sheet
    await tester.tap(find.text('FX').first);
    await tester.pumpAndSettle();

    expect(find.text('Historial (0)'), findsOneWidget);

    // 1) Toggle HPF switch on
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(ctrl.tracks.first.fx.hpfOn, isTrue);
    expect(find.text('Historial (2)'), findsOneWidget);

    // 2) Drag HPF cutoff slider inside FxSheet -> triggers onChangeEnd
    final hpfSlider = find.descendant(
      of: find.byType(FxSheet),
      matching: find.byType(Slider),
    );
    await tester.drag(hpfSlider.first, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(find.text('Historial (3)'), findsOneWidget);

    // 3) Select preset "Voz limpia"
    await tester.tap(find.byKey(const Key('fx_preset_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voz limpia').last);
    await tester.pumpAndSettle();
    expect(find.text('Historial (4)'), findsOneWidget);

    // Switch to History tab
    await tester.tap(find.text('Historial (4)'));
    await tester.pumpAndSettle();

    expect(find.text('Preset: Voz limpia'), findsOneWidget);
    expect(find.text('HPF: activado'), findsOneWidget);
    expect(find.text('Estado inicial'), findsOneWidget);
    expect(find.text('Actual'), findsOneWidget);
    expect(find.textContaining('HPF · Corte:'), findsOneWidget);

    // Restore baseline ("Estado inicial" is at the bottom of the 4 items)
    await tester.tap(find.text('Restaurar').last);
    await tester.pumpAndSettle();

    expect(ctrl.tracks.first.fx, const TrackFx());
    expect(find.text('Restaurado: Estado inicial'), findsOneWidget);

    // Clear history
    await tester.tap(find.text('Limpiar'));
    await tester.pumpAndSettle();
    expect(find.text('Sin cambios registrados todavía'), findsOneWidget);
    expect(ctrl.tracks.first.fxHistory, isEmpty);

    ctrl.dispose();
    auth.dispose();
    await authBackend.dispose();
  });
}
