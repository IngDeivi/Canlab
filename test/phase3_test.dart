import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/models/project.dart';
import 'package:pocket_studio/state/project_controller.dart';
import 'package:pocket_studio/storage/project_storage.dart';
import 'package:pocket_studio/ui/projects_screen.dart';
import 'package:provider/provider.dart';

class _InMemoryProjectStorage extends LocalProjectStorage {
  final Map<String, Project> _store = {};

  @override
  Future<SavedProjectSummary> saveProject(Project project) async {
    final now = project.updatedAt ?? DateTime.now();
    final id =
        project.id.isNotEmpty ? project.id : 'proj_${now.millisecondsSinceEpoch}';
    final normalized = project.copyWith(id: id, updatedAt: now);
    _store[id] = normalized;
    int clipCount = 0;
    for (final t in normalized.tracks) {
      clipCount += t.clips.length;
    }
    return SavedProjectSummary(
      id: id,
      name: normalized.name,
      updatedAt: now,
      trackCount: normalized.tracks.length,
      clipCount: clipCount,
      durationSec: normalized.durationSec,
    );
  }

  @override
  Future<List<SavedProjectSummary>> listProjects() async {
    return _store.values.map((p) {
      int clipCount = 0;
      for (final t in p.tracks) {
        clipCount += t.clips.length;
      }
      return SavedProjectSummary(
        id: p.id,
        name: p.name,
        updatedAt: p.updatedAt ?? DateTime.now(),
        trackCount: p.tracks.length,
        clipCount: clipCount,
        durationSec: p.durationSec,
      );
    }).toList();
  }

  @override
  Future<Project> loadProject(String projectId) async {
    return _store[projectId]!;
  }

  @override
  Future<void> deleteProject(String projectId) async {
    _store.remove(projectId);
  }
}

Clip _sineClip(String id, String name, {int startSample = 0, int len = 2000}) {
  final buf = Float32List(len);
  for (int i = 0; i < len; i++) {
    buf[i] = 0.6 * math.sin(2 * math.pi * 440 * i / kSampleRate);
  }
  return Clip(id: id, name: name, samples: buf, startSample: startSample);
}

