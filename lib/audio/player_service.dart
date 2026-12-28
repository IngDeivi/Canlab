import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

class PlayerService {
  final AudioPlayer _player = AudioPlayer();
  String? _loadedPath;

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  bool get isPlaying => _player.playing;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;

  /// Loads a freshly rendered WAV file. Always uses a new path to avoid caching stale audio.
  Future<void> loadFile(String path) async {
    final oldPath = _loadedPath;
    _loadedPath = path;
    await _player.setFilePath(path);
    if (oldPath != null && oldPath != path) {
      try {
        final f = File(oldPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> play({Duration? from}) async {
    if (_loadedPath == null) return;
    if (from != null) {
      await _player.seek(from);
    }
    await _player.play();
  }

  Future<void> pause() async {
    await _player.pause();
  }

  Future<void> stop() async {
    await _player.stop();
  }

  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  Future<void> dispose() async {
    await _player.dispose();
    if (_loadedPath != null) {
      try {
        final f = File(_loadedPath!);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
