import 'dart:typed_data';

/// Simple feedback delay line with dry/wet mix.
void processDelayInPlace(
  Float32List buffer, {
  required int sampleRate,
  required double timeMs,
  required double feedback,
  required double mix,
}) {
  if (buffer.isEmpty || mix <= 0.0) return;
  final int delaySamples = (timeMs.clamp(10.0, 2000.0) * 0.001 * sampleRate).round();
  if (delaySamples <= 0) return;

  final double fb = feedback.clamp(0.0, 0.9);
  final double wet = mix.clamp(0.0, 1.0);
  final double dry = 1.0 - wet * 0.5;
  final line = Float32List(delaySamples);
  int pos = 0;

  for (int i = 0; i < buffer.length; i++) {
    final double x = buffer[i];
    final double delayed = line[pos];
    final double next = x + delayed * fb;
    line[pos] = next.isFinite ? next : 0.0;
    pos++;
    if (pos >= delaySamples) pos = 0;
    final double y = x * dry + delayed * wet;
    buffer[i] = y.isFinite ? y : 0.0;
  }
}
