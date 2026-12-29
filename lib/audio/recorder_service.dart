import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/project.dart';
import 'resample.dart';
import 'wav.dart';

class RecorderService {
  static const _channel = MethodChannel('pocket_studio/recorder');

  String? _currentPath;
  Timer? _ampTimer;
  final _levelController = StreamController<double>.broadcast();

  Stream<double> get levelStream => _levelController.stream;

  Future<bool> hasPermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  Future<void> startRecording({bool monitor = false}) async {
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/rec_${DateTime.now().millisecondsSinceEpoch}.wav';
    _currentPath = path;

    await _channel.invokeMethod<void>('start', {
      'path': path,
      'sampleRate': kSampleRate,
      'monitor': monitor,
    });

    _ampTimer?.cancel();
    _ampTimer = Timer.periodic(const Duration(milliseconds: 60), (_) async {
      try {
        final level = await _channel.invokeMethod<double>('getAmplitude');
        if (!_levelController.isClosed && level != null) {
          _levelController.add(level.clamp(0.0, 1.0));
        }
      } catch (_) {}
    });
  }

  Future<void> setMonitorEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setMonitor', {'enabled': enabled});
    } catch (_) {}
  }

  Future<Float32List?> stopRecording() async {
    _ampTimer?.cancel();
    _ampTimer = null;
    if (!_levelController.isClosed) {
      _levelController.add(0.0);
    }

    String? path = _currentPath;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('stop');
      path = (res?['path'] as String?) ?? _currentPath;
    } finally {
      _currentPath = null;
    }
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
    _ampTimer?.cancel();
    await _levelController.close();
  }
}
