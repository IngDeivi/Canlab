import 'dart:typed_data';

const int kSampleRate = 44100;

enum ScaleType { major, minor, chromatic }

const List<String> kNoteNamesEs = [
  'Do',
  'Do#',
  'Re',
  'Re#',
  'Mi',
  'Fa',
  'Fa#',
  'Sol',
  'Sol#',
  'La',
  'La#',
  'Si',
];

const List<int> kMajorIntervals = [0, 2, 4, 5, 7, 9, 11];
const List<int> kMinorIntervals = [0, 2, 3, 5, 7, 8, 10];
const List<int> kChromaticIntervals = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];

double _asDouble(Object? v, double fallback) =>
    v is num ? v.toDouble() : fallback;
int _asInt(Object? v, int fallback) => v is num ? v.toInt() : fallback;
bool _asBool(Object? v, bool fallback) => v is bool ? v : fallback;

class AutoPitchSettings {
  final bool on;
  final int key; // 0 = C (Do) .. 11 = B (Si)
  final ScaleType scale;
  final double strength; // 0..1
  final double speedMs; // 0 = hard-tune robot, ~100 = natural

  const AutoPitchSettings({
    this.on = false,
    this.key = 0,
    this.scale = ScaleType.major,
    this.strength = 0.85,
    this.speedMs = 20.0,
  });

  Map<String, dynamic> toJson() => {
        'on': on,
        'key': key,
        'scale': scale.name,
        'strength': strength,
        'speedMs': speedMs,
      };

  factory AutoPitchSettings.fromJson(Map<String, dynamic> json) {
    final scaleName = json['scale'] as String?;
    final scale = ScaleType.values.firstWhere(
      (s) => s.name == scaleName,
      orElse: () => ScaleType.major,
    );
    return AutoPitchSettings(
      on: _asBool(json['on'], false),
      key: _asInt(json['key'], 0),
      scale: scale,
      strength: _asDouble(json['strength'], 0.85),
      speedMs: _asDouble(json['speedMs'], 20.0),
    );
  }

