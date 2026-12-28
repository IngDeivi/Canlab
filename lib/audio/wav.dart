import 'dart:typed_data';

class DecodedWav {
  final Float32List interleaved;
  final int channels;
  final int sampleRate;

  const DecodedWav({
    required this.interleaved,
    required this.channels,
    required this.sampleRate,
  });

  int get frameCount => channels > 0 ? interleaved.length ~/ channels : 0;
}

/// Encodes interleaved normalized float samples (-1..1) as a 16-bit PCM WAV file.
Uint8List encodeWav(
  Float32List interleaved, {
  required int channels,
  required int sampleRate,
}) {
  final int numSamples = interleaved.length;
  final int dataSize = numSamples * 2;
  final int fileSize = 44 + dataSize;
  final bytes = Uint8List(fileSize);
  final bd = ByteData.sublistView(bytes);

  // RIFF header
  bytes[0] = 0x52; // R
  bytes[1] = 0x49; // I
  bytes[2] = 0x46; // F
  bytes[3] = 0x46; // F
  bd.setUint32(4, 36 + dataSize, Endian.little);
  bytes[8] = 0x57; // W
  bytes[9] = 0x41; // A
  bytes[10] = 0x56; // V
  bytes[11] = 0x45; // E

  // fmt chunk
  bytes[12] = 0x66; // f
  bytes[13] = 0x6D; // m
  bytes[14] = 0x74; // t
  bytes[15] = 0x20; // space
  bd.setUint32(16, 16, Endian.little); // PCM chunk size
  bd.setUint16(20, 1, Endian.little); // audio format = PCM
  bd.setUint16(22, channels, Endian.little);
  bd.setUint32(24, sampleRate, Endian.little);
  final int byteRate = sampleRate * channels * 2;
  final int blockAlign = channels * 2;
  bd.setUint32(28, byteRate, Endian.little);
  bd.setUint16(32, blockAlign, Endian.little);
  bd.setUint16(34, 16, Endian.little); // bits per sample

  // data chunk
  bytes[36] = 0x64; // d
  bytes[37] = 0x61; // a
  bytes[38] = 0x74; // t
  bytes[39] = 0x61; // a
  bd.setUint32(40, dataSize, Endian.little);

  int offset = 44;
  for (int i = 0; i < numSamples; i++) {
    double s = interleaved[i];
    if (!s.isFinite) s = 0.0;
    if (s > 1.0) s = 1.0;
    if (s < -1.0) s = -1.0;
    int pcm = (s * 32767.0).round();
    if (pcm > 32767) pcm = 32767;
    if (pcm < -32768) pcm = -32768;
    bd.setInt16(offset, pcm, Endian.little);
    offset += 2;
  }

  return bytes;
}

