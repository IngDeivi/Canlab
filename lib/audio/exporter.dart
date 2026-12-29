import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

enum ExportFormat { wav, mp3 }

extension ExportFormatInfo on ExportFormat {
  String get extension => this == ExportFormat.mp3 ? 'mp3' : 'wav';
  String get mimeType =>
      this == ExportFormat.mp3 ? 'audio/mpeg' : 'audio/wav';
  String get label => this == ExportFormat.mp3 ? 'MP3' : 'WAV';
}

const List<int> kMp3Bitrates = [128, 192, 320];

class AudioExporter {
  static const _encoderChannel = MethodChannel('pocket_studio/encoder');
  final Future<Directory> Function() _tempDirProvider;

  AudioExporter({Future<Directory> Function()? tempDirProvider})
      : _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  /// Encodes 16-bit PCM WAV bytes to MP3 using the native Shine encoder.
  Future<Uint8List> encodeWavToMp3(
    Uint8List wavBytes, {
    int bitrateKbps = 192,
  }) async {
    final dir = await _tempDirProvider();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final wavFile = File('${dir.path}/exp_$stamp.wav');
    final mp3File = File('${dir.path}/exp_$stamp.mp3');

    try {
      await wavFile.writeAsBytes(wavBytes, flush: true);
      final res = await _encoderChannel.invokeMapMethod<String, dynamic>(
        'encodeWavToMp3',
        {
          'wavPath': wavFile.path,
          'mp3Path': mp3File.path,
          'bitrateKbps': bitrateKbps,
        },
      );
      final outPath = (res?['path'] as String?) ?? mp3File.path;
      final outFile = File(outPath);
      if (!await outFile.exists()) {
        throw Exception('El codificador MP3 no generó el archivo.');
      }
      return await outFile.readAsBytes();
    } finally {
      try {
        if (await wavFile.exists()) await wavFile.delete();
      } catch (_) {}
      try {
        if (await mp3File.exists()) await mp3File.delete();
      } catch (_) {}
    }
  }

  /// Opens the system save dialog and writes the encoded audio bytes.
  /// Returns the saved URI string (or null if cancelled).
  Future<String?> saveAudioBytes(
    Uint8List bytes, {
    required ExportFormat format,
    String baseName = 'mezcla',
  }) async {
    final fileName = '$baseName.${format.extension}';
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Exportar mezcla ${format.label}',
      fileName: fileName,
      bytes: bytes,
      mimeType: format.mimeType,
    );
    return uri?.toString();
  }

  /// Writes audio bytes to a temp file and opens the native share sheet.
  Future<void> shareAudioBytes(
    Uint8List bytes, {
    required ExportFormat format,
    String baseName = 'mezcla',
  }) async {
    final dir = await _tempDirProvider();
    final fileName = '$baseName.${format.extension}';
    final path = '${dir.path}/$fileName';
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: format.mimeType)],
        text: 'Mezcla exportada desde Canlab',
      ),
    );
  }

  Future<String?> saveWavBytes(
    Uint8List wavBytes, {
    String fileName = 'mezcla.wav',
  }) {
    final baseName =
        fileName.endsWith('.wav') ? fileName.substring(0, fileName.length - 4) : fileName;
    return saveAudioBytes(
      wavBytes,
      format: ExportFormat.wav,
      baseName: baseName,
    );
  }

  Future<void> shareWavBytes(
    Uint8List wavBytes, {
    String fileName = 'mezcla.wav',
  }) {
    final baseName =
        fileName.endsWith('.wav') ? fileName.substring(0, fileName.length - 4) : fileName;
    return shareAudioBytes(
      wavBytes,
      format: ExportFormat.wav,
      baseName: baseName,
    );
  }
}
