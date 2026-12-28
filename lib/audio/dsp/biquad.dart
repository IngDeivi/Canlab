import 'dart:math' as math;
import 'dart:typed_data';

/// Direct Form II Transposed biquad filter using RBJ Audio EQ Cookbook formulas.
class BiquadFilter {
  double _b0 = 1.0, _b1 = 0.0, _b2 = 0.0, _a1 = 0.0, _a2 = 0.0;
  double _z1 = 0.0, _z2 = 0.0;

  void reset() {
    _z1 = 0.0;
    _z2 = 0.0;
  }

  void setHighPass(double freq, double sampleRate, {double q = 0.70710678}) {
    final double clampedFreq = freq.clamp(10.0, sampleRate * 0.45);
    final double w0 = 2.0 * math.pi * clampedFreq / sampleRate;
    final double cosW0 = math.cos(w0);
    final double alpha = math.sin(w0) / (2.0 * q);
    final double a0 = 1.0 + alpha;
    _b0 = ((1.0 + cosW0) * 0.5) / a0;
    _b1 = (-(1.0 + cosW0)) / a0;
    _b2 = ((1.0 + cosW0) * 0.5) / a0;
    _a1 = (-2.0 * cosW0) / a0;
    _a2 = (1.0 - alpha) / a0;
  }

  void setLowShelf(double freq, double gainDb, double sampleRate, {double slope = 1.0}) {
    if (gainDb.abs() < 1e-4) {
      _setBypass();
      return;
    }
    final double a = math.pow(10.0, gainDb / 40.0).toDouble();
    final double w0 = 2.0 * math.pi * freq.clamp(10.0, sampleRate * 0.45) / sampleRate;
    final double cosW0 = math.cos(w0);
    final double sinW0 = math.sin(w0);
    final double alpha = sinW0 * 0.5 * math.sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0);
    final double twoSqrtAAlpha = 2.0 * math.sqrt(a) * alpha;

    final double a0 = (a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha;
    _b0 = (a * ((a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha)) / a0;
    _b1 = (2.0 * a * ((a - 1.0) - (a + 1.0) * cosW0)) / a0;
    _b2 = (a * ((a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha)) / a0;
    _a1 = (-2.0 * ((a - 1.0) + (a + 1.0) * cosW0)) / a0;
    _a2 = ((a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha) / a0;
  }

  void setHighShelf(double freq, double gainDb, double sampleRate, {double slope = 1.0}) {
    if (gainDb.abs() < 1e-4) {
      _setBypass();
      return;
    }
    final double a = math.pow(10.0, gainDb / 40.0).toDouble();
    final double w0 = 2.0 * math.pi * freq.clamp(10.0, sampleRate * 0.45) / sampleRate;
    final double cosW0 = math.cos(w0);
    final double sinW0 = math.sin(w0);
    final double alpha = sinW0 * 0.5 * math.sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0);
    final double twoSqrtAAlpha = 2.0 * math.sqrt(a) * alpha;

    final double a0 = (a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha;
    _b0 = (a * ((a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha)) / a0;
    _b1 = (-2.0 * a * ((a - 1.0) + (a + 1.0) * cosW0)) / a0;
    _b2 = (a * ((a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha)) / a0;
    _a1 = (2.0 * ((a - 1.0) - (a + 1.0) * cosW0)) / a0;
    _a2 = ((a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha) / a0;
  }

  void setPeaking(double freq, double gainDb, double q, double sampleRate) {
    if (gainDb.abs() < 1e-4) {
      _setBypass();
      return;
    }
    final double a = math.pow(10.0, gainDb / 40.0).toDouble();
    final double w0 = 2.0 * math.pi * freq.clamp(10.0, sampleRate * 0.45) / sampleRate;
    final double cosW0 = math.cos(w0);
    final double alpha = math.sin(w0) / (2.0 * q);

    final double a0 = 1.0 + alpha / a;
    _b0 = (1.0 + alpha * a) / a0;
    _b1 = (-2.0 * cosW0) / a0;
    _b2 = (1.0 - alpha * a) / a0;
    _a1 = (-2.0 * cosW0) / a0;
    _a2 = (1.0 - alpha / a) / a0;
  }

  void _setBypass() {
    _b0 = 1.0;
    _b1 = 0.0;
    _b2 = 0.0;
    _a1 = 0.0;
    _a2 = 0.0;
  }

  void processInPlace(Float32List buffer) {
    final double b0 = _b0, b1 = _b1, b2 = _b2, a1 = _a1, a2 = _a2;
    double z1 = _z1, z2 = _z2;
    for (int i = 0; i < buffer.length; i++) {
      final double x = buffer[i];
      final double y = b0 * x + z1;
      z1 = b1 * x - a1 * y + z2;
      z2 = b2 * x - a2 * y;
      buffer[i] = y.isFinite ? y : 0.0;
    }
    _z1 = z1.isFinite ? z1 : 0.0;
    _z2 = z2.isFinite ? z2 : 0.0;
  }
}
