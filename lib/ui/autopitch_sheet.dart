import 'package:flutter/material.dart';

import '../models/project.dart';

class AutoPitchSheet extends StatefulWidget {
  final String trackName;
  final AutoPitchSettings initialSettings;
  final ValueChanged<AutoPitchSettings> onChanged;

  const AutoPitchSheet({
    super.key,
    required this.trackName,
    required this.initialSettings,
    required this.onChanged,
  });

  @override
  State<AutoPitchSheet> createState() => _AutoPitchSheetState();
}

class _AutoPitchSheetState extends State<AutoPitchSheet> {
  late AutoPitchSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
  }

  void _update(AutoPitchSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  String _scaleLabel(ScaleType scale) {
    switch (scale) {
      case ScaleType.major:
        return 'Mayor';
      case ScaleType.minor:
        return 'Menor';
      case ScaleType.chromatic:
        return 'Cromática';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.auto_fix_high, color: theme.colorScheme.secondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'AutoPitch · ${widget.trackName}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Switch(
                  value: _settings.on,
                  onChanged: (v) => _update(_settings.copyWith(on: v)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Opacity(
              opacity: _settings.on ? 1.0 : 0.45,
              child: IgnorePointer(
                ignoring: !_settings.on,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _settings.key % 12,
                            decoration: const InputDecoration(
                              labelText: 'Tonalidad',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: List.generate(
                              12,
                              (i) => DropdownMenuItem(
                                value: i,
                                child: Text(kNoteNamesEs[i]),
                              ),
                            ),
                            onChanged: (k) {
                              if (k != null) _update(_settings.copyWith(key: k));
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<ScaleType>(
                            initialValue: _settings.scale,
                            decoration: const InputDecoration(
                              labelText: 'Escala',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: ScaleType.values
                                .map((s) => DropdownMenuItem(
                                      value: s,
                                      child: Text(_scaleLabel(s)),
                                    ))
                                .toList(),
                            onChanged: (s) {
                              if (s != null) _update(_settings.copyWith(scale: s));
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Intensidad'),
                        Text('${(_settings.strength * 100).round()}%'),
                      ],
                    ),
                    Slider(
                      value: _settings.strength,
                      min: 0,
                      max: 1,
                      onChanged: (v) => _update(_settings.copyWith(strength: v)),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Velocidad'),
                        Text('${_settings.speedMs.round()} ms'),
                      ],
                    ),
                    Slider(
                      value: _settings.speedMs.clamp(0, 120),
                      min: 0,
                      max: 120,
                      onChanged: (v) => _update(_settings.copyWith(speedMs: v)),
                    ),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Robot', style: TextStyle(fontSize: 12, color: Colors.white54)),
                        Text('Natural', style: TextStyle(fontSize: 12, color: Colors.white54)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
