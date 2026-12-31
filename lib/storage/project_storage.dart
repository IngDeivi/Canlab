import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../audio/resample.dart';
import '../audio/wav.dart';
import '../models/project.dart';

class SavedProjectSummary {
  final String id;
  final String name;
  final DateTime updatedAt;
  final int trackCount;
  final int clipCount;
  final double durationSec;

  const SavedProjectSummary({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.trackCount,
    required this.clipCount,
    required this.durationSec,
  });
}

class LocalProjectStorage {
  final Future<Directory> Function() _rootDirProvider;

  LocalProjectStorage({Future<Directory> Function()? rootDirProvider})
      : _rootDirProvider = rootDirProvider ?? getApplicationDocumentsDirectory;

  Future<Directory> _projectsRoot() async {
    final root = await _rootDirProvider();
    final dir = Directory('${root.path}/canlab_projects');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<SavedProjectSummary> saveProject(Project project) async {
    final now = project.updatedAt ?? DateTime.now();
    final projectId = project.id.isNotEmpty
        ? project.id
        : 'proj_${now.millisecondsSinceEpoch}';
    final normalized = project.copyWith(id: projectId, updatedAt: now);

    final projectsRoot = await _projectsRoot();
    final projDir = Directory('${projectsRoot.path}/$projectId');
    final clipsDir = Directory('${projDir.path}/clips');
    if (!await clipsDir.exists()) {
      await clipsDir.create(recursive: true);
    }

    final referencedFiles = <String>{};
    int clipCount = 0;

    for (final track in normalized.tracks) {
      for (final clip in track.clips) {
        clipCount++;
        final fileName = '${clip.id}.wav';
        referencedFiles.add(fileName);
        final wavFile = File('${clipsDir.path}/$fileName');
        final expectedBytes = 44 + clip.samples.length * 2;
        bool needsWrite = true;
        if (await wavFile.exists()) {
          final stat = await wavFile.stat();
          if (stat.size == expectedBytes) {
            needsWrite = false;
          }
        }
        if (needsWrite) {
          final wavBytes = encodeWav(
            clip.samples,
            channels: 1,
            sampleRate: normalized.sampleRate,
          );
          await wavFile.writeAsBytes(wavBytes, flush: true);
        }
      }
    }

    // Prune orphaned clip WAV files no longer referenced by any track
    await for (final entity in clipsDir.list()) {
      if (entity is File) {
        final name = entity.uri.pathSegments.last;
        if (name.endsWith('.wav') && !referencedFiles.contains(name)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }

    // Atomic metadata write
    final jsonText = jsonEncode(normalized.toMetadataJson());
    final tmpFile = File('${projDir.path}/project.json.tmp');
    final metaFile = File('${projDir.path}/project.json');
    await tmpFile.writeAsString(jsonText, flush: true);
    if (await metaFile.exists()) {
      await metaFile.delete();
    }
    await tmpFile.rename(metaFile.path);

    return SavedProjectSummary(
      id: projectId,
      name: normalized.name,
      updatedAt: now,
      trackCount: normalized.tracks.length,
      clipCount: clipCount,
      durationSec: normalized.durationSec,
    );
  }

  Future<List<SavedProjectSummary>> listProjects() async {
    final projectsRoot = await _projectsRoot();
    final summaries = <SavedProjectSummary>[];

    await for (final entity in projectsRoot.list()) {
      if (entity is! Directory) continue;
      final metaFile = File('${entity.path}/project.json');
      if (!await metaFile.exists()) continue;
      try {
        final raw = await metaFile.readAsString();
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final id = (map['id'] as String?) ?? entity.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .last;
        final name = (map['name'] as String?) ?? 'Proyecto sin título';
        final updatedRaw = map['updatedAt'] as String?;
        final updatedAt = updatedRaw != null
            ? (DateTime.tryParse(updatedRaw)?.toLocal() ?? DateTime.now())
            : (await metaFile.stat()).modified;
        final tracksRaw = map['tracks'] as List<dynamic>? ?? const [];
        int clipCount = 0;
        for (final t in tracksRaw) {
          if (t is Map<String, dynamic>) {
            final clipsRaw = t['clips'] as List<dynamic>? ?? const [];
            clipCount += clipsRaw.length;
          }
        }
        final durationSec = (map['durationSec'] as num?)?.toDouble() ?? 0.0;

        summaries.add(SavedProjectSummary(
          id: id,
          name: name,
          updatedAt: updatedAt,
          trackCount: tracksRaw.length,
          clipCount: clipCount,
          durationSec: durationSec,
        ));
      } catch (_) {
        // Skip corrupt or incomplete project folders gracefully.
      }
    }

    summaries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return summaries;
  }

  Future<Project> loadProject(String projectId) async {
    final projectsRoot = await _projectsRoot();
    final projDir = Directory('${projectsRoot.path}/$projectId');
    final metaFile = File('${projDir.path}/project.json');
    if (!await metaFile.exists()) {
      throw const FormatException('No se encontró el proyecto guardado.');
    }

    final raw = await metaFile.readAsString();
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final sampleRate = (map['sampleRate'] as num?)?.toInt() ?? kSampleRate;
    final tracksRaw = map['tracks'] as List<dynamic>? ?? const [];
    final tracks = <Track>[];

    for (final tRaw in tracksRaw) {
      if (tRaw is! Map<String, dynamic>) continue;
      final clipsRaw = tRaw['clips'] as List<dynamic>? ?? const [];
      final clips = <Clip>[];
      for (final cRaw in clipsRaw) {
        if (cRaw is! Map<String, dynamic>) continue;
        final clipId = (cRaw['id'] as String?) ?? '';
        final clipName = (cRaw['name'] as String?) ?? 'Clip';
        final startSample = (cRaw['startSample'] as num?)?.toInt() ?? 0;
        final audioFileRel =
            (cRaw['audioFile'] as String?) ?? 'clips/$clipId.wav';
        final wavFile = File('${projDir.path}/$audioFileRel');
        if (!await wavFile.exists()) continue;

        final bytes = await wavFile.readAsBytes();
        final decoded = decodeWav(bytes);
        final mono = toMonoAtRate(
          decoded.interleaved,
          decoded.channels,
          decoded.sampleRate,
          sampleRate,
        );
        clips.add(Clip(
          id: clipId,
          name: clipName,
          samples: mono,
          startSample: startSample,
        ));
      }
      tracks.add(Track.fromMetadataJson(tRaw, clips));
    }

    final masterRaw = map['master'];
    final masterHistoryRaw = map['masterFxHistory'];
    final masterFxHistory = masterHistoryRaw is List<dynamic>
        ? masterHistoryRaw
            .whereType<Map<String, dynamic>>()
            .map(FxHistoryEntry.fromJson)
            .toList()
        : const <FxHistoryEntry>[];
    final membersRaw = map['memberIds'] as List<dynamic>? ?? const [];
    final updatedRaw = map['updatedAt'] as String?;

    return Project(
      id: (map['id'] as String?) ?? projectId,
      name: (map['name'] as String?) ?? 'Proyecto sin título',
      tracks: tracks,
      master: masterRaw is Map<String, dynamic>
          ? MasterFx.fromJson(masterRaw)
          : const MasterFx(),
      masterFxHistory: masterFxHistory,
      lyrics: (map['lyrics'] as String?) ?? '',
      sampleRate: sampleRate,
      bpm: ((map['bpm'] as num?)?.toInt() ?? 120).clamp(40, 240),
      updatedAt: updatedRaw != null ? DateTime.tryParse(updatedRaw)?.toLocal() : null,
      ownerId: map['ownerId'] as String?,
      memberIds: membersRaw.whereType<String>().toList(),
    );
  }

  Future<void> deleteProject(String projectId) async {
    final projectsRoot = await _projectsRoot();
    final projDir = Directory('${projectsRoot.path}/$projectId');
    if (await projDir.exists()) {
      await projDir.delete(recursive: true);
    }
  }
}
