import 'dart:convert';
import 'dart:typed_data';

class TimedLyricLine {
  final double timeSec;
  final String text;

  const TimedLyricLine({
    required this.timeSec,
    required this.text,
  });
}

const int kMaxLyricsFileBytes = 1024 * 1024; // 1 MB

/// Decodes raw bytes from a `.txt` or `.lrc` lyrics file into normalized text.
/// Supports UTF-8 (with optional BOM) and falls back to Latin-1 for legacy files.
String decodeLyricsBytes(Uint8List bytes) {
  if (bytes.isEmpty) return '';
  if (bytes.length > kMaxLyricsFileBytes) {
    throw const FormatException('El archivo es demasiado grande (máximo 1 MB).');
  }

  final int probeLen = bytes.length < 4096 ? bytes.length : 4096;
  for (int i = 0; i < probeLen; i++) {
    if (bytes[i] == 0x00) {
      throw const FormatException(
        'El archivo seleccionado no es un archivo de texto válido (.txt o .lrc).',
      );
    }
  }

  final bool hasUtf8Bom = bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF;
  final Uint8List slice = hasUtf8Bom ? Uint8List.sublistView(bytes, 3) : bytes;

  String text;
  try {
    text = utf8.decode(slice, allowMalformed: false);
  } on FormatException {
    text = latin1.decode(slice);
  }

  return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}

final RegExp _kLrcTimestamp = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

/// Parses timestamped LRC lines (`[mm:ss]`, `[mm:ss.xx]`, `[mm:ss.xxx]`).
/// Returns an empty list for plain `.txt` lyrics without timestamps.
List<TimedLyricLine> parseLrcLines(String raw) {
  if (raw.isEmpty) return const [];
  final result = <TimedLyricLine>[];

  for (final line in raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
    final matches = _kLrcTimestamp.allMatches(line).toList();
    if (matches.isEmpty) continue;

    final cleaned = line.replaceAll(_kLrcTimestamp, '').trim();
    if (cleaned.isEmpty) continue;

    for (final m in matches) {
      final int mins = int.parse(m.group(1)!);
      final int secs = int.parse(m.group(2)!);
      final String? fracRaw = m.group(3);
      double fracSec = 0.0;
      if (fracRaw != null) {
        if (fracRaw.length == 1) {
          fracSec = int.parse(fracRaw) / 10.0;
        } else if (fracRaw.length == 2) {
          fracSec = int.parse(fracRaw) / 100.0;
        } else {
          fracSec = int.parse(fracRaw) / 1000.0;
        }
      }
      result.add(TimedLyricLine(
        timeSec: mins * 60.0 + secs + fracSec,
        text: cleaned,
      ));
    }
  }

  result.sort((a, b) => a.timeSec.compareTo(b.timeSec));
  return result;
}

/// Returns the index of the active LRC line for [currentSec], or -1 if before the first line.
int activeLrcLineIndex(List<TimedLyricLine> lines, double currentSec) {
  int active = -1;
  for (int i = 0; i < lines.length; i++) {
    if (lines[i].timeSec <= currentSec) {
      active = i;
    } else {
      break;
    }
  }
  return active;
}
