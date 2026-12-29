import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/exporter.dart';
import '../audio/importer.dart';
import '../audio/mixer.dart';
import '../audio/player_service.dart';
import '../audio/recorder_service.dart';
import '../audio/wav.dart';
import '../models/project.dart';
import '../storage/project_storage.dart';

const List<int> _kTrackColors = [
  0xFF00C4B4,
  0xFF7C4DFF,
  0xFFFF6E40,
  0xFF29B6F6,
  0xFF66BB6A,
  0xFFFFCA28,
  0xFFEC407A,
];

class _TrackCache {
  Float32List? autoPitchBuffer;
  Float32List? processedBuffer;
}

class ProjectController extends ChangeNotifier {
  Project _project = const Project();
  String? _selectedTrackId;
  String? _selectedClipId;
  String? _selectedClipTrackId;
  int _playheadSample = 0;
  int _recordStartSample = 0;
  double _latencyCompMs = 0.0;
  double _pixelsPerSecond = 60.0;
  double _inputLevel = 0.0;
  bool _monitorEnabled = false;

  bool _isPlaying = false;
  bool _isRecording = false;
  bool _isRendering = false;
  bool _isSaving = false;
  bool _isLoadingProject = false;
  bool _hasUnsavedChanges = false;
  bool _isDirty = true;
  int _renderGeneration = 0;
  int _nextId = 1;

  Timer? _debounceTimer;
  Timer? _recordTimer;
  DateTime? _recordStartTime;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<double>? _levelSub;

  final Map<String, _TrackCache> _caches = {};
  final bool _audioEnabled;
  RecorderService? _recorder;
  PlayerService? _player;
  final AudioImporter _importer = AudioImporter();
  final AudioExporter _exporter = AudioExporter();
  final LocalProjectStorage _storage;