/// Decodes PCM 16/24/32-bit int or 32-bit IEEE float WAV (including WAVE_FORMAT_EXTENSIBLE).
/// Skips unknown chunks (e.g. LIST, JUNK, cue, smpl) and handles odd chunk padding.
DecodedWav decodeWav(Uint8List bytes) {
  if (bytes.length < 12) {
    throw const FormatException('Archivo WAV inválido (demasiado corto).');
  }
  final bd = ByteData.sublistView(bytes);
  if (!_matchTag(bytes, 0, 'RIFF') || !_matchTag(bytes, 8, 'WAVE')) {
    throw const FormatException('Archivo WAV inválido (cabecera RIFF/WAVE).');
  }

  int audioFormat = 0;
  int channels = 0;
  int sampleRate = 0;
  int bitsPerSample = 0;
  int dataOffset = -1;
  int dataSize = 0;

  int pos = 12;
  while (pos + 8 <= bytes.length) {
    final int chunkSize = bd.getUint32(pos + 4, Endian.little);
    final int payload = pos + 8;

    if (_matchTag(bytes, pos, 'fmt ')) {
      if (payload + 16 > bytes.length) {
        throw const FormatException('Chunk fmt truncado.');
      }
      audioFormat = bd.getUint16(payload, Endian.little);
      channels = bd.getUint16(payload + 2, Endian.little);
      sampleRate = bd.getUint32(payload + 4, Endian.little);
      bitsPerSample = bd.getUint16(payload + 14, Endian.little);
      if (audioFormat == 0xFFFE && chunkSize >= 40 && payload + 26 <= bytes.length) {
        // WAVE_FORMAT_EXTENSIBLE: subFormat GUID first 2 bytes indicate PCM (1) or float (3)
        audioFormat = bd.getUint16(payload + 24, Endian.little);
      }
    } else if (_matchTag(bytes, pos, 'data')) {
      dataOffset = payload;
      final int available = bytes.length - payload;
      // Some recorders write 0xFFFFFFFF or an unfinalized size
      if (chunkSize == 0 || chunkSize > available) {
        dataSize = available;
      } else {
        dataSize = chunkSize;
      }
    }

    // Chunks are padded to even byte boundaries in RIFF
    int advance = chunkSize;
    if (advance.isOdd) advance += 1;
    // Protect against overflow or huge bogus sizes
    if (advance < 0 || payload + advance > bytes.length + 1) {
      break;
    }
    pos = payload + advance;
  }

  if (channels <= 0 || sampleRate <= 0 || bitsPerSample <= 0) {
    throw const FormatException('Falta información de formato en el WAV.');
  }
  if (dataOffset < 0) {
    throw const FormatException('No se encontró el chunk de audio en el WAV.');
  }

  final int bytesPerSample = bitsPerSample ~/ 8;
  if (bytesPerSample <= 0) {
    throw FormatException('Profundidad de bits no soportada: $bitsPerSample');
  }
  final int totalSamples = dataSize ~/ bytesPerSample;
  final int alignedSamples = (totalSamples ~/ channels) * channels;
  final out = Float32List(alignedSamples);

  int idx = dataOffset;
  if (audioFormat == 1) {
    // Integer PCM
    if (bitsPerSample == 8) {
      for (int i = 0; i < alignedSamples; i++) {
        out[i] = (bytes[idx++] - 128) / 128.0;
      }
    } else if (bitsPerSample == 16) {
      for (int i = 0; i < alignedSamples; i++) {
        out[i] = bd.getInt16(idx, Endian.little) / 32768.0;
        idx += 2;
      }
    } else if (bitsPerSample == 24) {
      for (int i = 0; i < alignedSamples; i++) {
        int val = bytes[idx] | (bytes[idx + 1] << 8) | (bytes[idx + 2] << 16);
        if ((val & 0x800000) != 0) val |= ~0xFFFFFF;
        out[i] = val / 8388608.0;
        idx += 3;
      }
    } else if (bitsPerSample == 32) {
      for (int i = 0; i < alignedSamples; i++) {
        out[i] = bd.getInt32(idx, Endian.little) / 2147483648.0;
        idx += 4;
      }
    } else {
      throw FormatException('PCM de $bitsPerSample bits no soportado.');
    }
  } else if (audioFormat == 3) {
    // IEEE Float
    if (bitsPerSample == 32) {
      for (int i = 0; i < alignedSamples; i++) {
        double v = bd.getFloat32(idx, Endian.little);
        if (!v.isFinite) v = 0.0;
        out[i] = v;
        idx += 4;
      }
    } else if (bitsPerSample == 64) {
      for (int i = 0; i < alignedSamples; i++) {
        double v = bd.getFloat64(idx, Endian.little);
        if (!v.isFinite) v = 0.0;
        out[i] = v;
        idx += 8;
      }
    } else {
      throw FormatException('Float de $bitsPerSample bits no soportado.');
    }
  } else {
    throw FormatException('Formato WAV no soportado: $audioFormat');
  }

  return DecodedWav(
    interleaved: out,
    channels: channels,
    sampleRate: sampleRate,
  );
}

bool _matchTag(Uint8List bytes, int offset, String tag) {
  return bytes[offset] == tag.codeUnitAt(0) &&
      bytes[offset + 1] == tag.codeUnitAt(1) &&
      bytes[offset + 2] == tag.codeUnitAt(2) &&
      bytes[offset + 3] == tag.codeUnitAt(3);
}
