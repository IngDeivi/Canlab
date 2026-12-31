import 'package:flutter/material.dart';

import '../models/presets.dart';
import '../models/project.dart';

const String kCustomPresetValue = '__custom__';

class FxSheet extends StatefulWidget {
  final String title;
  final TrackFx initialFx;
  final List<FxHistoryEntry> initialHistory;
  final List<FxPreset> initialCustomPresets;
  final bool isMaster;
  final ValueChanged<TrackFx> onChanged;
  final void Function(String description, TrackFx fx, TrackFx? baselineFx)?
      onRecordHistory;
  final VoidCallback? onClearHistory;
  final Future<FxPreset> Function(String name, TrackFx fx)? onSaveCustomPreset;
  final Future<void> Function(String name)? onDeleteCustomPreset;

  const FxSheet({
    super.key,
    required this.title,
    required this.initialFx,
    required this.onChanged,
    this.initialHistory = const [],
    this.initialCustomPresets = const [],
    this.onRecordHistory,
    this.onClearHistory,
    this.onSaveCustomPreset,
    this.onDeleteCustomPreset,
    this.isMaster = false,
  });

  @override
  State<FxSheet> createState() => _FxSheetState();
}

class _FxSheetState extends State<FxSheet> {
  late TrackFx _fx;
  late TrackFx _lastRecordedFx;
  late List<FxHistoryEntry> _history;
  late List<FxPreset> _customPresets;
  late String _selectedPresetValue;
  String? _savedPresetFeedback;
  bool _showHistory = false;
  int _localEntryCounter = 0;

  @override
  void initState() {
    super.initState();
    _fx = widget.initialFx;
    _lastRecordedFx = widget.initialFx;
    _history = List<FxHistoryEntry>.from(widget.initialHistory);
    _customPresets = List<FxPreset>.from(widget.initialCustomPresets);
    _syncPresetName();
  }

  void _syncPresetName() {
    if (!_fx.hasAnyActive) {
      _selectedPresetValue = 'builtin:Ninguno';
      return;
    }
    for (final p in _customPresets) {
      if (p.fx == _fx) {
        _selectedPresetValue = 'custom:${p.name}';
        return;
      }
    }
    for (final p in kFxPresets) {
      if (p.fx == _fx) {
        _selectedPresetValue = 'builtin:${p.name}';
        return;
      }
    }
    _selectedPresetValue = kCustomPresetValue;
  }

  void _update(TrackFx next, {bool fromPreset = false}) {
    setState(() {
      _fx = next;
      _savedPresetFeedback = null;
      if (!fromPreset) {
        _syncPresetName();
      }
    });
    widget.onChanged(next);
  }

