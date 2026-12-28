import 'dart:typed_data';

import '../../models/project.dart';
import 'biquad.dart';
import 'compressor.dart';
import 'delay.dart';
import 'distortion.dart';
import 'reverb.dart';

/// Processes a mono buffer through the full track FX chain:
/// HPF -> 3-band EQ -> Compressor -> Distortion -> Delay -> Reverb.
/// When delay or reverb is active, adds up to 2 s tail and trims trailing silence.
Float32List processTrackFx(
  Float32List input,
  TrackFx fx, {
  int sampleRate = kSampleRate,
}) {
  if (input.isEmpty) return Float32List(0);
  if (!fx.hasAnyActive) return Float32List.fromList(input);

  final int tailSamples = fx.hasTail ? sampleRate * 2 : 0;
  final out = Float32List(input.length + tailSamples);
  out.setRange(0, input.length, input);

  if (fx.hpfOn) {
    final hpf = BiquadFilter()..setHighPass(fx.hpfFreq, sampleRate.toDouble());
    hpf.processInPlace(out);
  }

  if (fx.eqOn) {
    if (fx.lowGainDb.abs() > 1e-3) {
      final low = BiquadFilter()
        ..setLowShelf(120.0, fx.lowGainDb, sampleRate.toDouble());
      low.processInPlace(out);
    }
    if (fx.midGainDb.abs() > 1e-3) {
      final mid = BiquadFilter()
        ..setPeaking(1000.0, fx.midGainDb, 1.0, sampleRate.toDouble());
      mid.processInPlace(out);
    }
    if (fx.highGainDb.abs() > 1e-3) {
      final high = BiquadFilter()
        ..setHighShelf(8000.0, fx.highGainDb, sampleRate.toDouble());
      high.processInPlace(out);
    }
  }

  if (fx.compOn) {
    processCompressorInPlace(
      out,
      sampleRate: sampleRate,
      thresholdDb: fx.compThresholdDb,
      ratio: fx.compRatio,
      attackMs: fx.compAttackMs,
      releaseMs: fx.compReleaseMs,
      makeupDb: fx.compMakeupDb,
    );
  }

  if (fx.distOn) {
    processDistortionInPlace(out, drive: fx.distDrive);
  }

  if (fx.delayOn && fx.delayMix > 0.0) {
    processDelayInPlace(
      out,
      sampleRate: sampleRate,
      timeMs: fx.delayTimeMs,
      feedback: fx.delayFeedback,
      mix: fx.delayMix,
    );
  }

  if (fx.reverbOn && fx.reverbMix > 0.0) {
    processReverbInPlace(
      out,
      sampleRate: sampleRate,
      roomSize: fx.reverbRoomSize,
      damping: fx.reverbDamping,
      mix: fx.reverbMix,
    );
  }

  if (tailSamples > 0) {
    // Trim trailing near-silence past the original input length
    const double threshold = 1e-4;
    int lastNonSilent = input.length - 1;
    for (int i = out.length - 1; i >= input.length; i--) {
      if (out[i].abs() > threshold) {
        lastNonSilent = i;
        break;
      }
    }
    final int newLen = (lastNonSilent + 1).clamp(input.length, out.length);
    if (newLen < out.length) {
      return Float32List.sublistView(out, 0, newLen);
    }
  }

  return out;
}

/// Processes interleaved stereo buffer through master EQ, compressor, and soft limiter (-0.3 dBFS).
void processMasterFxStereoInPlace(
  Float32List stereo,
  MasterFx master, {
  int sampleRate = kSampleRate,
}) {
  final int frames = stereo.length ~/ 2;
  if (frames == 0) return;

  if (master.eqOn &&
      (master.lowGainDb.abs() > 1e-3 ||
          master.midGainDb.abs() > 1e-3 ||
          master.highGainDb.abs() > 1e-3)) {
    final left = Float32List(frames);
    final right = Float32List(frames);
    for (int i = 0; i < frames; i++) {
      left[i] = stereo[i * 2];
      right[i] = stereo[i * 2 + 1];
    }
    final tfx = master.toTrackFx();
    final procL = processTrackFx(
      left,
      TrackFx(
        eqOn: true,
        lowGainDb: tfx.lowGainDb,
        midGainDb: tfx.midGainDb,
        highGainDb: tfx.highGainDb,
      ),
      sampleRate: sampleRate,
    );
    final procR = processTrackFx(
      right,
      TrackFx(
        eqOn: true,
        lowGainDb: tfx.lowGainDb,
        midGainDb: tfx.midGainDb,
        highGainDb: tfx.highGainDb,
      ),
      sampleRate: sampleRate,
    );
    for (int i = 0; i < frames; i++) {
      stereo[i * 2] = procL[i];
      stereo[i * 2 + 1] = procR[i];
    }
  }

  if (master.compOn) {
    processCompressorStereoInPlace(
      stereo,
      sampleRate: sampleRate,
      thresholdDb: master.compThresholdDb,
      ratio: master.compRatio,
      attackMs: master.compAttackMs,
      releaseMs: master.compReleaseMs,
      makeupDb: master.compMakeupDb,
    );
  }

  // Soft limiter capped at -0.3 dBFS (~0.966)
  const double ceiling = 0.96605;
  const double knee = 0.85;
  for (int i = 0; i < stereo.length; i++) {
    double x = stereo[i];
    if (!x.isFinite) {
      stereo[i] = 0.0;
      continue;
    }
    final double absX = x.abs();
    if (absX > knee) {
      final double over = absX - knee;
      final double range = ceiling - knee;
      final double compressed = knee + range * (over / (over + range));
      x = x >= 0 ? compressed : -compressed;
    }
    if (x > ceiling) x = ceiling;
    if (x < -ceiling) x = -ceiling;
    stereo[i] = x;
  }
}
