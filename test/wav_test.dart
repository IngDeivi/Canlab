import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/audio/wav.dart';

void main() {
  test('encode -> decode round trip (stereo 16-bit)', () {
    const sr = 44100;
    const frames = 1000;
    final src = Float32List(frames * 2);
    for (int i = 0; i < frames; i++) {
      src[i * 2] = 0.8 * math.sin(2 * math.pi * 440 * i / sr);
      src[i * 2 + 1] = -0.5 * math.cos(2 * math.pi * 220 * i / sr);
    }

    final bytes = encodeWav(src, channels: 2, sampleRate: sr);
    final decoded = decodeWav(bytes);

    expect(decoded.channels, 2);
    expect(decoded.sampleRate, sr);
    expect(decoded.interleaved.length, src.length);

    double maxErr = 0.0;
    for (int i = 0; i < src.length; i++) {
      final err = (decoded.interleaved[i] - src[i]).abs();
      if (err > maxErr) maxErr = err;
    }
    expect(maxErr, lessThan(2.0 / 32767.0));
  });

  test('decodes 24-bit PCM WAV', () {
    const sr = 48000;
    const samples = [0.0, 0.5, -0.5, 0.25];
    final dataLen = samples.length * 3;
    final bytes = Uint8List(44 + dataLen);
    final bd = ByteData.sublistView(bytes);

    void tag(int off, String s) {
      for (int i = 0; i < 4; i++) {
        bytes[off + i] = s.codeUnitAt(i);
      }
    }

    tag(0, 'RIFF');
    bd.setUint32(4, 36 + dataLen, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 1, Endian.little); // PCM
    bd.setUint16(22, 1, Endian.little); // mono
    bd.setUint32(24, sr, Endian.little);
    bd.setUint32(28, sr * 3, Endian.little);
    bd.setUint16(32, 3, Endian.little);
    bd.setUint16(34, 24, Endian.little);
    tag(36, 'data');
    bd.setUint32(40, dataLen, Endian.little);

    for (int i = 0; i < samples.length; i++) {
      final v = (samples[i] * 8388607.0).round();
      bytes[44 + i * 3] = v & 0xFF;
      bytes[44 + i * 3 + 1] = (v >> 8) & 0xFF;
      bytes[44 + i * 3 + 2] = (v >> 16) & 0xFF;
    }

    final decoded = decodeWav(bytes);
    expect(decoded.channels, 1);
    expect(decoded.sampleRate, sr);
    expect(decoded.interleaved.length, samples.length);
    for (int i = 0; i < samples.length; i++) {
      expect(decoded.interleaved[i], closeTo(samples[i], 1e-4));
    }
  });

  test('decodes 32-bit float WAV and skips odd-sized LIST chunk', () {
    const sr = 44100;
    final src = [0.25, -0.75, 0.5, 0.0];
    final listPayload = 5; // odd size to test RIFF padding byte
    final listChunkTotal = 8 + listPayload + 1;
    final dataLen = src.length * 4;
    final bytes = Uint8List(12 + 24 + listChunkTotal + 8 + dataLen);
    final bd = ByteData.sublistView(bytes);

    void tag(int off, String s) {
      for (int i = 0; i < 4; i++) {
        bytes[off + i] = s.codeUnitAt(i);
      }
    }

    tag(0, 'RIFF');
    bd.setUint32(4, bytes.length - 8, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little);
    bd.setUint16(20, 3, Endian.little); // IEEE float
    bd.setUint16(22, 2, Endian.little);
    bd.setUint32(24, sr, Endian.little);
    bd.setUint32(28, sr * 8, Endian.little);
    bd.setUint16(32, 8, Endian.little);
    bd.setUint16(34, 32, Endian.little);

    // LIST chunk with odd size
    const listOff = 36;
    tag(listOff, 'LIST');
    bd.setUint32(listOff + 4, listPayload, Endian.little);

    final dataOff = listOff + listChunkTotal;
    tag(dataOff, 'data');
    bd.setUint32(dataOff + 4, dataLen, Endian.little);
    for (int i = 0; i < src.length; i++) {
      bd.setFloat32(dataOff + 8 + i * 4, src[i], Endian.little);
    }

    final decoded = decodeWav(bytes);
    expect(decoded.channels, 2);
    expect(decoded.sampleRate, sr);
    expect(decoded.interleaved.length, src.length);
    for (int i = 0; i < src.length; i++) {
      expect(decoded.interleaved[i], closeTo(src[i], 1e-6));
    }
  });
}