  List<DropdownMenuItem<String>> _buildPresetItems() {
    final items = <DropdownMenuItem<String>>[
      for (final p in kFxPresets)
        DropdownMenuItem<String>(
          value: 'builtin:${p.name}',
          child: Text(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      for (final p in _customPresets)
        DropdownMenuItem<String>(
          value: 'custom:${p.name}',
          child: Row(
            children: [
              const Icon(Icons.bookmark_outline, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      const DropdownMenuItem<String>(
        value: kCustomPresetValue,
        child: Row(
          children: [
            Icon(Icons.tune, size: 16),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Personalizado',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    ];
    return items;
  }

  void _onPresetSelected(String? val) {
    if (val == null) return;
    if (val == kCustomPresetValue) {
      setState(() {
        _selectedPresetValue = kCustomPresetValue;
        _savedPresetFeedback = null;
      });
      return;
    }
    if (val.startsWith('builtin:')) {
      final name = val.substring('builtin:'.length);
      final preset = kFxPresets.firstWhere((p) => p.name == name);
      setState(() => _selectedPresetValue = val);
      _update(preset.fx, fromPreset: true);
      _recordChange('Preset: ${preset.name}', preset.fx);
      return;
    }
    if (val.startsWith('custom:')) {
      final name = val.substring('custom:'.length);
      final preset = _customPresets.firstWhere((p) => p.name == name);
      setState(() => _selectedPresetValue = val);
      _update(preset.fx, fromPreset: true);
      _recordChange('Preset: ${preset.name}', preset.fx);
    }
  }

  Future<void> _deleteSelectedCustomPreset() async {
    if (!_selectedPresetValue.startsWith('custom:')) return;
    final name = _selectedPresetValue.substring('custom:'.length);
    setState(() {
      _customPresets = _customPresets
          .where((p) => p.name.toLowerCase() != name.toLowerCase())
          .toList();
      _selectedPresetValue = kCustomPresetValue;
      _savedPresetFeedback = null;
    });
    await widget.onDeleteCustomPreset?.call(name);
  }

  Future<void> _showSavePresetDialog() async {
    final initialText = _selectedPresetValue.startsWith('custom:')
        ? _selectedPresetValue.substring('custom:'.length)
        : '';

    final savedName = await showDialog<String>(
      context: context,
      builder: (_) => _SavePresetDialog(initialName: initialText),
    );
    if (savedName == null || !mounted) return;

    final saved = await widget.onSaveCustomPreset?.call(savedName, _fx) ??
        FxPreset(savedName, _fx, isCustom: true);
    if (!mounted) return;
    setState(() {
      final next = List<FxPreset>.from(_customPresets);
      final idx = next.indexWhere(
        (p) => p.name.toLowerCase() == saved.name.toLowerCase(),
      );
      if (idx != -1) {
        next[idx] = saved;
      } else {
        next.add(saved);
      }
      _customPresets = next;
      _selectedPresetValue = 'custom:${saved.name}';
      _savedPresetFeedback = 'Preset "${saved.name}" guardado en la lista.';
    });
  }

  void _recordChange(String description, TrackFx next) {
    if (next == _lastRecordedFx) return;
    final TrackFx? baseline = _history.isEmpty ? _lastRecordedFx : null;
    final now = DateTime.now();
    final newEntry = FxHistoryEntry(
      id: 'local_${_localEntryCounter++}',
      description: description,
      timestamp: now,
      fx: next,
    );
    setState(() {
      if (baseline != null) {
        final baseEntry = FxHistoryEntry(
          id: 'local_${_localEntryCounter++}',
          description: 'Estado inicial',
          timestamp: now,
          fx: baseline,
        );
        _history = [newEntry, baseEntry];
      } else {
        _history = [newEntry, ..._history]
            .take(kMaxFxHistoryEntries)
            .toList();
      }
      _lastRecordedFx = next;
    });
    widget.onRecordHistory?.call(description, next, baseline);
  }

  void _clearHistory() {
    setState(() {
      _history = [];
      _lastRecordedFx = _fx;
    });
    widget.onClearHistory?.call();
  }

  String _formatSignedDb(double v) =>
      v > 0 ? '+${v.toStringAsFixed(1)} dB' : '${v.toStringAsFixed(1)} dB';

  String _formatClock(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  String _summarizeActiveFx(TrackFx fx) {
    final active = <String>[];
    if (!widget.isMaster && fx.hpfOn) active.add('HPF');
    if (fx.eqOn) active.add('EQ');
    if (fx.compOn) active.add('Comp');
    if (!widget.isMaster && fx.distOn) active.add('Dist');
    if (!widget.isMaster && fx.delayOn) active.add('Delay');
    if (!widget.isMaster && fx.reverbOn) active.add('Reverb');
    return active.isEmpty ? 'Sin FX activos' : active.join(', ');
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
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        const reset = TrackFx();
                        _update(reset);
                        _recordChange('Reset de FX', reset);
                      },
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: _TabButton(
                        label: 'Controles',
                        icon: Icons.tune,
                        selected: !_showHistory,
                        onTap: () => setState(() => _showHistory = false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _TabButton(
                        label: 'Historial (${_history.length})',
                        icon: Icons.history,
                        selected: _showHistory,
                        onTap: () => setState(() => _showHistory = true),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _showHistory
                    ? _buildHistoryView(context, scrollController)
                    : _buildControlsView(scrollController),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlsView(ScrollController scrollController) {
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        if (!widget.isMaster) ...[
          Row(
            children: [
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Preset de efectos',
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      key: const Key('fx_preset_dropdown'),
                      isExpanded: true,
                      isDense: true,
                      value: _selectedPresetValue,
                      items: _buildPresetItems(),
                      onChanged: _onPresetSelected,
                    ),
                  ),
                ),
              ),
              if (_selectedPresetValue.startsWith('custom:')) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Eliminar preset personalizado',
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.redAccent,
                  ),
                  onPressed: _deleteSelectedCustomPreset,
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          _FxCard(
            title: 'Filtro paso alto (HPF)',
            enabled: _fx.hpfOn,
            onToggle: (v) {
              final next = _fx.copyWith(hpfOn: v);
              _update(next);
              _recordChange('HPF: ${v ? 'activado' : 'desactivado'}', next);
            },
            children: [
              _SliderRow(
                label: 'Corte',
                value: _fx.hpfFreq,
                min: 20,
                max: 500,
                unit: '${_fx.hpfFreq.round()} Hz',
                onChanged: (v) => _update(_fx.copyWith(hpfFreq: v)),
                onChangeEnd: (v) => _recordChange(
                  'HPF · Corte: ${v.round()} Hz',
                  _fx,
                ),
              ),
            ],
          ),
        ],
        _FxCard(
          title: 'Ecualizador (3 bandas)',
          enabled: _fx.eqOn,
          onToggle: (v) {
            final next = _fx.copyWith(eqOn: v);
            _update(next);
            _recordChange(
              'Ecualizador: ${v ? 'activado' : 'desactivado'}',
              next,
            );
          },
          children: [
            _SliderRow(
              label: 'Graves (120 Hz)',
              value: _fx.lowGainDb,
              min: -12,
              max: 12,
              unit: '${_fx.lowGainDb.toStringAsFixed(1)} dB',
              onChanged: (v) => _update(_fx.copyWith(lowGainDb: v)),
              onChangeEnd: (v) => _recordChange(
                'EQ · Graves: ${_formatSignedDb(v)}',
                _fx,
              ),
            ),
            _SliderRow(
              label: 'Medios (1 kHz)',
              value: _fx.midGainDb,
              min: -12,
              max: 12,
              unit: '${_fx.midGainDb.toStringAsFixed(1)} dB',
              onChanged: (v) => _update(_fx.copyWith(midGainDb: v)),
              onChangeEnd: (v) => _recordChange(
                'EQ · Medios: ${_formatSignedDb(v)}',
                _fx,
              ),
            ),
            _SliderRow(
              label: 'Agudos (8 kHz)',
              value: _fx.highGainDb,
              min: -12,
              max: 12,
              unit: '${_fx.highGainDb.toStringAsFixed(1)} dB',
              onChanged: (v) => _update(_fx.copyWith(highGainDb: v)),
              onChangeEnd: (v) => _recordChange(
                'EQ · Agudos: ${_formatSignedDb(v)}',
                _fx,
              ),
            ),
          ],
        ),
        _FxCard(
          title: 'Compresor',
          enabled: _fx.compOn,
          onToggle: (v) {
            final next = _fx.copyWith(compOn: v);
            _update(next);
            _recordChange(
              'Compresor: ${v ? 'activado' : 'desactivado'}',
              next,
            );
          },
          children: [
            _SliderRow(
              label: 'Umbral',
              value: _fx.compThresholdDb,
              min: -40,
              max: 0,
              unit: '${_fx.compThresholdDb.toStringAsFixed(1)} dB',
              onChanged: (v) => _update(_fx.copyWith(compThresholdDb: v)),
              onChangeEnd: (v) => _recordChange(
                'Compresor · Umbral: ${v.toStringAsFixed(1)} dB',
                _fx,
              ),
            ),
            _SliderRow(
              label: 'Ratio',
              value: _fx.compRatio,
              min: 1,
              max: 12,
              unit: '${_fx.compRatio.toStringAsFixed(1)}:1',
              onChanged: (v) => _update(_fx.copyWith(compRatio: v)),
              onChangeEnd: (v) => _recordChange(
                'Compresor · Ratio: ${v.toStringAsFixed(1)}:1',
                _fx,
              ),
            ),
            _SliderRow(
              label: 'Ataque',
              value: _fx.compAttackMs,
              min: 1,
              max: 100,
              unit: '${_fx.compAttackMs.round()} ms',
              onChanged: (v) => _update(_fx.copyWith(compAttackMs: v)),
              onChangeEnd: (v) => _recordChange(
                'Compresor · Ataque: ${v.round()} ms',
                _fx,
              ),
            ),
            _SliderRow(
              label: 'Liberación',
              value: _fx.compReleaseMs,
              min: 10,
              max: 500,
              unit: '${_fx.compReleaseMs.round()} ms',
              onChanged: (v) => _update(_fx.copyWith(compReleaseMs: v)),
              onChangeEnd: (v) => _recordChange(
                'Compresor · Liberación: ${v.round()} ms',
                _fx,
              ),
            ),
            _SliderRow(
              label: 'Ganancia',
              value: _fx.compMakeupDb,
              min: 0,
              max: 18,
              unit: '+${_fx.compMakeupDb.toStringAsFixed(1)} dB',
              onChanged: (v) => _update(_fx.copyWith(compMakeupDb: v)),
              onChangeEnd: (v) => _recordChange(
                'Compresor · Ganancia: +${v.toStringAsFixed(1)} dB',
                _fx,
              ),
            ),
          ],
        ),
        if (!widget.isMaster) ...[
          _FxCard(
            title: 'Distorsión',
            enabled: _fx.distOn,
            onToggle: (v) {
              final next = _fx.copyWith(distOn: v);
              _update(next);
              _recordChange(
                'Distorsión: ${v ? 'activado' : 'desactivado'}',
                next,
              );
            },
            children: [
              _SliderRow(
                label: 'Drive',
                value: _fx.distDrive,
                min: 1,
                max: 10,
                unit: _fx.distDrive.toStringAsFixed(1),
                onChanged: (v) => _update(_fx.copyWith(distDrive: v)),
                onChangeEnd: (v) => _recordChange(
                  'Distorsión · Drive: ${v.toStringAsFixed(1)}',
                  _fx,
                ),
              ),
            ],
          ),
          _FxCard(
            title: 'Delay (Eco)',
            enabled: _fx.delayOn,
            onToggle: (v) {
              final next = _fx.copyWith(delayOn: v);
              _update(next);
              _recordChange(
                'Delay: ${v ? 'activado' : 'desactivado'}',
                next,
              );
            },
            children: [
              _SliderRow(
                label: 'Tiempo',
                value: _fx.delayTimeMs,
                min: 50,
                max: 1000,
                unit: '${_fx.delayTimeMs.round()} ms',
                onChanged: (v) => _update(_fx.copyWith(delayTimeMs: v)),
                onChangeEnd: (v) => _recordChange(
                  'Delay · Tiempo: ${v.round()} ms',
                  _fx,
                ),
              ),
              _SliderRow(
                label: 'Feedback',
                value: _fx.delayFeedback,
                min: 0,
                max: 0.85,
                unit: '${(_fx.delayFeedback * 100).round()}%',
                onChanged: (v) => _update(_fx.copyWith(delayFeedback: v)),
                onChangeEnd: (v) => _recordChange(
                  'Delay · Feedback: ${(v * 100).round()}%',
                  _fx,
                ),
              ),
              _SliderRow(
                label: 'Mezcla',
                value: _fx.delayMix,
                min: 0,
                max: 1,
                unit: '${(_fx.delayMix * 100).round()}%',
                onChanged: (v) => _update(_fx.copyWith(delayMix: v)),
                onChangeEnd: (v) => _recordChange(
                  'Delay · Mezcla: ${(v * 100).round()}%',
                  _fx,
                ),
              ),
            ],
          ),
          _FxCard(
            title: 'Reverb',
            enabled: _fx.reverbOn,
            onToggle: (v) {
              final next = _fx.copyWith(reverbOn: v);
              _update(next);
              _recordChange(
                'Reverb: ${v ? 'activado' : 'desactivado'}',
                next,
              );
            },
            children: [
              _SliderRow(
                label: 'Sala',
                value: _fx.reverbRoomSize,
                min: 0,
                max: 1,
                unit: '${(_fx.reverbRoomSize * 100).round()}%',
                onChanged: (v) => _update(_fx.copyWith(reverbRoomSize: v)),
                onChangeEnd: (v) => _recordChange(
                  'Reverb · Sala: ${(v * 100).round()}%',
                  _fx,
                ),
              ),
              _SliderRow(
                label: 'Amortiguación',
                value: _fx.reverbDamping,
                min: 0,
                max: 1,
                unit: '${(_fx.reverbDamping * 100).round()}%',
                onChanged: (v) => _update(_fx.copyWith(reverbDamping: v)),
                onChangeEnd: (v) => _recordChange(
                  'Reverb · Amortiguación: ${(v * 100).round()}%',
                  _fx,
                ),
              ),
              _SliderRow(
                label: 'Mezcla',
                value: _fx.reverbMix,
                min: 0,
                max: 1,
                unit: '${(_fx.reverbMix * 100).round()}%',
                onChanged: (v) => _update(_fx.copyWith(reverbMix: v)),
                onChangeEnd: (v) => _recordChange(
                  'Reverb · Mezcla: ${(v * 100).round()}%',
                  _fx,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FilledButton.tonalIcon(
            onPressed: _showSavePresetDialog,
            icon: const Icon(Icons.bookmark_add_outlined),
            label: const Text('Guardar configuración como preset'),
          ),
          if (_savedPresetFeedback != null) ...[
            const SizedBox(height: 6),
            Text(
              _savedPresetFeedback!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildHistoryView(
    BuildContext context,
    ScrollController scrollController,
  ) {
    if (_history.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.history, size: 42, color: Colors.white30),
              SizedBox(height: 10),
              Text(
                'Sin cambios registrados todavía',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Cada ajuste de filtro, preset o interruptor aparecerá aquí para poder volver atrás en un toque.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.white54),
              ),
            ],
          ),
        ),
      );
    }

    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
          child: Row(
            children: [
              Text(
                '${_history.length} cambio${_history.length == 1 ? '' : 's'}',
                style: const TextStyle(fontSize: 12.5, color: Colors.white60),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _clearHistory,
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Limpiar'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
            itemCount: _history.length,
            itemBuilder: (ctx, index) {
              final entry = _history[index];
              final isCurrent = entry.fx == _fx;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: const Color(0xFF111217),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_formatClock(entry.timestamp)} · ${_summarizeActiveFx(entry.fx)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isCurrent)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: primary.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Text(
                            'Actual',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: primary,
                            ),
                          ),
                        )
                      else
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            _update(entry.fx);
                            _recordChange(
                              'Restaurado: ${entry.description}',
                              entry.fx,
                            );
                          },
                          child: const Text(
                            'Restaurar',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SavePresetDialog extends StatefulWidget {
  final String initialName;

  const _SavePresetDialog({required this.initialName});

  @override
  State<_SavePresetDialog> createState() => _SavePresetDialogState();
}

class _SavePresetDialogState extends State<_SavePresetDialog> {
  late final TextEditingController _textCtrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _textCtrl.text.trim();
    final lower = trimmed.toLowerCase();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Escribe un nombre para el preset.');
      return;
    }
    final isReserved = lower == 'personalizado' ||
        kFxPresets.any((p) => p.name.toLowerCase() == lower);
    if (isReserved) {
      setState(
        () => _errorText = 'Elige un nombre distinto a los presets de fábrica.',
      );
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Guardar preset personalizado'),
      content: TextField(
        controller: _textCtrl,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'Nombre del preset',
          hintText: 'Ej. Mi voz principal',
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _TabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _TabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: selected
          ? primary.withValues(alpha: 0.18)
          : const Color(0xFF111217),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? primary : Colors.white12,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? primary : Colors.white60,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? primary : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
      color: const Color(0xFF111217),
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
  final ValueChanged<double>? onChangeEnd;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onChanged,
    this.onChangeEnd,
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
            onChangeEnd: onChangeEnd,
          ),
        ),
      ],
    );
  }
}