  AutoPitchSettings copyWith({
    bool? on,
    int? key,
    ScaleType? scale,
    double? strength,
    double? speedMs,
  }) {
    return AutoPitchSettings(
      on: on ?? this.on,
      key: key ?? this.key,
      scale: scale ?? this.scale,
      strength: strength ?? this.strength,
      speedMs: speedMs ?? this.speedMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AutoPitchSettings &&
          on == other.on &&
          key == other.key &&
          scale == other.scale &&
          strength == other.strength &&
          speedMs == other.speedMs;

  @override
  int get hashCode => Object.hash(on, key, scale, strength, speedMs);
}

class TrackFx {
  // High-pass filter
  final bool hpfOn;
  final double hpfFreq; // Hz (20..500)

  // 3-band EQ
  final bool eqOn;
  final double lowGainDb; // @120 Hz shelf (-12..+12)
  final double midGainDb; // @1 kHz peak Q=1 (-12..+12)
  final double highGainDb; // @8 kHz shelf (-12..+12)

  // Compressor
  final bool compOn;
  final double compThresholdDb; // -40..0
  final double compRatio; // 1..12
  final double compAttackMs; // 1..100
  final double compReleaseMs; // 10..500
  final double compMakeupDb; // 0..18

  // Distortion
  final bool distOn;
  final double distDrive; // 1..10

  // Delay
  final bool delayOn;
  final double delayTimeMs; // 50..1000
  final double delayFeedback; // 0..0.85
  final double delayMix; // 0..1

  // Reverb
  final bool reverbOn;
  final double reverbRoomSize; // 0..1
  final double reverbDamping; // 0..1
  final double reverbMix; // 0..1

  const TrackFx({
    this.hpfOn = false,
    this.hpfFreq = 80.0,
    this.eqOn = false,
    this.lowGainDb = 0.0,
    this.midGainDb = 0.0,
    this.highGainDb = 0.0,
    this.compOn = false,
    this.compThresholdDb = -18.0,
    this.compRatio = 3.0,
    this.compAttackMs = 10.0,
    this.compReleaseMs = 120.0,
    this.compMakeupDb = 0.0,
    this.distOn = false,
    this.distDrive = 2.0,
    this.delayOn = false,
    this.delayTimeMs = 280.0,
    this.delayFeedback = 0.35,
    this.delayMix = 0.25,
    this.reverbOn = false,
    this.reverbRoomSize = 0.55,
    this.reverbDamping = 0.45,
    this.reverbMix = 0.22,
  });

  bool get hasAnyActive =>
      hpfOn || eqOn || compOn || distOn || delayOn || reverbOn;

  bool get hasTail => (delayOn && delayMix > 0) || (reverbOn && reverbMix > 0);

  Map<String, dynamic> toJson() => {
        'hpfOn': hpfOn,
        'hpfFreq': hpfFreq,
        'eqOn': eqOn,
        'lowGainDb': lowGainDb,
        'midGainDb': midGainDb,
        'highGainDb': highGainDb,
        'compOn': compOn,
        'compThresholdDb': compThresholdDb,
        'compRatio': compRatio,
        'compAttackMs': compAttackMs,
        'compReleaseMs': compReleaseMs,
        'compMakeupDb': compMakeupDb,
        'distOn': distOn,
        'distDrive': distDrive,
        'delayOn': delayOn,
        'delayTimeMs': delayTimeMs,
        'delayFeedback': delayFeedback,
        'delayMix': delayMix,
        'reverbOn': reverbOn,
        'reverbRoomSize': reverbRoomSize,
        'reverbDamping': reverbDamping,
        'reverbMix': reverbMix,
      };

  factory TrackFx.fromJson(Map<String, dynamic> json) => TrackFx(
        hpfOn: _asBool(json['hpfOn'], false),
        hpfFreq: _asDouble(json['hpfFreq'], 80.0),
        eqOn: _asBool(json['eqOn'], false),
        lowGainDb: _asDouble(json['lowGainDb'], 0.0),
        midGainDb: _asDouble(json['midGainDb'], 0.0),
        highGainDb: _asDouble(json['highGainDb'], 0.0),
        compOn: _asBool(json['compOn'], false),
        compThresholdDb: _asDouble(json['compThresholdDb'], -18.0),
        compRatio: _asDouble(json['compRatio'], 3.0),
        compAttackMs: _asDouble(json['compAttackMs'], 10.0),
        compReleaseMs: _asDouble(json['compReleaseMs'], 120.0),
        compMakeupDb: _asDouble(json['compMakeupDb'], 0.0),
        distOn: _asBool(json['distOn'], false),
        distDrive: _asDouble(json['distDrive'], 2.0),
        delayOn: _asBool(json['delayOn'], false),
        delayTimeMs: _asDouble(json['delayTimeMs'], 280.0),
        delayFeedback: _asDouble(json['delayFeedback'], 0.35),
        delayMix: _asDouble(json['delayMix'], 0.25),
        reverbOn: _asBool(json['reverbOn'], false),
        reverbRoomSize: _asDouble(json['reverbRoomSize'], 0.55),
        reverbDamping: _asDouble(json['reverbDamping'], 0.45),
        reverbMix: _asDouble(json['reverbMix'], 0.22),
      );

  TrackFx copyWith({
    bool? hpfOn,
    double? hpfFreq,
    bool? eqOn,
    double? lowGainDb,
    double? midGainDb,
    double? highGainDb,
    bool? compOn,
    double? compThresholdDb,
    double? compRatio,
    double? compAttackMs,
    double? compReleaseMs,
    double? compMakeupDb,
    bool? distOn,
    double? distDrive,
    bool? delayOn,
    double? delayTimeMs,
    double? delayFeedback,
    double? delayMix,
    bool? reverbOn,
    double? reverbRoomSize,
    double? reverbDamping,
    double? reverbMix,
  }) {
    return TrackFx(
      hpfOn: hpfOn ?? this.hpfOn,
      hpfFreq: hpfFreq ?? this.hpfFreq,
      eqOn: eqOn ?? this.eqOn,
      lowGainDb: lowGainDb ?? this.lowGainDb,
      midGainDb: midGainDb ?? this.midGainDb,
      highGainDb: highGainDb ?? this.highGainDb,
      compOn: compOn ?? this.compOn,
      compThresholdDb: compThresholdDb ?? this.compThresholdDb,
      compRatio: compRatio ?? this.compRatio,
      compAttackMs: compAttackMs ?? this.compAttackMs,
      compReleaseMs: compReleaseMs ?? this.compReleaseMs,
      compMakeupDb: compMakeupDb ?? this.compMakeupDb,
      distOn: distOn ?? this.distOn,
      distDrive: distDrive ?? this.distDrive,
      delayOn: delayOn ?? this.delayOn,
      delayTimeMs: delayTimeMs ?? this.delayTimeMs,
      delayFeedback: delayFeedback ?? this.delayFeedback,
      delayMix: delayMix ?? this.delayMix,
      reverbOn: reverbOn ?? this.reverbOn,
      reverbRoomSize: reverbRoomSize ?? this.reverbRoomSize,
      reverbDamping: reverbDamping ?? this.reverbDamping,
      reverbMix: reverbMix ?? this.reverbMix,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackFx &&
          hpfOn == other.hpfOn &&
          hpfFreq == other.hpfFreq &&
          eqOn == other.eqOn &&
          lowGainDb == other.lowGainDb &&
          midGainDb == other.midGainDb &&
          highGainDb == other.highGainDb &&
          compOn == other.compOn &&
          compThresholdDb == other.compThresholdDb &&
          compRatio == other.compRatio &&
          compAttackMs == other.compAttackMs &&
          compReleaseMs == other.compReleaseMs &&
          compMakeupDb == other.compMakeupDb &&
          distOn == other.distOn &&
          distDrive == other.distDrive &&
          delayOn == other.delayOn &&
          delayTimeMs == other.delayTimeMs &&
          delayFeedback == other.delayFeedback &&
          delayMix == other.delayMix &&
          reverbOn == other.reverbOn &&
          reverbRoomSize == other.reverbRoomSize &&
          reverbDamping == other.reverbDamping &&
          reverbMix == other.reverbMix;

  @override
  int get hashCode => Object.hashAll([
        hpfOn,
        hpfFreq,
        eqOn,
        lowGainDb,
        midGainDb,
        highGainDb,
        compOn,
        compThresholdDb,
        compRatio,
        compAttackMs,
        compReleaseMs,
        compMakeupDb,
        distOn,
        distDrive,
        delayOn,
        delayTimeMs,
        delayFeedback,
        delayMix,
        reverbOn,
        reverbRoomSize,
        reverbDamping,
        reverbMix,
      ]);
}

class MasterFx {
  final bool eqOn;
  final double lowGainDb;
  final double midGainDb;
  final double highGainDb;
  final bool compOn;
  final double compThresholdDb;
  final double compRatio;
  final double compAttackMs;
  final double compReleaseMs;
  final double compMakeupDb;

  const MasterFx({
    this.eqOn = false,
    this.lowGainDb = 0.0,
    this.midGainDb = 0.0,
    this.highGainDb = 0.0,
    this.compOn = true,
    this.compThresholdDb = -10.0,
    this.compRatio = 2.5,
    this.compAttackMs = 15.0,
    this.compReleaseMs = 150.0,
    this.compMakeupDb = 0.0,
  });

  factory MasterFx.fromTrackFx(TrackFx fx) => MasterFx(
        eqOn: fx.eqOn,
        lowGainDb: fx.lowGainDb,
        midGainDb: fx.midGainDb,
        highGainDb: fx.highGainDb,
        compOn: fx.compOn,
        compThresholdDb: fx.compThresholdDb,
        compRatio: fx.compRatio,
        compAttackMs: fx.compAttackMs,
        compReleaseMs: fx.compReleaseMs,
        compMakeupDb: fx.compMakeupDb,
      );

  TrackFx toTrackFx() => TrackFx(
        eqOn: eqOn,
        lowGainDb: lowGainDb,
        midGainDb: midGainDb,
        highGainDb: highGainDb,
        compOn: compOn,
        compThresholdDb: compThresholdDb,
        compRatio: compRatio,
        compAttackMs: compAttackMs,
        compReleaseMs: compReleaseMs,
        compMakeupDb: compMakeupDb,
      );

  Map<String, dynamic> toJson() => {
        'eqOn': eqOn,
        'lowGainDb': lowGainDb,
        'midGainDb': midGainDb,
        'highGainDb': highGainDb,
        'compOn': compOn,
        'compThresholdDb': compThresholdDb,
        'compRatio': compRatio,
        'compAttackMs': compAttackMs,
        'compReleaseMs': compReleaseMs,
        'compMakeupDb': compMakeupDb,
      };

  factory MasterFx.fromJson(Map<String, dynamic> json) => MasterFx(
        eqOn: _asBool(json['eqOn'], false),
        lowGainDb: _asDouble(json['lowGainDb'], 0.0),
        midGainDb: _asDouble(json['midGainDb'], 0.0),
        highGainDb: _asDouble(json['highGainDb'], 0.0),
        compOn: _asBool(json['compOn'], true),
        compThresholdDb: _asDouble(json['compThresholdDb'], -10.0),
        compRatio: _asDouble(json['compRatio'], 2.5),
        compAttackMs: _asDouble(json['compAttackMs'], 15.0),
        compReleaseMs: _asDouble(json['compReleaseMs'], 150.0),
        compMakeupDb: _asDouble(json['compMakeupDb'], 0.0),
      );

  MasterFx copyWith({
    bool? eqOn,
    double? lowGainDb,
    double? midGainDb,
    double? highGainDb,
    bool? compOn,
    double? compThresholdDb,
    double? compRatio,
    double? compAttackMs,
    double? compReleaseMs,
    double? compMakeupDb,
  }) {
    return MasterFx(
      eqOn: eqOn ?? this.eqOn,
      lowGainDb: lowGainDb ?? this.lowGainDb,
      midGainDb: midGainDb ?? this.midGainDb,
      highGainDb: highGainDb ?? this.highGainDb,
      compOn: compOn ?? this.compOn,
      compThresholdDb: compThresholdDb ?? this.compThresholdDb,
      compRatio: compRatio ?? this.compRatio,
      compAttackMs: compAttackMs ?? this.compAttackMs,
      compReleaseMs: compReleaseMs ?? this.compReleaseMs,
      compMakeupDb: compMakeupDb ?? this.compMakeupDb,
    );
  }
}

const int kMaxFxHistoryEntries = 50;

class FxHistoryEntry {
  final String id;
  final String description;
  final DateTime timestamp;
  final TrackFx fx;

  const FxHistoryEntry({
    required this.id,
    required this.description,
    required this.timestamp,
    required this.fx,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'description': description,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'fx': fx.toJson(),
      };

  factory FxHistoryEntry.fromJson(Map<String, dynamic> json) {
    final tsRaw = json['timestamp'] as String?;
    final fxRaw = json['fx'];
    return FxHistoryEntry(
      id: (json['id'] as String?) ?? '',
      description: (json['description'] as String?) ?? 'Cambio de FX',
      timestamp:
          (tsRaw != null ? DateTime.tryParse(tsRaw)?.toLocal() : null) ??
              DateTime.now(),
      fx: fxRaw is Map<String, dynamic>
          ? TrackFx.fromJson(fxRaw)
          : const TrackFx(),
    );
  }
}

class Clip {
  final String id;
  final String name;
  final Float32List samples; // mono at kSampleRate
  final int startSample;
  final Float32List peaks; // interleaved min,max pairs downsampled

  Clip({
    required this.id,
    required this.name,
    required this.samples,
    required this.startSample,
    Float32List? peaks,
  }) : peaks = peaks ?? computePeaks(samples);

  int get length => samples.length;
  int get endSample => startSample + samples.length;

  Map<String, dynamic> toMetadataJson({required String audioFile}) => {
        'id': id,
        'name': name,
        'startSample': startSample,
        'audioFile': audioFile,
      };

  Clip copyWith({
    String? name,
    Float32List? samples,
    int? startSample,
    Float32List? peaks,
  }) {
    return Clip(
      id: id,
      name: name ?? this.name,
      samples: samples ?? this.samples,
      startSample: startSample ?? this.startSample,
      peaks: peaks ?? (samples != null ? computePeaks(samples) : this.peaks),
    );
  }

  /// Precomputes min/max peak buckets (default ~512 samples per bucket ≈ 86 buckets/sec).
  static Float32List computePeaks(Float32List samples, {int bucketSize = 512}) {
    if (samples.isEmpty) return Float32List(0);
    final int buckets = (samples.length + bucketSize - 1) ~/ bucketSize;
    final out = Float32List(buckets * 2);
    for (int b = 0; b < buckets; b++) {
      final int start = b * bucketSize;
      int end = start + bucketSize;
      if (end > samples.length) end = samples.length;
      double mn = 1.0;
      double mx = -1.0;
      for (int i = start; i < end; i++) {
        final v = samples[i];
        if (v < mn) mn = v;
        if (v > mx) mx = v;
      }
      out[b * 2] = mn;
      out[b * 2 + 1] = mx;
    }
    return out;
  }
}

class Track {
  final String id;
  final String name;
  final List<Clip> clips;
  final double volume; // 0..1.5
  final double pan; // -1..1
  final bool mute;
  final bool solo;
  final TrackFx fx;
  final List<FxHistoryEntry> fxHistory;
  final AutoPitchSettings autoPitch;
  final int colorValue;

  const Track({
    required this.id,
    required this.name,
    this.clips = const [],
    this.volume = 1.0,
    this.pan = 0.0,
    this.mute = false,
    this.solo = false,
    this.fx = const TrackFx(),
    this.fxHistory = const [],
    this.autoPitch = const AutoPitchSettings(),
    this.colorValue = 0xFF00C4B4,
  });

  Map<String, dynamic> toMetadataJson() => {
        'id': id,
        'name': name,
        'volume': volume,
        'pan': pan,
        'mute': mute,
        'solo': solo,
        'colorValue': colorValue,
        'fx': fx.toJson(),
        'fxHistory': fxHistory.map((e) => e.toJson()).toList(),
        'autoPitch': autoPitch.toJson(),
        'clips': clips
            .map((c) => c.toMetadataJson(audioFile: 'clips/${c.id}.wav'))
            .toList(),
      };

  factory Track.fromMetadataJson(
    Map<String, dynamic> json,
    List<Clip> clips,
  ) {
    final fxRaw = json['fx'];
    final fxHistoryRaw = json['fxHistory'];
    final fxHistory = fxHistoryRaw is List<dynamic>
        ? fxHistoryRaw
            .whereType<Map<String, dynamic>>()
            .map(FxHistoryEntry.fromJson)
            .toList()
        : const <FxHistoryEntry>[];
    final apRaw = json['autoPitch'];
    return Track(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Pista',
      clips: clips,
      volume: _asDouble(json['volume'], 1.0),
      pan: _asDouble(json['pan'], 0.0),
      mute: _asBool(json['mute'], false),
      solo: _asBool(json['solo'], false),
      colorValue: _asInt(json['colorValue'], 0xFF00C4B4),
      fx: fxRaw is Map<String, dynamic> ? TrackFx.fromJson(fxRaw) : const TrackFx(),
      fxHistory: fxHistory,
      autoPitch: apRaw is Map<String, dynamic>
          ? AutoPitchSettings.fromJson(apRaw)
          : const AutoPitchSettings(),
    );
  }

  Track copyWith({
    String? name,
    List<Clip>? clips,
    double? volume,
    double? pan,
    bool? mute,
    bool? solo,
    TrackFx? fx,
    List<FxHistoryEntry>? fxHistory,
    AutoPitchSettings? autoPitch,
    int? colorValue,
  }) {
    return Track(
      id: id,
      name: name ?? this.name,
      clips: clips ?? this.clips,
      volume: volume ?? this.volume,
      pan: pan ?? this.pan,
      mute: mute ?? this.mute,
      solo: solo ?? this.solo,
      fx: fx ?? this.fx,
      fxHistory: fxHistory ?? this.fxHistory,
      autoPitch: autoPitch ?? this.autoPitch,
      colorValue: colorValue ?? this.colorValue,
    );
  }
}

class Project {
  final String id;
  final String name;
  final List<Track> tracks;
  final MasterFx master;
  final List<FxHistoryEntry> masterFxHistory;
  final String lyrics;
  final int sampleRate;
  final int bpm;
  final DateTime? updatedAt;
  final String? ownerId; // Ready for Firebase Auth / Phase 4 collaboration
  final List<String> memberIds; // Ready for Phase 4 collaboration

  const Project({
    this.id = '',
    this.name = 'Proyecto sin título',
    this.tracks = const [],
    this.master = const MasterFx(),
    this.masterFxHistory = const [],
    this.lyrics = '',
    this.sampleRate = kSampleRate,
    this.bpm = 120,
    this.updatedAt,
    this.ownerId,
    this.memberIds = const [],
  });

  int get totalSamples {
    int maxEnd = 0;
    for (final t in tracks) {
      for (final c in t.clips) {
        if (c.endSample > maxEnd) maxEnd = c.endSample;
      }
    }
    return maxEnd;
  }

  double get durationSec => sampleRate > 0 ? totalSamples / sampleRate : 0.0;

  Map<String, dynamic> toMetadataJson() => {
        'schemaVersion': 1,
        'id': id,
        'name': name,
        'sampleRate': sampleRate,
        'bpm': bpm,
        'updatedAt': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
        'durationSec': durationSec,
        'ownerId': ownerId,
        'memberIds': memberIds,
        'master': master.toJson(),
        'masterFxHistory': masterFxHistory.map((e) => e.toJson()).toList(),
        'lyrics': lyrics,
        'tracks': tracks.map((t) => t.toMetadataJson()).toList(),
      };

  Project copyWith({
    String? id,
    String? name,
    List<Track>? tracks,
    MasterFx? master,
    List<FxHistoryEntry>? masterFxHistory,
    String? lyrics,
    int? bpm,
    DateTime? updatedAt,
    String? ownerId,
    List<String>? memberIds,
  }) {
    return Project(
      id: id ?? this.id,
      name: name ?? this.name,
      tracks: tracks ?? this.tracks,
      master: master ?? this.master,
      masterFxHistory: masterFxHistory ?? this.masterFxHistory,
      lyrics: lyrics ?? this.lyrics,
      sampleRate: sampleRate,
      bpm: bpm ?? this.bpm,
      updatedAt: updatedAt ?? this.updatedAt,
      ownerId: ownerId ?? this.ownerId,
      memberIds: memberIds ?? this.memberIds,
    );
  }
}
