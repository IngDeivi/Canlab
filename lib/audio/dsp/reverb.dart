import 'dart:typed_data';

/// Freeverb mono implementation: 8 parallel lowpass-feedback comb filters
/// feeding 4 series allpass filters. Tunings scaled from 44.1 kHz reference.
class _CombFilter {
  final Float32List _buffer;
  int _idx = 0;
  double _store = 0.0;

  _CombFilter(int size) : _buffer = Float32List(size > 0 ? size : 1);

  double process(double input, double feedback, double damp1, double damp2) {
    final double out = _buffer[_idx];
    _store = out * damp2 + _store * damp1;
    final double v = input + _store * feedback;
    _buffer[_idx] = v.isFinite ? v : 0.0;
    _idx++;
    if (_idx >= _buffer.length) _idx = 0;
    return out;
  }
}

class _AllpassFilter {
  final Float32List _buffer;
  int _idx = 0;

  _AllpassFilter(int size) : _buffer = Float32List(size > 0 ? size : 1);

  double process(double input) {
    final double bufOut = _buffer[_idx];
    final double out = -input + bufOut;
    final double v = input + bufOut * 0.5;
    _buffer[_idx] = v.isFinite ? v : 0.0;
    _idx++;
    if (_idx >= _buffer.length) _idx = 0;
    return out;
  }
}

const List<int> _kCombTunings = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617];
const List<int> _kAllpassTunings = [556, 441, 341, 225];

void processReverbInPlace(
  Float32List buffer, {
  required int sampleRate,
  required double roomSize,
  required double damping,
  required double mix,
}) {
  if (buffer.isEmpty || mix <= 0.0) return;
  final double scale = sampleRate / 44100.0;
  final combs = List<_CombFilter>.generate(
    _kCombTunings.length,
    (i) => _CombFilter((_kCombTunings[i] * scale).round()),
  );
  final allpasses = List<_AllpassFilter>.generate(
    _kAllpassTunings.length,
    (i) => _AllpassFilter((_kAllpassTunings[i] * scale).round()),
  );

  final double fb = (roomSize.clamp(0.0, 1.0) * 0.28) + 0.7;
  final double damp1 = damping.clamp(0.0, 1.0) * 0.4;
  final double damp2 = 1.0 - damp1;
  final double wet = mix.clamp(0.0, 1.0);
  final double dry = 1.0 - wet * 0.4;
  const double fixedGain = 0.015;

  for (int i = 0; i < buffer.length; i++) {
    final double x = buffer[i];
    final double inp = x * fixedGain;
    double acc = 0.0;
    for (int c = 0; c < combs.length; c++) {
      acc += combs[c].process(inp, fb, damp1, damp2);
    }
    for (int a = 0; a < allpasses.length; a++) {
      acc = allpasses[a].process(acc);
    }
    final double y = x * dry + acc * wet * 3.0;
    buffer[i] = y.isFinite ? y : 0.0;
  }
}