void main() {
  late Directory tempRoot;
  late LocalProjectStorage storage;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('canlab_storage_test_');
    storage = LocalProjectStorage(rootDirProvider: () async => tempRoot);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('LocalProjectStorage round-trips project metadata and WAV samples',
      () async {
    final c1 = _sineClip('c1', 'Toma 1', startSample: 0);
    final c2 = _sineClip('c2', 'Coro', startSample: 4410);
    final project = Project(
      id: 'proj_test_1',
      name: 'Mi Canción',
      ownerId: 'uid_owner',
      memberIds: const ['uid_owner', 'uid_collab'],
      master: const MasterFx(eqOn: true, lowGainDb: 2.5, compOn: false),
      tracks: [
        Track(
          id: 'trk_1',
          name: 'Voz Principal',
          volume: 1.2,
          pan: -0.3,
          mute: false,
          solo: true,
          fx: const TrackFx(
            hpfOn: true,
            hpfFreq: 120.0,
            reverbOn: true,
            reverbMix: 0.35,
          ),
          autoPitch: const AutoPitchSettings(
            on: true,
            key: 9,
            scale: ScaleType.minor,
            strength: 0.9,
            speedMs: 12.0,
          ),
          clips: [c1, c2],
        ),
      ],
    );

    final summary = await storage.saveProject(project);
    expect(summary.id, 'proj_test_1');
    expect(summary.trackCount, 1);
    expect(summary.clipCount, 2);

    final list = await storage.listProjects();
    expect(list.length, 1);
    expect(list.first.name, 'Mi Canción');

    final loaded = await storage.loadProject('proj_test_1');
    expect(loaded.id, 'proj_test_1');
    expect(loaded.name, 'Mi Canción');
    expect(loaded.ownerId, 'uid_owner');
    expect(loaded.memberIds, ['uid_owner', 'uid_collab']);
    expect(loaded.master.eqOn, isTrue);
    expect(loaded.master.lowGainDb, closeTo(2.5, 1e-6));
    expect(loaded.master.compOn, isFalse);

    final trk = loaded.tracks.single;
    expect(trk.name, 'Voz Principal');
    expect(trk.volume, closeTo(1.2, 1e-6));
    expect(trk.pan, closeTo(-0.3, 1e-6));
    expect(trk.solo, isTrue);
    expect(trk.fx.hpfOn, isTrue);
    expect(trk.fx.hpfFreq, closeTo(120.0, 1e-6));
    expect(trk.fx.reverbMix, closeTo(0.35, 1e-6));
    expect(trk.autoPitch.on, isTrue);
    expect(trk.autoPitch.key, 9);
    expect(trk.autoPitch.scale, ScaleType.minor);

    expect(trk.clips.length, 2);
    expect(trk.clips[1].startSample, 4410);
    for (int i = 0; i < c1.samples.length; i++) {
      expect(
        (trk.clips[0].samples[i] - c1.samples[i]).abs(),
        lessThan(2.0 / 32767.0),
      );
    }
  });

  test('LocalProjectStorage prunes orphaned WAVs and deletes projects',
      () async {
    final c1 = _sineClip('c1', 'Uno');
    final c2 = _sineClip('c2', 'Dos');
    final p = Project(
      id: 'proj_prune',
      name: 'Prueba',
      tracks: [Track(id: 't1', name: 'P1', clips: [c1, c2])],
    );
    await storage.saveProject(p);

    final wav1 = File('${tempRoot.path}/canlab_projects/proj_prune/clips/c1.wav');
    final wav2 = File('${tempRoot.path}/canlab_projects/proj_prune/clips/c2.wav');
    expect(await wav1.exists(), isTrue);
    expect(await wav2.exists(), isTrue);

    // Re-save with only c1 -> c2.wav must be pruned
    final pUpdated = p.copyWith(
      tracks: [Track(id: 't1', name: 'P1', clips: [c1])],
    );
    await storage.saveProject(pUpdated);
    expect(await wav1.exists(), isTrue);
    expect(await wav2.exists(), isFalse);

    await storage.deleteProject('proj_prune');
    expect(await storage.listProjects(), isEmpty);
  });

  test('ProjectController save, new, and open lifecycle', () async {
    final ctrl = ProjectController(initializeAudio: false, storage: storage);
    final c1 = _sineClip('clip_1', 'Intro');
    ctrl.addTrack(name: 'Guitarra', clips: [c1]);
    expect(ctrl.hasUnsavedChanges, isTrue);

    final saveErr = await ctrl.saveCurrentProject(
      name: 'Demo Rock',
      ownerId: 'user_abc',
    );
    expect(saveErr, isNull);
    expect(ctrl.isSavedProject, isTrue);
    expect(ctrl.projectName, 'Demo Rock');
    expect(ctrl.hasUnsavedChanges, isFalse);
    final savedId = ctrl.projectId;

    await ctrl.createNewProject();
    expect(ctrl.isSavedProject, isFalse);
    expect(ctrl.tracks.length, 1);
    expect(ctrl.tracks.first.clips, isEmpty);

    final openErr = await ctrl.openSavedProject(savedId);
    expect(openErr, isNull);
    expect(ctrl.projectId, savedId);
    expect(ctrl.projectName, 'Demo Rock');
    expect(ctrl.tracks.length, 2);
    expect(ctrl.tracks.last.clips.single.name, 'Intro');
    expect(ctrl.hasUnsavedChanges, isFalse);

    ctrl.dispose();
  });

  testWidgets('ProjectsScreen lists saved project and opens it on tap',
      (tester) async {
    final memStorage = _InMemoryProjectStorage();
    await memStorage.saveProject(
      Project(
        id: 'proj_ui_1',
        name: 'Maqueta Pop',
        tracks: [
          Track(id: 'trk_1', name: 'Voz', clips: [_sineClip('c1', 'Toma')]),
        ],
      ),
    );

    final ctrl = ProjectController(initializeAudio: false, storage: memStorage);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: ctrl,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(ctx).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ProjectsScreen(),
                    ),
                  );
                },
                child: const Text('Abrir lista'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir lista'));
    await tester.pumpAndSettle();

    expect(find.text('Mis proyectos'), findsOneWidget);
    expect(find.text('Maqueta Pop'), findsOneWidget);

    await tester.tap(find.text('Maqueta Pop'));
    await tester.pumpAndSettle();

    expect(ctrl.projectId, 'proj_ui_1');
    expect(ctrl.projectName, 'Maqueta Pop');
    ctrl.dispose();
  });
}
