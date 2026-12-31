import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/presets.dart';

class CustomFxPresetsStorage {
  final Future<Directory> Function() _rootDirProvider;

  CustomFxPresetsStorage({Future<Directory> Function()? rootDirProvider})
      : _rootDirProvider = rootDirProvider ?? getApplicationDocumentsDirectory;

  Future<File> _presetsFile() async {
    final root = await _rootDirProvider();
    return File('${root.path}/canlab_fx_presets.json');
  }

  Future<List<FxPreset>> loadPresets() async {
    try {
      final file = await _presetsFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return const [];
      final list = map['presets'];
      if (list is! List<dynamic>) return const [];
      final result = <FxPreset>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final preset = FxPreset.fromJson(item);
          if (preset.name.isNotEmpty) {
            result.add(preset);
          }
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePresets(List<FxPreset> presets) async {
    final root = await _rootDirProvider();
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    final payload = jsonEncode({
      'schemaVersion': 1,
      'presets': presets.map((p) => p.toJson()).toList(),
    });
    final tmpFile = File('${root.path}/canlab_fx_presets.json.tmp');
    final targetFile = File('${root.path}/canlab_fx_presets.json');
    await tmpFile.writeAsString(payload, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tmpFile.rename(targetFile.path);
  }
}
