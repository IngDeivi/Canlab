import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/project.dart';

/// Detects the fundamental frequency of [frame] (starting at [offset]) using YIN.
/// Returns 0.0 if the frame is unvoiced or below the RMS gate.
double detectPitchYin(
  Float32List samples, {
  int offset = 0,
  int frameSize = 2048,
  int sampleRate = kSampleRate,
  double minFreq = 70.0,
  double maxFreq = 1000.0,
  double threshold = 0.15,
  double minRms = 0.008,
}) {
  final int available = samples.length - offset;
  if (available < 64) return 0.0;
  final int n = available < frameSize ? available : frameSize;

  // RMS energy gate
  double energy = 0.0;
  for (int i = 0; i < n; i++) {
    final double s = samples[offset + i];
    energy += s * s;
  }
  final double rms = math.sqrt(energy / n);
  if (rms < minRms) return 0.0;

  final int tauMin = math.max(2, (sampleRate / maxFreq).floor());
  final int maxPossibleTau = (n ~/ 2) - 1;
  final int tauMax = math.min((sampleRate / minFreq).ceil(), maxPossibleTau);
  if (tauMax <= tauMin) return 0.0;

  final int win = n - tauMax;
  final cmndf = Float32List(tauMax + 1);
  cmndf[0] = 1.0;

  double runningSum = 0.0;
  int tauEstimate = -1;

  for (int tau = 1; tau <= tauMax; tau++) {
    double diffSum = 0.0;
    for (int j = 0; j < win; j++) {
      final double d = samples[offset + j] - samples[offset + j + tau];
      diffSum += d * d;
    }
    runningSum += diffSum;
    final double val = runningSum > 0.0 ? diffSum * tau / runningSum : 1.0;
    cmndf[tau] = val;
  }

  // Absolute threshold: pick the first dip below threshold and follow to its local minimum
  for (int tau = tauMin; tau < tauMax; tau++) {
    if (cmndf[tau] < threshold) {
      while (tau + 1 < tauMax && cmndf[tau + 1] < cmndf[tau]) {
        tau++;
      }
      tauEstimate = tau;
      break;
    }
  }

  // Fallback: global minimum if below a slightly relaxed ceiling
  if (tauEstimate == -1) {
    double best = 0.35;
    for (int tau = tauMin; tau <= tauMax; tau++) {
      if (cmndf[tau] < best) {
        best = cmndf[tau];
        tauEstimate = tau;
      }
    }
  }

  if (tauEstimate == -1) return 0.0;

  // Parabolic interpolation for sub-sample accuracy
  double betterTau = tauEstimate.toDouble();
  if (tauEstimate > 1 && tauEstimate < tauMax) {
    final double s0 = cmndf[tauEstimate - 1];
    final double s1 = cmndf[tauEstimate];
    final double s2 = cmndf[tauEstimate + 1];
    final double denom = 2.0 * (2.0 * s1 - s2 - s0);
    if (denom.abs() > 1e-12) {
      final double delta = (s2 - s0) / denom;
      if (delta.abs() < 1.0) {
        betterTau += delta;
      }
    }
  }

  if (betterTau <= 0.0) return 0.0;
  final double freq = sampleRate / betterTau;
  if (freq < minFreq || freq > maxFreq || !freq.isFinite) return 0.0;
  return freq;
}

/// Snaps a MIDI note number to the nearest pitch class allowed in [key] + [scale].
double snapMidiToScale(double midi, int key, ScaleType scale) {
  final List<int> intervals;
  switch (scale) {
    case ScaleType.major:
      intervals = kMajorIntervals;
      break;
    case ScaleType.minor:
      intervals = kMinorIntervals;
      break;
    case ScaleType.chromatic:
      intervals = kChromaticIntervals;
      break;
  }

  final int baseOctave = (midi / 12.0).floor() - 1;
  double bestMidi = midi.roundToDouble();
  double bestDist = double.infinity;

  for (int oct = baseOctave; oct <= baseOctave + 2; oct++) {
    for (final interval in intervals) {
      final int note = oct * 12 + key + interval;
      final double dist = (note - midi).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestMidi = note.toDouble();
      }
    }
  }
  return bestMidi;
}

