import 'dart:math' as math;
import 'dart:typed_data';

double _tanh(double x) {
  if (x > 10.0) return 1.0;
  if (x < -10.0) return -1.0;
  final double e2x = math.exp(2.0 * x);
  return (e2x - 1.0) / (e2x + 1.0);
}

/// Soft-clipping tanh distortion normalized by tanh(drive).
void processDistortionInPlace(Float32List buffer, {required double drive}) {
  final double d = drive.clamp(0.1, 20.0);
  final double norm = 1.0 / _tanh(d);
  for (int i = 0; i < buffer.length; i++) {
    final double y = _tanh(d * buffer[i]) * norm;
    buffer[i] = y.isFinite ? y : 0.0;
  }
}
