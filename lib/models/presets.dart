import 'project.dart';

class FxPreset {
  final String name;
  final TrackFx fx;
  final bool isCustom;

  const FxPreset(this.name, this.fx, {this.isCustom = false});

  Map<String, dynamic> toJson() => {
        'name': name,
        'fx': fx.toJson(),
      };

  factory FxPreset.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] as String?)?.trim() ?? '';
    final fxRaw = json['fx'];
    return FxPreset(
      name,
      fxRaw is Map<String, dynamic> ? TrackFx.fromJson(fxRaw) : const TrackFx(),
      isCustom: true,
    );
  }
}

const List<FxPreset> kFxPresets = [
  FxPreset('Ninguno', TrackFx()),
  FxPreset(
    'Voz limpia',
    TrackFx(
      hpfOn: true,
      hpfFreq: 90.0,
      eqOn: true,
      lowGainDb: -1.5,
      midGainDb: 1.5,
      highGainDb: 3.0,
      compOn: true,
      compThresholdDb: -20.0,
      compRatio: 3.5,
      compAttackMs: 8.0,
      compReleaseMs: 110.0,
      compMakeupDb: 3.5,
      reverbOn: true,
      reverbRoomSize: 0.35,
      reverbDamping: 0.6,
      reverbMix: 0.14,
    ),
  ),
  FxPreset(
    'Voz radio',
    TrackFx(
      hpfOn: true,
      hpfFreq: 320.0,
      eqOn: true,
      lowGainDb: -8.0,
      midGainDb: 6.0,
      highGainDb: -5.0,
      compOn: true,
      compThresholdDb: -24.0,
      compRatio: 6.0,
      compAttackMs: 4.0,
      compReleaseMs: 80.0,
      compMakeupDb: 6.0,
      distOn: true,
      distDrive: 2.2,
    ),
  ),
  FxPreset(
    'Eco',
    TrackFx(
      hpfOn: true,
      hpfFreq: 100.0,
      delayOn: true,
      delayTimeMs: 320.0,
      delayFeedback: 0.45,
      delayMix: 0.38,
      reverbOn: true,
      reverbRoomSize: 0.5,
      reverbDamping: 0.5,
      reverbMix: 0.18,
    ),
  ),
  FxPreset(
    'Sala grande',
    TrackFx(
      hpfOn: true,
      hpfFreq: 80.0,
      reverbOn: true,
      reverbRoomSize: 0.85,
      reverbDamping: 0.3,
      reverbMix: 0.42,
      eqOn: true,
      lowGainDb: 1.0,
      midGainDb: 0.0,
      highGainDb: 2.0,
    ),
  ),
  FxPreset(
    'Distorsión',
    TrackFx(
      hpfOn: true,
      hpfFreq: 120.0,
      distOn: true,
      distDrive: 5.5,
      eqOn: true,
      lowGainDb: 2.0,
      midGainDb: 3.0,
      highGainDb: -1.5,
      compOn: true,
      compThresholdDb: -16.0,
      compRatio: 4.0,
      compAttackMs: 5.0,
      compReleaseMs: 100.0,
      compMakeupDb: 1.0,
    ),
  ),
];