/// Applies AutoPitch (YIN pitch detection + scale quantization + two-tap Hann
/// delay-line pitch shifting) while keeping output length == input length.
Float32List processAutoPitch(
  Float32List input,
  AutoPitchSettings settings, {
  int sampleRate = kSampleRate,
}) {
  if (input.isEmpty) return Float32List(0);
  if (!settings.on || settings.strength <= 0.0) {
    return Float32List.fromList(input);
  }

  const int frameSize = 2048;
  const int hopSize = 256;
  final int numFrames = math.max(1, ((input.length - 1) ~/ hopSize) + 1);
  final ratios = Float32List(numFrames);

  final double strength = settings.strength.clamp(0.0, 1.0);
  final double hopSeconds = hopSize / sampleRate;
  final double alpha = settings.speedMs <= 0.5
      ? 0.0
      : math.exp(-hopSeconds / (settings.speedMs * 0.001));

  double smoothedRatio = 1.0;

  for (int f = 0; f < numFrames; f++) {
    final int center = f * hopSize;
    int start = center - (frameSize ~/ 2);
    if (start < 0) start = 0;
    if (start + frameSize > input.length) {
      start = math.max(0, input.length - frameSize);
    }

    final double freq = detectPitchYin(
      input,
      offset: start,
      frameSize: frameSize,
      sampleRate: sampleRate,
    );

    double targetRatio = 1.0;
    if (freq > 0.0) {
      final double midi = 69.0 + 12.0 * (math.log(freq / 440.0) / math.ln2);
      final double targetMidi = snapMidiToScale(midi, settings.key % 12, settings.scale);
      final double semitoneShift = (targetMidi - midi) * strength;
      targetRatio = math.pow(2.0, semitoneShift / 12.0).toDouble().clamp(0.5, 2.0);
    }

    if (alpha == 0.0) {
      smoothedRatio = targetRatio;
    } else {
      smoothedRatio = alpha * smoothedRatio + (1.0 - alpha) * targetRatio;
    }
    ratios[f] = smoothedRatio;
  }

  // Two-tap time-varying delay-line pitch shifter with Hann crossfade.
  final double windowSamples = math.max(512.0, (0.040 * sampleRate).roundToDouble());
  const double minDelay = 16.0;
  final int bufSize = _nextPow2((windowSamples + minDelay + 64).ceil());
  final int bufMask = bufSize - 1;
  final ring = Float32List(bufSize);

  final out = Float32List(input.length);
  int writeIdx = 0;
  double ph0 = 0.0;
  final double invHop = 1.0 / hopSize;
  const double twoPi = 2.0 * math.pi;

  for (int i = 0; i < input.length; i++) {
    final double x = input[i];
    ring[writeIdx] = x.isFinite ? x : 0.0;

    // Linearly interpolate per-frame ratio
    final double fPos = i * invHop;
    final int f0 = fPos.floor();
    final double ratio;
    if (f0 >= numFrames - 1) {
      ratio = ratios[numFrames - 1];
    } else {
      final double frac = fPos - f0;
      ratio = ratios[f0] + (ratios[f0 + 1] - ratios[f0]) * frac;
    }

    double ph1 = ph0 + 0.5;
    if (ph1 >= 1.0) ph1 -= 1.0;

    final double d0 = minDelay + ph0 * windowSamples;
    final double d1 = minDelay + ph1 * windowSamples;

    final double w0 = 0.5 * (1.0 - math.cos(twoPi * ph0));
    final double w1 = 1.0 - w0;

    final double s0 = _readDelay(ring, writeIdx, bufMask, d0);
    final double s1 = _readDelay(ring, writeIdx, bufMask, d1);

    final double y = s0 * w0 + s1 * w1;
    out[i] = y.isFinite ? y : 0.0;

    ph0 += (1.0 - ratio) / windowSamples;
    while (ph0 < 0.0) {
      ph0 += 1.0;
    }
    while (ph0 >= 1.0) {
      ph0 -= 1.0;
    }

    writeIdx = (writeIdx + 1) & bufMask;
  }

  return out;
}

double _readDelay(Float32List ring, int writeIdx, int mask, double delay) {
  final int iDelay = delay.floor();
  final double frac = delay - iDelay;
  final int idx0 = (writeIdx - iDelay) & mask;
  final int idx1 = (idx0 - 1) & mask;
  return ring[idx0] + (ring[idx1] - ring[idx0]) * frac;
}

int _nextPow2(int n) {
  int p = 1;
  while (p < n) {
    p <<= 1;
  }
  return p;
}
