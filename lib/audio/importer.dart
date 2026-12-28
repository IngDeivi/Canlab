import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models/project.dart';
import 'resample.dart';
import 'wav.dart';

class ImportedAudio {
  final String name;
  final Float32List samples; // mono at kSampleRate

  const ImportedAudio({
    required this.name,
    required this.samples,
  });
}

class AudioImporter {
  static const _channel = MethodChannel('pocket_studio/decoder');

  /// Picks an audio file and decodes it to mono 44.1 kHz Float32List.
  /// Returns null if the user cancels the picker.
  Future<ImportedAudio?> pickAndDecode() async {
    final file = await FilePicker.pickFile(
      type: FileType.audio,
    );
    if (file == null) return null;

    final displayName = _stripExtension(file.name);
    final lowerName = file.name.toLowerCase();

    if (lowerName.endsWith('.wav')) {
      final bytes = await file.readAsBytes();
      final decoded = decodeWav(bytes);
      final mono = toMonoAtRate(
        decoded.interleaved,
        decoded.channels,
        decoded.sampleRate,
        kSampleRate,
      );
      return ImportedAudio(name: displayName, samples: mono);
    }

    // Non-WAV: decode on Android via MediaExtractor + MediaCodec to temp WAV.
    // Pass local path when available, otherwise pass the content:// URI string.
    final inputArg = file.path ?? file.uri.toString();
    if (inputArg.isEmpty) {
      throw Exception('No se pudo acceder al archivo seleccionado.');
    }

    final dir = await getTemporaryDirectory();
    final tempOut =
        '${dir.path}/imp_${DateTime.now().millisecondsSinceEpoch}.wav';

    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'decodeToWav',
        {'input': inputArg, 'output': tempOut},
      );
      final outPath = (res?['path'] as String?) ?? tempOut;
      final outFile = File(outPath);
      if (!await outFile.exists()) {
        throw Exception('El decodificador no generó el archivo temporal.');
      }
      final bytes = await outFile.readAsBytes();
      final decoded = decodeWav(bytes);
      final mono = toMonoAtRate(
        decoded.interleaved,
        decoded.channels,
        decoded.sampleRate,
        kSampleRate,
      );
      return ImportedAudio(name: displayName, samples: mono);
    } finally {
      try {
        final f = File(tempOut);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}
