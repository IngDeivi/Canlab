import 'package:flutter/material.dart';

import '../models/presets.dart';
import '../models/project.dart';

class FxSheet extends StatefulWidget {
  final String title;
  final TrackFx initialFx;
  final bool isMaster;
  final ValueChanged<TrackFx> onChanged;

  const FxSheet({
    super.key,
    required this.title,
    required this.initialFx,
    required this.onChanged,
    this.isMaster = false,
  });

  @override
  State<FxSheet> createState() => _FxSheetState();
}

class _FxSheetState extends State<FxSheet> {
  late TrackFx _fx;
  String? _selectedPreset;

  @override
  void initState() {
    super.initState();
    _fx = widget.initialFx;
    _syncPresetName();
  }

  void _syncPresetName() {
    for (final p in kFxPresets) {
      if (p.fx == _fx) {
        _selectedPreset = p.name;
        return;
      }
    }
    _selectedPreset = null;
  }

  void _update(TrackFx next, {bool fromPreset = false}) {
    setState(() {
      _fx = next;
      if (!fromPreset) {
        _syncPresetName();
      }
    });
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                child: Row(
                  children: [
                    Icon(Icons.tune, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _update(const TrackFx()),
                      child: const Text('Reset'),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    if (!widget.isMaster) ...[
                      DropdownButtonFormField<String>(
                        initialValue: _selectedPreset,
                        decoration: const InputDecoration(
                          labelText: 'Preset de efectos',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        hint: const Text('Personalizado'),
                        items: kFxPresets
                            .map((p) => DropdownMenuItem(
                                  value: p.name,
                                  child: Text(p.name),
                                ))
                            .toList(),
                        onChanged: (name) {
                          if (name == null) return;
                          final preset = kFxPresets.firstWhere((p) => p.name == name);
                          _selectedPreset = preset.name;
                          _update(preset.fx, fromPreset: true);
                        },
                      ),
                      const SizedBox(height: 14),
                      _FxCard(
                        title: 'Filtro paso alto (HPF)',
                        enabled: _fx.hpfOn,
                        onToggle: (v) => _update(_fx.copyWith(hpfOn: v)),
                        children: [
                          _SliderRow(
                            label: 'Corte',
                            value: _fx.hpfFreq,
                            min: 20,
                            max: 500,
                            unit: '${_fx.hpfFreq.round()} Hz',
                            onChanged: (v) => _update(_fx.copyWith(hpfFreq: v)),
                          ),
                        ],
                      ),
                    ],
                    _FxCard(
                      title: 'Ecualizador (3 bandas)',
                      enabled: _fx.eqOn,
                      onToggle: (v) => _update(_fx.copyWith(eqOn: v)),
                      children: [
                        _SliderRow(
                          label: 'Graves (120 Hz)',
                          value: _fx.lowGainDb,
                          min: -12,
                          max: 12,
                          unit: '${_fx.lowGainDb.toStringAsFixed(1)} dB',
                          onChanged: (v) => _update(_fx.copyWith(lowGainDb: v)),
                        ),
                        _SliderRow(
                          label: 'Medios (1 kHz)',
                          value: _fx.midGainDb,
                          min: -12,
                          max: 12,
                          unit: '${_fx.midGainDb.toStringAsFixed(1)} dB',
                          onChanged: (v) => _update(_fx.copyWith(midGainDb: v)),
                        ),
                        _SliderRow(
                          label: 'Agudos (8 kHz)',
                          value: _fx.highGainDb,
                          min: -12,
                          max: 12,
                          unit: '${_fx.highGainDb.toStringAsFixed(1)} dB',
                          onChanged: (v) => _update(_fx.copyWith(highGainDb: v)),
                        ),
                      ],
                    ),
                    _FxCard(
                      title: 'Compresor',
                      enabled: _fx.compOn,
                      onToggle: (v) => _update(_fx.copyWith(compOn: v)),
                      children: [
                        _SliderRow(
                          label: 'Umbral',
                          value: _fx.compThresholdDb,
                          min: -40,
                          max: 0,
                          unit: '${_fx.compThresholdDb.toStringAsFixed(1)} dB',
                          onChanged: (v) => _update(_fx.copyWith(compThresholdDb: v)),
                        ),
                        _SliderRow(
                          label: 'Ratio',
                          value: _fx.compRatio,
                          min: 1,
                          max: 12,
                          unit: '${_fx.compRatio.toStringAsFixed(1)}:1',
                          onChanged: (v) => _update(_fx.copyWith(compRatio: v)),
                        ),
                        _SliderRow(
                          label: 'Ataque',
                          value: _fx.compAttackMs,
                          min: 1,
                          max: 100,
                          unit: '${_fx.compAttackMs.round()} ms',
                          onChanged: (v) => _update(_fx.copyWith(compAttackMs: v)),
                        ),
                        _SliderRow(
                          label: 'Liberación',
                          value: _fx.compReleaseMs,
                          min: 10,
                          max: 500,
                          unit: '${_fx.compReleaseMs.round()} ms',
                          onChanged: (v) => _update(_fx.copyWith(compReleaseMs: v)),
                        ),
                        _SliderRow(
                          label: 'Ganancia',
                          value: _fx.compMakeupDb,
                          min: 0,
                          max: 18,
                          unit: '+${_fx.compMakeupDb.toStringAsFixed(1)} dB',
                          onChanged: (v) => _update(_fx.copyWith(compMakeupDb: v)),
                        ),
                      ],
                    ),
                    if (!widget.isMaster) ...[
                      _FxCard(
                        title: 'Distorsión',
                        enabled: _fx.distOn,
                        onToggle: (v) => _update(_fx.copyWith(distOn: v)),
                        children: [
                          _SliderRow(
                            label: 'Drive',
                            value: _fx.distDrive,
                            min: 1,
                            max: 10,
                            unit: _fx.distDrive.toStringAsFixed(1),
                            onChanged: (v) => _update(_fx.copyWith(distDrive: v)),
                          ),
                        ],
                      ),
                      _FxCard(
                        title: 'Delay (Eco)',
                        enabled: _fx.delayOn,
                        onToggle: (v) => _update(_fx.copyWith(delayOn: v)),
                        children: [
                          _SliderRow(
                            label: 'Tiempo',
                            value: _fx.delayTimeMs,
                            min: 50,
                            max: 1000,
                            unit: '${_fx.delayTimeMs.round()} ms',
                            onChanged: (v) => _update(_fx.copyWith(delayTimeMs: v)),
                          ),
                          _SliderRow(
                            label: 'Feedback',
                            value: _fx.delayFeedback,
                            min: 0,
                            max: 0.85,
                            unit: '${(_fx.delayFeedback * 100).round()}%',
                            onChanged: (v) => _update(_fx.copyWith(delayFeedback: v)),
                          ),
                          _SliderRow(
                            label: 'Mezcla',
                            value: _fx.delayMix,
                            min: 0,
                            max: 1,
                            unit: '${(_fx.delayMix * 100).round()}%',
                            onChanged: (v) => _update(_fx.copyWith(delayMix: v)),
                          ),
                        ],
                      ),
                      _FxCard(
                        title: 'Reverb',
                        enabled: _fx.reverbOn,
                        onToggle: (v) => _update(_fx.copyWith(reverbOn: v)),
                        children: [
                          _SliderRow(
                            label: 'Sala',
                            value: _fx.reverbRoomSize,
                            min: 0,
                            max: 1,
                            unit: '${(_fx.reverbRoomSize * 100).round()}%',
                            onChanged: (v) => _update(_fx.copyWith(reverbRoomSize: v)),
                          ),
                          _SliderRow(
                            label: 'Amortiguación',
                            value: _fx.reverbDamping,
                            min: 0,
                            max: 1,
                            unit: '${(_fx.reverbDamping * 100).round()}%',
                            onChanged: (v) => _update(_fx.copyWith(reverbDamping: v)),
                          ),
                          _SliderRow(
                            label: 'Mezcla',
                            value: _fx.reverbMix,
                            min: 0,
                            max: 1,
                            unit: '${(_fx.reverbMix * 100).round()}%',
                            onChanged: (v) => _update(_fx.copyWith(reverbMix: v)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FxCard extends StatelessWidget {
  final String title;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final List<Widget> children;

  const _FxCard({
    required this.title,
    required this.enabled,
    required this.onToggle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: const Color(0xFF1F232A),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 10, 10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: enabled ? Colors.white : Colors.white54,
                    ),
                  ),
                ),
                Switch(value: enabled, onChanged: onToggle),
              ],
            ),
            if (enabled) ...children,
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String unit;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              Text(unit, style: const TextStyle(fontSize: 12, color: Colors.white)),
            ],
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
