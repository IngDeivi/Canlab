import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/audio/dsp/autopitch.dart';
import 'package:pocket_studio/models/project.dart';

Float32List _sine(double freq, int len, {double amp = 0.7, int sr = kSampleRate}) {
  final out = Float32List(len);
  for (int i = 0; i < len; i++) {
    out[i] = amp * math.sin(2 * math.pi * freq * i / sr);
  }
  return out;
}

void main() {
  test('YIN detects 220 Hz and 440 Hz sines within 1%', () {
    final s220 = _sine(220.0, 4096);
    final f220 = detectPitchYin(s220, offset: 512, frameSize: 2048);
    expect(f220, closeTo(220.0, 220.0 * 0.01));

    final s440 = _sine(440.0, 4096);
    final f440 = detectPitchYin(s440, offset: 512, frameSize: 2048);
    expect(f440, closeTo(440.0, 440.0 * 0.01));
  });

  test('autopitch snaps 450 Hz sine to 440 Hz (A4) in C major', () {
    final input = _sine(450.0, kSampleRate); // 1 second
    final out = processAutoPitch(
      input,
      const AutoPitchSettings(
        on: true,
        key: 0, // C
        scale: ScaleType.major,
        strength: 1.0,
        speedMs: 0.0,
      ),
    );
    expect(out.length, input.length);

    final start = input.length ~/ 4;
    final end = (input.length * 3) ~/ 4;
    final freqs = <double>[];
    for (int off = start; off + 2048 <= end; off += 1024) {
      final f = detectPitchYin(out, offset: off, frameSize: 2048);
      if (f > 0) freqs.add(f);
    }
    expect(freqs, isNotEmpty);
    final avgFreq = freqs.reduce((a, b) => a + b) / freqs.length;
    expect(avgFreq, closeTo(440.0, 440.0 * 0.015));
  });

  test('autopitch strength 0 returns copy equal to input', () {
    final input = _sine(450.0, 4096);
    final out = processAutoPitch(
      input,
      const AutoPitchSettings(
        on: true,
        key: 0,
        scale: ScaleType.major,
        strength: 0.0,
        speedMs: 0.0,
      ),
    );
    expect(out.length, input.length);
    for (int i = 0; i < input.length; i++) {
      expect(out[i], closeTo(input[i], 1e-6));
    }
  });
}
