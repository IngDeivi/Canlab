import 'dart:math' as math;
import 'dart:typed_data';

/// Feed-forward RMS/peak-hybrid compressor operating in the dB domain.
void processCompressorInPlace(
  Float32List buffer, {
  required int sampleRate,
  required double thresholdDb,
  required double ratio,
  required double attackMs,
  required double releaseMs,
  required double makeupDb,
}) {
  if (buffer.isEmpty) return;
  final double safeRatio = ratio < 1.0 ? 1.0 : ratio;
  final double attackCoeff =
      math.exp(-1.0 / (math.max(0.1, attackMs) * 0.001 * sampleRate));
  final double releaseCoeff =
      math.exp(-1.0 / (math.max(1.0, releaseMs) * 0.001 * sampleRate));
  final double makeup = math.pow(10.0, makeupDb / 20.0).toDouble();
  final double slope = 1.0 - 1.0 / safeRatio;

  double env = 0.0;
  for (int i = 0; i < buffer.length; i++) {
    final double x = buffer[i];
    final double absX = x.abs();
    if (absX > env) {
      env = attackCoeff * env + (1.0 - attackCoeff) * absX;
    } else {
      env = releaseCoeff * env + (1.0 - releaseCoeff) * absX;
    }

    double gain = 1.0;
    if (env > 1e-6) {
      final double envDb = 20.0 * math.log(env) / math.ln10;
      if (envDb > thresholdDb) {
        final double grDb = -slope * (envDb - thresholdDb);
        gain = math.pow(10.0, grDb / 20.0).toDouble();
      }
    }
    final double y = x * gain * makeup;
    buffer[i] = y.isFinite ? y : 0.0;
  }
}

/// Applies the same linked-stereo compressor to an interleaved stereo buffer.
void processCompressorStereoInPlace(
  Float32List stereo, {
  required int sampleRate,
  required double thresholdDb,
  required double ratio,
  required double attackMs,
  required double releaseMs,
  required double makeupDb,
}) {
  final int frames = stereo.length ~/ 2;
  if (frames == 0) return;
  final double safeRatio = ratio < 1.0 ? 1.0 : ratio;
  final double attackCoeff =
      math.exp(-1.0 / (math.max(0.1, attackMs) * 0.001 * sampleRate));
  final double releaseCoeff =
      math.exp(-1.0 / (math.max(1.0, releaseMs) * 0.001 * sampleRate));
  final double makeup = math.pow(10.0, makeupDb / 20.0).toDouble();
  final double slope = 1.0 - 1.0 / safeRatio;

  double env = 0.0;
  for (int i = 0; i < frames; i++) {
    final int idx = i * 2;
    final double l = stereo[idx];
    final double r = stereo[idx + 1];
    final double peak = l.abs() > r.abs() ? l.abs() : r.abs();
    if (peak > env) {
      env = attackCoeff * env + (1.0 - attackCoeff) * peak;
    } else {
      env = releaseCoeff * env + (1.0 - releaseCoeff) * peak;
    }

    double gain = 1.0;
    if (env > 1e-6) {
      final double envDb = 20.0 * math.log(env) / math.ln10;
      if (envDb > thresholdDb) {
        final double grDb = -slope * (envDb - thresholdDb);
        gain = math.pow(10.0, grDb / 20.0).toDouble();
      }
    }
    final double g = gain * makeup;
    final double ol = l * g;
    final double or = r * g;
    stereo[idx] = ol.isFinite ? ol : 0.0;
    stereo[idx + 1] = or.isFinite ? or : 0.0;
  }
}
