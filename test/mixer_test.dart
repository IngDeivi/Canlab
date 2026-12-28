import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_studio/audio/mixer.dart';
import 'package:pocket_studio/models/project.dart';

Float32List _constBuf(int len, double val) {
  final out = Float32List(len);
  out.fillRange(0, len, val);
  return out;
}

void main() {
  test('pan -1 puts signal only in left channel', () {
    final job = MixJob(
      master: const MasterFx(compOn: false),
      tracks: [
        TrackMixJob(
          id: 't1',
          clips: [ClipData(samples: _constBuf(1000, 0.5), startSample: 0)],
          volume: 1.0,
          pan: -1.0,
          mute: false,
          solo: false,
          fx: const TrackFx(),
          autoPitch: const AutoPitchSettings(),
        ),
      ],
    );
    final res = renderMix(job);
    for (int i = 0; i < res.frameCount; i++) {
      expect(res.stereoInterleaved[i * 2], closeTo(0.5, 1e-4));
      expect(res.stereoInterleaved[i * 2 + 1].abs(), lessThan(1e-5));
    }
  });

  test('mute and solo behave correctly', () {
    final tMuted = TrackMixJob(
      id: 'muted',
      clips: [ClipData(samples: _constBuf(500, 0.5), startSample: 0)],
      volume: 1.0,
      pan: 0.0,
      mute: true,
      solo: false,
      fx: const TrackFx(),
      autoPitch: const AutoPitchSettings(),
    );
    final tNormal = TrackMixJob(
      id: 'normal',
      clips: [ClipData(samples: _constBuf(500, 0.3), startSample: 0)],
      volume: 1.0,
      pan: 0.0,
      mute: false,
      solo: false,
      fx: const TrackFx(),
      autoPitch: const AutoPitchSettings(),
    );
    final resMute = renderMix(MixJob(
      master: const MasterFx(compOn: false),
      tracks: [tMuted, tNormal],
    ));
    expect(resMute.stereoInterleaved[0], closeTo(0.3 * math.sqrt(0.5), 1e-3));

    final tSolo = TrackMixJob(
      id: 'solo',
      clips: [ClipData(samples: _constBuf(500, 0.6), startSample: 0)],
      volume: 1.0,
      pan: -1.0,
      mute: false,
      solo: true,
      fx: const TrackFx(),
      autoPitch: const AutoPitchSettings(),
    );
    final resSolo = renderMix(MixJob(
      master: const MasterFx(compOn: false),
      tracks: [tNormal, tSolo],
    ));
    expect(resSolo.stereoInterleaved[0], closeTo(0.6, 1e-3));
    expect(resSolo.stereoInterleaved[1].abs(), lessThan(1e-5));
  });

  test('clip offset placement is accurate', () {
    final res = renderMix(MixJob(
      master: const MasterFx(compOn: false),
      tracks: [
        TrackMixJob(
          id: 't1',
          clips: [ClipData(samples: _constBuf(100, 0.4), startSample: 250)],
          volume: 1.0,
          pan: -1.0,
          mute: false,
          solo: false,
          fx: const TrackFx(),
          autoPitch: const AutoPitchSettings(),
        ),
      ],
    ));
    expect(res.frameCount, 350);
    expect(res.stereoInterleaved[249 * 2].abs(), lessThan(1e-6));
    expect(res.stereoInterleaved[250 * 2], closeTo(0.4, 1e-4));
  });

  test('output peak is limited <= 1.0 even with very hot sum', () {
    final loud = _constBuf(2000, 1.0);
    final res = renderMix(MixJob(
      master: const MasterFx(compOn: true),
      tracks: [
        TrackMixJob(
          id: 'a',
          clips: [ClipData(samples: loud, startSample: 0)],
          volume: 1.5,
          pan: 0.0,
          mute: false,
          solo: false,
          fx: const TrackFx(),
          autoPitch: const AutoPitchSettings(),
        ),
        TrackMixJob(
          id: 'b',
          clips: [ClipData(samples: loud, startSample: 0)],
          volume: 1.5,
          pan: 0.0,
          mute: false,
          solo: false,
          fx: const TrackFx(),
          autoPitch: const AutoPitchSettings(),
        ),
      ],
    ));
    double maxAbs = 0.0;
    for (int i = 0; i < res.stereoInterleaved.length; i++) {
      final v = res.stereoInterleaved[i].abs();
      if (v > maxAbs) maxAbs = v;
    }
    expect(maxAbs, lessThanOrEqualTo(1.0));
  });
}
