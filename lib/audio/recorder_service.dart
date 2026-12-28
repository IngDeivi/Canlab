import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../models/project.dart';
import 'resample.dart';
import 'wav.dart';

class RecorderService {
  final AudioRecorder _recorder = AudioRecorder();
  String? _currentPath;
  StreamSubscription<Amplitude>? _ampSub;
  final _levelController = StreamController<double>.broadcast();

  Stream<double> get levelStream => _levelController.stream;

  Future<bool> hasPermission() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) return false;
    return await _recorder.hasPermission();
  }

  Future<void> startRecording() async {
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/rec_${DateTime.now().millisecondsSinceEpoch}.wav';
    _currentPath = path;

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: kSampleRate,
        numChannels: 1,
      ),
      path: path,
    );

    _ampSub?.cancel();
    _ampSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 60))
        .listen((amp) {
      // amp.current is in dBFS roughly -60..0
      final normalized = ((amp.current + 60.0) / 60.0).clamp(0.0, 1.0);
      _levelController.add(normalized);
    });
  }

  Future<Float32List?> stopRecording() async {
    _ampSub?.cancel();
    _ampSub = null;
    _levelController.add(0.0);

    final path = await _recorder.stop() ?? _currentPath;
    _currentPath = null;
    if (path == null) return null;

    final file = File(path);
    if (!await file.exists()) return null;
    try {
      final bytes = await file.readAsBytes();
      final decoded = decodeWav(bytes);
      return toMonoAtRate(
        decoded.interleaved,
        decoded.channels,
        decoded.sampleRate,
        kSampleRate,
      );
    } finally {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    _ampSub?.cancel();
    await _levelController.close();
    await _recorder.dispose();
  }
}