  ProjectController({
    bool initializeAudio = true,
    LocalProjectStorage? storage,
  })  : _audioEnabled = initializeAudio,
        _storage = storage ?? LocalProjectStorage() {
    if (initializeAudio) {
      final player = PlayerService();
      final recorder = RecorderService();
      _player = player;
      _recorder = recorder;

      _posSub = player.positionStream.listen((pos) {
        if (_isPlaying) {
          _playheadSample =
              (pos.inMicroseconds * kSampleRate / 1000000.0).round();
          notifyListeners();
        }
      });
      _stateSub = player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed && _isPlaying) {
          _isPlaying = false;
          _playheadSample = 0;
          player.pause();
          player.seek(Duration.zero);
          notifyListeners();
        }
      });
      _levelSub = recorder.levelStream.listen((lvl) {
        if (_isRecording) {
          _inputLevel = lvl;
          notifyListeners();
        }
      });
    }
    // Start with one vocal track ready to record (not marked unsaved yet)
    addTrack(name: 'Voz 1', markUnsaved: false);
  }

  // Getters
  Project get project => _project;
  String get projectId => _project.id;
  String get projectName => _project.name;
  bool get isSavedProject => _project.id.isNotEmpty;
  bool get hasUnsavedChanges => _hasUnsavedChanges;
  bool get isSaving => _isSaving;
  bool get isLoadingProject => _isLoadingProject;
  List<Track> get tracks => _project.tracks;
  MasterFx get masterFx => _project.master;
  String? get selectedTrackId => _selectedTrackId;
  String? get selectedClipId => _selectedClipId;
  String? get selectedClipTrackId => _selectedClipTrackId;
  int get playheadSample => _playheadSample;
  double get latencyCompMs => _latencyCompMs;
  double get pixelsPerSecond => _pixelsPerSecond;
  double get inputLevel => _inputLevel;
  bool get monitorEnabled => _monitorEnabled;
  bool get isPlaying => _isPlaying;
  bool get isRecording => _isRecording;
  bool get isRendering => _isRendering;
  bool get hasAudio => _project.totalSamples > 0;

  Track? get selectedTrack {
    if (_selectedTrackId == null) return null;
    for (final t in _project.tracks) {
      if (t.id == _selectedTrackId) return t;
    }
    return null;
  }

  Clip? get selectedClip {
    if (_selectedClipId == null || _selectedClipTrackId == null) return null;
    for (final t in _project.tracks) {
      if (t.id == _selectedClipTrackId) {
        for (final c in t.clips) {
          if (c.id == _selectedClipId) return c;
        }
      }
    }
    return null;
  }

  String _genId(String prefix) => '${prefix}_${_nextId++}';

  void selectTrack(String id) {
    if (_selectedTrackId == id) return;
    _selectedTrackId = id;
    notifyListeners();
  }

  void selectClip(String trackId, String clipId) {
    if (_selectedTrackId == trackId &&
        _selectedClipTrackId == trackId &&
        _selectedClipId == clipId) {
      return;
    }
    _selectedTrackId = trackId;
    _selectedClipTrackId = trackId;
    _selectedClipId = clipId;
    notifyListeners();
  }

  void clearClipSelection() {
    if (_selectedClipId == null && _selectedClipTrackId == null) return;
    _selectedClipId = null;
    _selectedClipTrackId = null;
    notifyListeners();
  }

  void setLatencyCompMs(double ms) {
    _latencyCompMs = ms.clamp(0.0, 300.0);
    notifyListeners();
  }

  void setZoom(double pps) {
    final clamped = pps.clamp(15.0, 600.0);
    if ((clamped - _pixelsPerSecond).abs() < 0.01) return;
    _pixelsPerSecond = clamped;
    notifyListeners();
  }

  Future<void> toggleMonitor() async {
    _monitorEnabled = !_monitorEnabled;
    notifyListeners();
    if (_isRecording) {
      await _recorder?.setMonitorEnabled(_monitorEnabled);
    }
  }

  void setProjectName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _project.name) return;
    _project = _project.copyWith(name: trimmed);
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  Future<String?> saveCurrentProject({
    String? name,
    String? ownerId,
    bool saveAsNew = false,
  }) async {
    if (_isSaving) return null;
    _isSaving = true;
    notifyListeners();
    try {
      final now = DateTime.now();
      final nextId = (saveAsNew || _project.id.isEmpty)
          ? 'proj_${now.millisecondsSinceEpoch}'
          : _project.id;
      final trimmedName = name?.trim();
      final nextName =
          (trimmedName != null && trimmedName.isNotEmpty)
              ? trimmedName
              : _project.name;

      final toSave = _project.copyWith(
        id: nextId,
        name: nextName,
        updatedAt: now,
        ownerId: _project.ownerId ?? ownerId,
      );
      await _storage.saveProject(toSave);
      _project = toSave;
      _hasUnsavedChanges = false;
      return null;
    } catch (e) {
      return 'Error al guardar el proyecto: $e';
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  Future<List<SavedProjectSummary>> listSavedProjects() {
    return _storage.listProjects();
  }

  Future<String?> openSavedProject(String projectId) async {
    if (_isLoadingProject || _isRecording) return null;
    if (_isPlaying) {
      await _player?.pause();
      _isPlaying = false;
    }
    _debounceTimer?.cancel();
    _isLoadingProject = true;
    notifyListeners();
    try {
      final loaded = await _storage.loadProject(projectId);
      _caches.clear();
      _project = loaded;
      _playheadSample = 0;
      _selectedClipId = null;
      _selectedClipTrackId = null;
      _selectedTrackId =
          loaded.tracks.isNotEmpty ? loaded.tracks.first.id : null;
      _bumpNextId(loaded);
      _isDirty = true;
      _hasUnsavedChanges = false;
      notifyListeners();
      if (_audioEnabled && hasAudio) {
        unawaited(_renderPreview());
      }
      return null;
    } catch (e) {
      return 'Error al abrir el proyecto: $e';
    } finally {
      _isLoadingProject = false;
      notifyListeners();
    }
  }

  Future<String?> deleteSavedProject(String projectId) async {
    try {
      await _storage.deleteProject(projectId);
      if (_project.id == projectId) {
        _project = _project.copyWith(id: '');
        _hasUnsavedChanges = true;
        notifyListeners();
      }
      return null;
    } catch (e) {
      return 'Error al eliminar el proyecto: $e';
    }
  }

  Future<void> createNewProject({String name = 'Proyecto sin título'}) async {
    if (_isRecording) return;
    if (_isPlaying) {
      await _player?.pause();
      _isPlaying = false;
    }
    _debounceTimer?.cancel();
    _caches.clear();
    _project = Project(name: name);
    _playheadSample = 0;
    _selectedTrackId = null;
    _selectedClipId = null;
    _selectedClipTrackId = null;
    _isDirty = true;
    addTrack(name: 'Voz 1', markUnsaved: false);
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  void _bumpNextId(Project project) {
    int maxNum = _nextId;
    final regex = RegExp(r'_(\d+)$');
    void check(String id) {
      final m = regex.firstMatch(id);
      if (m != null) {
        final n = int.tryParse(m.group(1)!);
        if (n != null && n + 1 > maxNum) {
          maxNum = n + 1;
        }
      }
    }

    for (final t in project.tracks) {
      check(t.id);
      for (final c in t.clips) {
        check(c.id);
      }
    }
    _nextId = maxNum;
  }

  Track addTrack({String? name, List<Clip>? clips, bool markUnsaved = true}) {
    final idx = _project.tracks.length;
    final id = _genId('trk');
    final track = Track(
      id: id,
      name: name ?? 'Pista ${idx + 1}',
      clips: clips ?? const [],
      colorValue: _kTrackColors[idx % _kTrackColors.length],
    );
    _project = _project.copyWith(tracks: [..._project.tracks, track]);
    _selectedTrackId = id;
    _caches[id] = _TrackCache();
    _markDirty(
      scheduleRender: clips != null && clips.isNotEmpty,
      markUnsaved: markUnsaved,
    );
    return track;
  }

  void removeTrack(String id) {
    final next = _project.tracks.where((t) => t.id != id).toList();
    _caches.remove(id);
    _project = _project.copyWith(tracks: next);
    if (_selectedTrackId == id) {
      _selectedTrackId = next.isNotEmpty ? next.first.id : null;
    }
    if (_selectedClipTrackId == id) {
      _selectedClipTrackId = null;
      _selectedClipId = null;
    }
    _markDirty();
  }

  void renameTrack(String id, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _updateTrack(id, (t) => t.copyWith(name: trimmed), invalidateFx: false);
  }

  void setTrackVolume(String id, double volume) {
    _updateTrack(id, (t) => t.copyWith(volume: volume.clamp(0.0, 1.5)),
        invalidateFx: false);
  }

  void setTrackPan(String id, double pan) {
    _updateTrack(id, (t) => t.copyWith(pan: pan.clamp(-1.0, 1.0)),
        invalidateFx: false);
  }

  void toggleMute(String id) {
    _updateTrack(id, (t) => t.copyWith(mute: !t.mute), invalidateFx: false);
  }

  void toggleSolo(String id) {
    _updateTrack(id, (t) => t.copyWith(solo: !t.solo), invalidateFx: false);
  }

  void updateTrackFx(String id, TrackFx fx) {
    _updateTrack(id, (t) => t.copyWith(fx: fx),
        invalidateAutoPitch: false, invalidateFx: true);
  }

  void updateTrackAutoPitch(String id, AutoPitchSettings ap) {
    _updateTrack(id, (t) => t.copyWith(autoPitch: ap),
        invalidateAutoPitch: true, invalidateFx: true);
  }

  void updateMasterFx(MasterFx fx) {
    _project = _project.copyWith(master: fx);
    _markDirty();
  }

  void moveClip(String trackId, String clipId, int newStartSample) {
    final clamped = newStartSample < 0 ? 0 : newStartSample;
    _updateTrack(
      trackId,
      (t) => t.copyWith(
        clips: t.clips
            .map((c) => c.id == clipId ? c.copyWith(startSample: clamped) : c)
            .toList(),
      ),
      invalidateAutoPitch: true,
      invalidateFx: true,
    );
  }

  void renameClip(String trackId, String clipId, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _updateTrack(
      trackId,
      (t) => t.copyWith(
        clips: t.clips
            .map((c) => c.id == clipId ? c.copyWith(name: trimmed) : c)
            .toList(),
      ),
      invalidateAutoPitch: false,
      invalidateFx: false,
    );
  }

  Clip? removeClip(String trackId, String clipId) {
    Clip? removed;
    for (final t in _project.tracks) {
      if (t.id == trackId) {
        for (final c in t.clips) {
          if (c.id == clipId) {
            removed = c;
            break;
          }
        }
        break;
      }
    }
    if (removed == null) return null;

    if (_selectedClipTrackId == trackId && _selectedClipId == clipId) {
      _selectedClipTrackId = null;
      _selectedClipId = null;
    }

    _updateTrack(
      trackId,
      (t) => t.copyWith(
        clips: t.clips.where((c) => c.id != clipId).toList(),
      ),
      invalidateAutoPitch: true,
      invalidateFx: true,
    );

    if (!hasAudio && _isPlaying) {
      _isPlaying = false;
      _player?.pause();
      notifyListeners();
    }
    return removed;
  }

  void restoreClip(String trackId, Clip clip) {
    final exists = _project.tracks.any((t) => t.id == trackId);
    if (!exists) return;
    _updateTrack(
      trackId,
      (t) => t.copyWith(clips: [...t.clips, clip]),
      invalidateAutoPitch: true,
      invalidateFx: true,
    );
  }

  void _updateTrack(
    String id,
    Track Function(Track) fn, {
    bool invalidateAutoPitch = false,
    bool invalidateFx = true,
  }) {
    final next = _project.tracks.map((t) => t.id == id ? fn(t) : t).toList();
    _project = _project.copyWith(tracks: next);
    final cache = _caches.putIfAbsent(id, () => _TrackCache());
    if (invalidateAutoPitch) {
      cache.autoPitchBuffer = null;
      cache.processedBuffer = null;
    } else if (invalidateFx) {
      cache.processedBuffer = null;
    }
    _markDirty(scheduleRender: invalidateAutoPitch || invalidateFx);
  }

  void _markDirty({bool scheduleRender = true, bool markUnsaved = true}) {
    if (scheduleRender) {
      _isDirty = true;
    }
    if (markUnsaved) {
      _hasUnsavedChanges = true;
    }
    notifyListeners();
    if (!scheduleRender || !_audioEnabled) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!_isRecording && hasAudio) {
        _renderPreview();
      }
    });
  }

  MixJob _buildMixJob() {
    final jobs = _project.tracks.map((t) {
      final cache = _caches.putIfAbsent(t.id, () => _TrackCache());
      return TrackMixJob(
        id: t.id,
        clips: t.clips
            .map((c) => ClipData(samples: c.samples, startSample: c.startSample))
            .toList(),
        volume: t.volume,
        pan: t.pan,
        mute: t.mute,
        solo: t.solo,
        fx: t.fx,
        autoPitch: t.autoPitch,
        cachedAutoPitch: cache.autoPitchBuffer,
        cachedProcessed: cache.processedBuffer,
      );
    }).toList();

    return MixJob(
      tracks: jobs,
      master: _project.master,
      sampleRate: _project.sampleRate,
    );
  }

  void _storeCaches(List<TrackRenderOutput> outputs) {
    for (final out in outputs) {
      final cache = _caches.putIfAbsent(out.id, () => _TrackCache());
      cache.autoPitchBuffer = out.autoPitchBuffer;
      cache.processedBuffer = out.processedBuffer;
    }
  }

  Future<MixResult?> _renderMixInIsolate() async {
    final gen = ++_renderGeneration;
    _isRendering = true;
    notifyListeners();
    try {
      final job = _buildMixJob();
      final result = await Isolate.run(() => renderMix(job));
      if (gen != _renderGeneration) return null;
      _storeCaches(result.trackOutputs);
      _isDirty = false;
      return result;
    } finally {
      if (gen == _renderGeneration) {
        _isRendering = false;
        notifyListeners();
      }
    }
  }

  Future<bool> _renderPreview() async {
    final player = _player;
    if (player == null || !hasAudio) {
      _isDirty = false;
      return false;
    }
    final result = await _renderMixInIsolate();
    if (result == null || result.frameCount == 0) return false;

    final wavBytes = encodeWav(
      result.stereoInterleaved,
      channels: 2,
      sampleRate: result.sampleRate,
    );
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/mix_${DateTime.now().microsecondsSinceEpoch}.wav';
    await File(path).writeAsBytes(wavBytes, flush: true);
    await player.loadFile(path);
    return true;
  }

  Future<void> seek(int sample) async {
    _playheadSample = sample < 0 ? 0 : sample;
    final dur = Duration(
      microseconds: (_playheadSample * 1000000.0 / kSampleRate).round(),
    );
    if (_isPlaying) {
      await _player?.seek(dur);
    }
    notifyListeners();
  }

  Future<void> rewind() async {
    await seek(0);
  }

  Future<void> togglePlayPause() async {
    final player = _player;
    if (_isRecording || player == null) return;
    if (_isPlaying) {
      await player.pause();
      _isPlaying = false;
      notifyListeners();
      return;
    }

    if (!hasAudio) return;
    if (_isDirty) {
      final ok = await _renderPreview();
      if (!ok) return;
    }

    final startDur = Duration(
      microseconds: (_playheadSample * 1000000.0 / kSampleRate).round(),
    );
    _isPlaying = true;
    notifyListeners();
    await player.play(from: startDur);
  }

  Future<String?> toggleRecord() async {
    if (_isRecording) {
      return await _stopRecording();
    } else {
      return await _startRecording();
    }
  }

  Future<String?> _startRecording() async {
    final recorder = _recorder;
    final player = _player;
    if (recorder == null || player == null) {
      return 'El audio no está disponible en este entorno.';
    }

    final granted = await recorder.hasPermission();
    if (!granted) {
      return 'Permiso de micrófono denegado.';
    }

    if (selectedTrack == null) {
      addTrack();
    }

    clearClipSelection();

    if (_isPlaying) {
      await player.pause();
      _isPlaying = false;
    }

    _recordStartSample = _playheadSample;

    // Render backing mix before starting simultaneous overdub playback + recording
    if (hasAudio && _isDirty) {
      await _renderPreview();
    }

    final startDur = Duration(
      microseconds: (_recordStartSample * 1000000.0 / kSampleRate).round(),
    );
    if (hasAudio) {
      await player.play(from: startDur);
    }

    try {
      await recorder.startRecording(monitor: _monitorEnabled);
    } catch (e) {
      await player.pause();
      return 'No se pudo iniciar la grabación: $e';
    }

    _isRecording = true;
    _recordStartTime = DateTime.now();
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (_isRecording && _recordStartTime != null) {
        final elapsedUs =
            DateTime.now().difference(_recordStartTime!).inMicroseconds;
        _playheadSample =
            _recordStartSample + (elapsedUs * kSampleRate / 1000000.0).round();
        notifyListeners();
      }
    });
    notifyListeners();
    return null;
  }

  Future<String?> _stopRecording() async {
    _recordTimer?.cancel();
    _recordTimer = null;
    _isRecording = false;
    _inputLevel = 0.0;

    final player = _player;
    final recorder = _recorder;
    if (player != null && player.isPlaying) {
      await player.pause();
    }

    final samples = await recorder?.stopRecording();
    if (samples == null || samples.isEmpty) {
      notifyListeners();
      return 'La grabación no capturó audio.';
    }

    final target = selectedTrack ?? addTrack();
    final compSamples = (_latencyCompMs * 0.001 * kSampleRate).round();
    int startSample = _recordStartSample - compSamples;
    if (startSample < 0) startSample = 0;

    final clip = Clip(
      id: _genId('clip'),
      name: 'Toma ${target.clips.length + 1}',
      samples: samples,
      startSample: startSample,
    );

    _updateTrack(
      target.id,
      (t) => t.copyWith(clips: [...t.clips, clip]),
      invalidateAutoPitch: true,
      invalidateFx: true,
    );
    _playheadSample = _recordStartSample;
    notifyListeners();
    return null;
  }

  Future<String?> importAudio() async {
    try {
      final imported = await _importer.pickAndDecode();
      if (imported == null) return null;
      if (imported.samples.isEmpty) {
        return 'El archivo de audio está vacío.';
      }
      final clip = Clip(
        id: _genId('clip'),
        name: imported.name,
        samples: imported.samples,
        startSample: 0,
      );
      addTrack(name: imported.name, clips: [clip]);
      return null;
    } catch (e) {
      return 'Error al importar audio: $e';
    }
  }

  Future<Uint8List?> _renderForExport({
    ExportFormat format = ExportFormat.wav,
    int mp3BitrateKbps = 192,
  }) async {
    if (!hasAudio) return null;
    final result = await _renderMixInIsolate();
    if (result == null || result.frameCount == 0) return null;
    final wavBytes = encodeWav(
      result.stereoInterleaved,
      channels: 2,
      sampleRate: result.sampleRate,
    );
    if (format == ExportFormat.wav) {
      return wavBytes;
    }

    _isRendering = true;
    notifyListeners();
    try {
      return await _exporter.encodeWavToMp3(
        wavBytes,
        bitrateKbps: mp3BitrateKbps,
      );
    } finally {
      _isRendering = false;
      notifyListeners();
    }
  }

  Future<String?> exportSave({
    ExportFormat format = ExportFormat.wav,
    int mp3BitrateKbps = 192,
  }) async {
    try {
      final bytes = await _renderForExport(
        format: format,
        mp3BitrateKbps: mp3BitrateKbps,
      );
      if (bytes == null) return 'No hay audio para exportar.';
      final path = await _exporter.saveAudioBytes(bytes, format: format);
      if (path == null) return null; // cancelled
      return 'OK:$path';
    } catch (e) {
      return 'Error al exportar: $e';
    }
  }

  Future<String?> exportShare({
    ExportFormat format = ExportFormat.wav,
    int mp3BitrateKbps = 192,
  }) async {
    try {
      final bytes = await _renderForExport(
        format: format,
        mp3BitrateKbps: mp3BitrateKbps,
      );
      if (bytes == null) return 'No hay audio para compartir.';
      await _exporter.shareAudioBytes(bytes, format: format);
      return null;
    } catch (e) {
      return 'Error al compartir: $e';
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _recordTimer?.cancel();
    _posSub?.cancel();
    _stateSub?.cancel();
    _levelSub?.cancel();
    _recorder?.dispose();
    _player?.dispose();
    super.dispose();
  }
}
