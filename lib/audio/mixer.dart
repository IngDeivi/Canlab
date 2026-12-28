import 'dart:math' as math;
import 'dart:typed_data';

import '../models/project.dart';
import 'dsp/autopitch.dart';
import 'dsp/fx_chain.dart';

/// Plain data snapshot of a clip, safe to pass across isolates.
class ClipData {
  final Float32List samples;
  final int startSample;

  const ClipData({
    required this.samples,
    required this.startSample,
  });
}

/// Plain data snapshot of a track for mixing in an isolate.
class TrackMixJob {
  final String id;
  final List<ClipData> clips;
  final double volume;
  final double pan; // -1..1
  final bool mute;
  final bool solo;
  final TrackFx fx;
  final AutoPitchSettings autoPitch;

  /// Optional precomputed mono buffer after autopitch (same length as raw timeline).
  final Float32List? cachedAutoPitch;

  /// Optional precomputed mono buffer after autopitch + fx.
  final Float32List? cachedProcessed;

  const TrackMixJob({
    required this.id,
    required this.clips,
    required this.volume,
    required this.pan,
    required this.mute,
    required this.solo,
    required this.fx,
    required this.autoPitch,
    this.cachedAutoPitch,
    this.cachedProcessed,
  });
}

class MixJob {
  final List<TrackMixJob> tracks;
  final MasterFx master;
  final int sampleRate;

  const MixJob({
    required this.tracks,
    required this.master,
    this.sampleRate = kSampleRate,
  });
}

class TrackRenderOutput {
  final String id;
  final Float32List autoPitchBuffer;
  final Float32List processedBuffer;

  const TrackRenderOutput({
    required this.id,
    required this.autoPitchBuffer,
    required this.processedBuffer,
  });
}

class MixResult {
  final Float32List stereoInterleaved;
  final int frameCount;
  final int sampleRate;
  final List<TrackRenderOutput> trackOutputs;

  const MixResult({
    required this.stereoInterleaved,
    required this.frameCount,
    required this.sampleRate,
    required this.trackOutputs,
  });
}

/// Top-level isolate-safe mix renderer.
/// Applies autopitch -> FX per track (reusing cached buffers when provided),
/// volume, constant-power pan, mute/solo, sums tracks, then applies master FX + limiter.
MixResult renderMix(MixJob job) {
  final bool anySolo = job.tracks.any((t) => t.solo);
  final List<TrackRenderOutput> trackOutputs = [];
  final List<Float32List> activeBuffers = [];
  final List<double> activeGainL = [];
  final List<double> activeGainR = [];

  int maxLen = 0;

  for (final track in job.tracks) {
    final bool audible = anySolo ? track.solo : !track.mute;
    if (!audible && track.cachedProcessed != null) {
      // Preserve existing cache without spending CPU
      trackOutputs.add(TrackRenderOutput(
        id: track.id,
        autoPitchBuffer: track.cachedAutoPitch ?? Float32List(0),
        processedBuffer: track.cachedProcessed!,
      ));
      continue;
    }

    if (!audible) {
      continue;
    }

    Float32List raw;
    if (track.cachedAutoPitch != null && track.cachedProcessed != null) {
      trackOutputs.add(TrackRenderOutput(
        id: track.id,
        autoPitchBuffer: track.cachedAutoPitch!,
        processedBuffer: track.cachedProcessed!,
      ));
      final proc = track.cachedProcessed!;
      if (proc.length > maxLen) maxLen = proc.length;
      final gains = _panGains(track.volume, track.pan);
      activeBuffers.add(proc);
      activeGainL.add(gains.$1);
      activeGainR.add(gains.$2);
      continue;
    }

    // Build timeline buffer for this track if we need autopitch or fx
    Float32List afterPitch;
    if (track.cachedAutoPitch != null) {
      afterPitch = track.cachedAutoPitch!;
    } else {
      raw = _sumClips(track.clips);
      if (raw.isEmpty) {
        final empty = Float32List(0);
        trackOutputs.add(TrackRenderOutput(
          id: track.id,
          autoPitchBuffer: empty,
          processedBuffer: empty,
        ));
        continue;
      }
      afterPitch = track.autoPitch.on && track.autoPitch.strength > 0.0
          ? processAutoPitch(raw, track.autoPitch, sampleRate: job.sampleRate)
          : raw;
    }

    final Float32List processed = afterPitch.isEmpty
        ? Float32List(0)
        : processTrackFx(afterPitch, track.fx, sampleRate: job.sampleRate);

    trackOutputs.add(TrackRenderOutput(
      id: track.id,
      autoPitchBuffer: afterPitch,
      processedBuffer: processed,
    ));

    if (processed.length > maxLen) maxLen = processed.length;
    final gains = _panGains(track.volume, track.pan);
    activeBuffers.add(processed);
    activeGainL.add(gains.$1);
    activeGainR.add(gains.$2);
  }

  if (maxLen == 0) {
    return MixResult(
      stereoInterleaved: Float32List(0),
      frameCount: 0,
      sampleRate: job.sampleRate,
      trackOutputs: trackOutputs,
    );
  }

  final stereo = Float32List(maxLen * 2);
  for (int t = 0; t < activeBuffers.length; t++) {
    final buf = activeBuffers[t];
    final double gL = activeGainL[t];
    final double gR = activeGainR[t];
    for (int i = 0; i < buf.length; i++) {
      final double s = buf[i];
      stereo[i * 2] += s * gL;
      stereo[i * 2 + 1] += s * gR;
    }
  }

  processMasterFxStereoInPlace(
    stereo,
    job.master,
    sampleRate: job.sampleRate,
  );

  return MixResult(
    stereoInterleaved: stereo,
    frameCount: maxLen,
    sampleRate: job.sampleRate,
    trackOutputs: trackOutputs,
  );
}

Float32List _sumClips(List<ClipData> clips) {
  int maxEnd = 0;
  for (final c in clips) {
    if (c.samples.isEmpty) continue;
    final int start = c.startSample < 0 ? 0 : c.startSample;
    final int end = start + c.samples.length;
    if (end > maxEnd) maxEnd = end;
  }
  if (maxEnd == 0) return Float32List(0);

  final out = Float32List(maxEnd);
  for (final c in clips) {
    final samples = c.samples;
    if (samples.isEmpty) continue;
    final int start = c.startSample < 0 ? 0 : c.startSample;
    for (int i = 0; i < samples.length; i++) {
      out[start + i] += samples[i];
    }
  }
  return out;
}

/// Constant-power pan law: pan -1 => full left (L=vol, R=0), pan +1 => full right (L=0, R=vol),
/// pan 0 => center (L=R=vol * sqrt(0.5) ≈ 0.707 * vol).
(double, double) _panGains(double volume, double pan) {
  final double v = volume.clamp(0.0, 2.0);
  final double p = pan.clamp(-1.0, 1.0);
  final double angle = (p + 1.0) * 0.25 * math.pi; // 0..pi/2
  return (v * math.cos(angle), v * math.sin(angle));
}
