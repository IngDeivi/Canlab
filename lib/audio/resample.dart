import 'dart:typed_data';

/// Downmixes interleaved multi-channel audio to mono.
Float32List downmixToMono(Float32List interleaved, int channels) {
  if (channels <= 1) return Float32List.fromList(interleaved);
  final int frames = interleaved.length ~/ channels;
  final out = Float32List(frames);
  final double inv = 1.0 / channels;
  for (int i = 0; i < frames; i++) {
    double sum = 0.0;
    final int base = i * channels;
    for (int c = 0; c < channels; c++) {
      sum += interleaved[base + c];
    }
    out[i] = sum * inv;
  }
  return out;
}

/// Linear-interpolation resampler for mono audio.
Float32List resampleMono(Float32List input, int fromRate, int toRate) {
  if (input.isEmpty || fromRate <= 0 || toRate <= 0) return Float32List(0);
  if (fromRate == toRate) return input;
  final double ratio = fromRate / toRate;
  final int outLen = (input.length / ratio).round();
  if (outLen <= 0) return Float32List(0);
  final out = Float32List(outLen);
  final int last = input.length - 1;
  for (int i = 0; i < outLen; i++) {
    final double pos = i * ratio;
    final int idx = pos.floor();
    if (idx >= last) {
      out[i] = input[last];
    } else {
      final double frac = pos - idx;
      out[i] = input[idx] + (input[idx + 1] - input[idx]) * frac;
    }
  }
  return out;
}

/// Converts interleaved audio at any sample rate/channels to mono at [targetRate].
Float32List toMonoAtRate(
  Float32List interleaved,
  int channels,
  int sampleRate,
  int targetRate,
) {
  final mono = downmixToMono(interleaved, channels);
  return resampleMono(mono, sampleRate, targetRate);
}
