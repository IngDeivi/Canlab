import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/audio/dsp/fx_chain.dart';
import 'package:pocket_studio/models/project.dart';

Float32List _sine(double freq, int len, {double amp = 0.8, int sr = kSampleRate}) {
  final out = Float32List(len);
  for (int i = 0; i < len; i++) {
    out[i] = amp * math.sin(2 * math.pi * freq * i / sr);
  }
  return out;
}

double _rms(Float32List buf, {int start = 0}) {
  double sum = 0.0;
  final count = buf.length - start;
  for (int i = start; i < buf.length; i++) {
    sum += buf[i] * buf[i];
  }
  return math.sqrt(sum / count);
}

double _peak(Float32List buf) {
  double mx = 0.0;
  for (int i = 0; i < buf.length; i++) {
    final v = buf[i].abs();
    if (v > mx) mx = v;
  }
  return mx;
}

void main() {
  test('HPF at 200 Hz attenuates 50 Hz sine by more than 10 dB', () {
    final input = _sine(50.0, kSampleRate);
    final out = processTrackFx(input, const TrackFx(hpfOn: true, hpfFreq: 200.0));
    final inRms = _rms(input, start: kSampleRate ~/ 4);
    final outRms = _rms(out, start: kSampleRate ~/ 4);
    final attenuationDb = 20.0 * math.log(outRms / inRms) / math.ln10;
    expect(attenuationDb, lessThan(-10.0));
  });

  test('compressor reduces peak of loud sine', () {
    final input = _sine(440.0, kSampleRate ~/ 2, amp: 0.9);
    final out = processTrackFx(
      input,
      const TrackFx(
        compOn: true,
        compThresholdDb: -24.0,
        compRatio: 6.0,
        compAttackMs: 2.0,
        compReleaseMs: 50.0,
        compMakeupDb: 0.0,
      ),
    );
    final inPeak = _peak(Float32List.sublistView(input, kSampleRate ~/ 8));
    final outPeak = _peak(Float32List.sublistView(out, kSampleRate ~/ 8));
    expect(outPeak, lessThan(inPeak * 0.7));
  });

  test('reverb produces tail longer than input', () {
    final input = _sine(440.0, kSampleRate ~/ 4, amp: 0.7);
    final out = processTrackFx(
      input,
      const TrackFx(
        reverbOn: true,
        reverbRoomSize: 0.8,
        reverbDamping: 0.3,
        reverbMix: 0.5,
      ),
    );
    expect(out.length, greaterThan(input.length));
  });

  test('full FX chain produces no NaN or Inf', () {
    final input = _sine(220.0, kSampleRate ~/ 2, amp: 0.95);
    final out = processTrackFx(
      input,
      const TrackFx(
        hpfOn: true,
        hpfFreq: 120.0,
        eqOn: true,
        lowGainDb: 6.0,
        midGainDb: -4.0,
        highGainDb: 5.0,
        compOn: true,
        compThresholdDb: -18.0,
        compRatio: 4.0,
        compMakeupDb: 3.0,
        distOn: true,
        distDrive: 5.0,
        delayOn: true,
        delayTimeMs: 200.0,
        delayFeedback: 0.5,
        delayMix: 0.4,
        reverbOn: true,
        reverbRoomSize: 0.75,
        reverbDamping: 0.4,
        reverbMix: 0.35,
      ),
    );
    for (int i = 0; i < out.length; i++) {
      expect(out[i].isFinite, isTrue);
    }
  });
}
