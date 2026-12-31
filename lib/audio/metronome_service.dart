import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../models/project.dart';
import 'dsp/metronome.dart';

class MetronomeService {
  final AudioPlayer _player = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );

  int? _cachedBpm;
  String? _cachedPath;

  Future<void> _ensureBarLoaded(int bpm) async {
    final int safeBpm = bpm.clamp(40, 240);
    if (_cachedBpm == safeBpm && _cachedPath != null) {
      return;
    }
    final oldPath = _cachedPath;
    final wavBytes = generateMetronomeBarWav(bpm: safeBpm);
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/met_${safeBpm}_${DateTime.now().microsecondsSinceEpoch}.wav';
    await File(path).writeAsBytes(wavBytes, flush: true);

    await _player.setFilePath(path);
    _cachedBpm = safeBpm;
    _cachedPath = path;

    if (oldPath != null && oldPath != path) {
      try {
        final f = File(oldPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> startLoop({required int bpm, required int fromSample}) async {
    await _ensureBarLoaded(bpm);
    await _player.setLoopMode(LoopMode.one);
    final int barLen = barLengthSamples(bpm);
    final int phaseSample = barLen > 0 ? (fromSample % barLen) : 0;
    final phaseDur = Duration(
      microseconds: (phaseSample * 1000000.0 / kSampleRate).round(),
    );
    await _player.seek(phaseDur);
    unawaited(_player.play());
  }

  Future<void> seekToSample(int sample, {required int bpm}) async {
    if (_cachedBpm != bpm.clamp(40, 240)) return;
    final int barLen = barLengthSamples(bpm);
    final int phaseSample = barLen > 0 ? (sample % barLen) : 0;
    final phaseDur = Duration(
      microseconds: (phaseSample * 1000000.0 / kSampleRate).round(),
    );
    await _player.seek(phaseDur);
  }

  Future<void> playSingleBar({required int bpm}) async {
    await _ensureBarLoaded(bpm);
    await _player.setLoopMode(LoopMode.off);
    await _player.seek(Duration.zero);
    unawaited(_player.play());
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _player.dispose();
    if (_cachedPath != null) {
      try {
        final f = File(_cachedPath!);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
