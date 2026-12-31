import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/project.dart';
import '../wav.dart';

int barLengthSamples(
  int bpm, {
  int beatsPerBar = 4,
  int sampleRate = kSampleRate,
}) {
  final int safeBpm = bpm.clamp(40, 240);
  return (sampleRate * 60.0 * beatsPerBar / safeBpm).round();
}

/// Synthesizes one mono bar of metronome clicks (beat 0 accented "TIC",
/// remaining beats "tac") with exact sample-aligned spacing for seamless looping.
Float32List generateMetronomeBarSamples({
  required int bpm,
  int beatsPerBar = 4,
  int sampleRate = kSampleRate,
}) {
  final int safeBpm = bpm.clamp(40, 240);
  final int totalSamples = barLengthSamples(
    safeBpm,
    beatsPerBar: beatsPerBar,
    sampleRate: sampleRate,
  );
  final out = Float32List(totalSamples);

  for (int b = 0; b < beatsPerBar; b++) {
    final bool isAccent = b == 0;
    final int start = (b * sampleRate * 60.0 / safeBpm).round();
    final double freq = isAccent ? 1250.0 : 820.0;
    final double amp = isAccent ? 0.78 : 0.48;
    final double decaySec = isAccent ? 0.0065 : 0.0045;
    final int clickLen = (sampleRate * (isAccent ? 0.028 : 0.020)).round();

    for (int i = 0; i < clickLen; i++) {
      final int idx = start + i;
      if (idx >= totalSamples) break;
      final double t = i / sampleRate;
      final double env = math.exp(-t / decaySec);
      double sample = math.sin(2.0 * math.pi * freq * t);
      if (isAccent) {
        sample += 0.35 * math.sin(2.0 * math.pi * freq * 2.0 * t);
        sample *= 0.78;
      }
      final double val = (sample * env * amp).clamp(-1.0, 1.0);
      out[idx] = val.isFinite ? val : 0.0;
    }
  }

  return out;
}

Uint8List generateMetronomeBarWav({
  required int bpm,
  int beatsPerBar = 4,
  int sampleRate = kSampleRate,
}) {
  final samples = generateMetronomeBarSamples(
    bpm: bpm,
    beatsPerBar: beatsPerBar,
    sampleRate: sampleRate,
  );
  return encodeWav(samples, channels: 1, sampleRate: sampleRate);
}
