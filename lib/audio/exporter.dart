import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class AudioExporter {
  /// Opens the system save dialog and writes the WAV bytes.
  /// Returns the saved URI string (or null if cancelled).
  Future<String?> saveWavBytes(
    Uint8List wavBytes, {
    String fileName = 'mezcla.wav',
  }) async {
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Exportar mezcla WAV',
      fileName: fileName,
      bytes: wavBytes,
      mimeType: 'audio/wav',
    );
    return uri?.toString();
  }

  /// Writes WAV bytes to a temp file and opens the native share sheet.
  Future<void> shareWavBytes(
    Uint8List wavBytes, {
    String fileName = 'mezcla.wav',
  }) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/$fileName';
    final file = File(path);
    await file.writeAsBytes(wavBytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'audio/wav')],
        text: 'Mezcla exportada desde Pocket Studio',
      ),
    );
  }
}
