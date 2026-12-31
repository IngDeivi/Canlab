import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/exporter.dart';
import '../models/project.dart';
import '../state/auth_controller.dart';
import '../state/project_controller.dart';
import 'autopitch_sheet.dart';
import 'fx_sheet.dart';
import 'lyrics_panel.dart';
import 'projects_screen.dart';
import 'track_lane.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _hScroll = ScrollController();
  final ScrollController _vScroll = ScrollController();
  final GlobalKey _timelineViewportKey = GlobalKey();
  final Map<int, Offset> _pointers = {};
  double? _pinchStartDist;
  double _pinchStartPps = 60.0;
  double _pinchFocalTimeSec = 0.0;
  int _lastAutoScrollSample = -1;
  bool _showLyricsPanel = false;
  bool _lyricsExpanded = false;

  @override
  void dispose() {
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  String _formatTime(int samples) {
    final double totalSec = samples / kSampleRate;
    final int mins = totalSec ~/ 60;
    final double rem = totalSec - mins * 60;
    final int secs = rem.floor();
    final int tenths = ((rem - secs) * 10).floor();
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return '$mm:$ss.$tenths';
  }

  String _formatDurationShort(int samples) {
    final double sec = samples / kSampleRate;
    return '${sec.toStringAsFixed(1)}s';
  }

  void _showSnack(String msg, {bool isError = false, Duration? duration}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: duration ?? const Duration(seconds: 3),
        backgroundColor: isError ? Colors.red.shade800 : null,
      ),
    );
  }

  void _openTrackFx(ProjectController ctrl, Track track) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FxSheet(
        title: 'FX · ${track.name}',
        initialFx: track.fx,
        initialHistory: track.fxHistory,
        initialCustomPresets: ctrl.customFxPresets,
        onChanged: (fx) => ctrl.updateTrackFx(track.id, fx),
        onRecordHistory: (desc, fx, baseline) => ctrl.recordTrackFxHistory(
          track.id,
          desc,
          fx,
          baselineFx: baseline,
        ),
        onClearHistory: () => ctrl.clearTrackFxHistory(track.id),
        onSaveCustomPreset: ctrl.saveCustomFxPreset,
        onDeleteCustomPreset: ctrl.deleteCustomFxPreset,
      ),
    );
  }

  void _openMasterFx(ProjectController ctrl) {
    final m = ctrl.masterFx;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FxSheet(
        title: 'Master FX',
        initialFx: m.toTrackFx(),
        initialHistory: ctrl.masterFxHistory,
        isMaster: true,
        onChanged: (fx) => ctrl.updateMasterFx(MasterFx.fromTrackFx(fx)),
        onRecordHistory: (desc, fx, baseline) => ctrl.recordMasterFxHistory(
          desc,
          MasterFx.fromTrackFx(fx),
          baselineMaster:
              baseline != null ? MasterFx.fromTrackFx(baseline) : null,
        ),
        onClearHistory: ctrl.clearMasterFxHistory,
      ),
    );
  }

  void _openAutoPitch(ProjectController ctrl, Track track) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AutoPitchSheet(
        trackName: track.name,
        initialSettings: track.autoPitch,
        onChanged: (ap) => ctrl.updateTrackAutoPitch(track.id, ap),
      ),
    );
  }

  void _showRenameDialog(ProjectController ctrl, Track track) {
    final textCtrl = TextEditingController(text: track.name);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renombrar pista'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              ctrl.renameTrack(track.id, textCtrl.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  void _showRenameClipDialog(
    ProjectController ctrl,
    String trackId,
    Clip clip,
  ) {
    final textCtrl = TextEditingController(text: clip.name);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renombrar fragmento'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              ctrl.renameClip(trackId, clip.id, textCtrl.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  void _showUndoSnackBar(String message, VoidCallback onUndo) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
        persist: false,
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: onUndo,
        ),
      ),
    );
  }

  void _deleteClip(ProjectController ctrl, String trackId, String clipId) {
    final removed = ctrl.removeClip(trackId, clipId);
    if (removed == null || !mounted) return;
    _showUndoSnackBar(
      'Fragmento "${removed.name}" eliminado',
      () => ctrl.restoreClip(trackId, removed),
    );
  }

  void _deleteTrack(ProjectController ctrl, String trackId) {
    final removed = ctrl.removeTrack(trackId);
    if (removed == null || !mounted) return;
    final (track, index) = removed;
    _showUndoSnackBar(
      'Pista "${track.name}" eliminada',
      () => ctrl.restoreTrack(track, index),
    );
  }

  void _showClipActionsSheet(
    ProjectController ctrl,
    String trackId,
    Clip clip,
  ) {
    ctrl.selectClip(trackId, clip.id);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  clip.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('Duración: ${_formatDurationShort(clip.length)}'),
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Renombrar fragmento'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showRenameClipDialog(ctrl, trackId, clip);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Colors.redAccent,
                ),
                title: const Text(
                  'Eliminar fragmento',
                  style: TextStyle(color: Colors.redAccent),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _deleteClip(ctrl, trackId, clip.id);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRenameProjectDialog(ProjectController ctrl) async {
    final textCtrl = TextEditingController(text: ctrl.projectName);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nombre del proyecto'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              ctrl.setProjectName(textCtrl.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSaveProjectDialog(
    ProjectController ctrl,
    AuthController auth, {
    bool saveAsNew = false,
  }) async {
    final textCtrl = TextEditingController(
      text: saveAsNew ? '${ctrl.projectName} (copia)' : ctrl.projectName,
    );
    final chosenName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(saveAsNew ? 'Guardar copia como…' : 'Guardar proyecto'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre del proyecto'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (chosenName == null || !mounted) return;
    final err = await ctrl.saveCurrentProject(
      name: chosenName.isEmpty ? ctrl.projectName : chosenName,
      ownerId: auth.user?.uid,
      saveAsNew: saveAsNew,
    );
    if (!mounted) return;
    if (err != null) {
      _showSnack(err, isError: true);
    } else {
      _showSnack('Proyecto "${ctrl.projectName}" guardado localmente.');
    }
  }

  Future<void> _handleSaveProject(
    ProjectController ctrl,
    AuthController auth,
  ) async {
    if (!ctrl.isSavedProject) {
      await _showSaveProjectDialog(ctrl, auth);
      return;
    }
    final err = await ctrl.saveCurrentProject(ownerId: auth.user?.uid);
    if (!mounted) return;
    if (err != null) {
      _showSnack(err, isError: true);
    } else {
      _showSnack('Proyecto guardado.');
    }
  }

  Future<void> _openProjectsScreen() async {
    final msg = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const ProjectsScreen()),
    );
    if (msg != null && mounted) {
      _showSnack(msg);
    }
  }

  Future<void> _confirmNewProject(ProjectController ctrl) async {
    if (ctrl.hasUnsavedChanges) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cambios sin guardar'),
          content: const Text(
            'Tienes cambios sin guardar. ¿Crear un proyecto nuevo y descartarlos?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Crear nuevo'),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    await ctrl.createNewProject();
    if (mounted) _showSnack('Nuevo proyecto listo.');
  }

  void _showMetronomeSheet(ProjectController ctrl) {
    final tapTimes = <DateTime>[];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Consumer<ProjectController>(
        builder: (ctx, c, _) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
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
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.timer_outlined,
                        color: Theme.of(ctx).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Metrónomo y BPM',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Switch(
                        value: c.metronomeEnabled,
                        onChanged: (_) => c.toggleMetronome(),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Cuenta regresiva al grabar (1–2–3–4)',
                      style: TextStyle(fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'Suena 1 compás antes de empezar a grabar',
                      style: TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                    value: c.countInEnabled,
                    onChanged: c.metronomeEnabled
                        ? (v) => c.setCountInEnabled(v)
                        : null,
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: Text(
                      '${c.bpm} BPM',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(56, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => c.setBpm(c.bpm - 5),
                        child: const Text('-5'),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(56, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => c.setBpm(c.bpm - 1),
                        child: const Text('-1'),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(56, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => c.setBpm(c.bpm + 1),
                        child: const Text('+1'),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(56, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => c.setBpm(c.bpm + 5),
                        child: const Text('+5'),
                      ),
                    ],
                  ),
                  Slider(
                    value: c.bpm.toDouble(),
                    min: 40,
                    max: 240,
                    divisions: 200,
                    onChanged: (v) => c.setBpm(v.round()),
                  ),
                  const SizedBox(height: 4),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      final now = DateTime.now();
                      if (tapTimes.isNotEmpty &&
                          now.difference(tapTimes.last).inMilliseconds > 2500) {
                        tapTimes.clear();
                      }
                      tapTimes.add(now);
                      if (tapTimes.length > 6) {
                        tapTimes.removeAt(0);
                      }
                      if (tapTimes.length >= 2) {
                        int totalMs = 0;
                        for (int i = 1; i < tapTimes.length; i++) {
                          totalMs += tapTimes[i]
                              .difference(tapTimes[i - 1])
                              .inMilliseconds;
                        }
                        final avgMs = totalMs / (tapTimes.length - 1);
                        if (avgMs > 0) {
                          c.setBpm((60000.0 / avgMs).round());
                        }
                      }
                    },
                    icon: const Icon(Icons.touch_app_outlined),
                    label: const Text('Tap Tempo (tocar al ritmo)'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'El metrónomo no se incluye en el audio exportado.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: Colors.white54),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showSettingsDialog(ProjectController ctrl) {
    double latency = ctrl.latencyCompMs;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Ajustes'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Compensación de latencia: ${latency.round()} ms'),
              const SizedBox(height: 4),
              const Text(
                'Desplaza hacia atrás las nuevas grabaciones para alinearlas con las otras pistas.',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              Slider(
                value: latency,
                min: 0,
                max: 300,
                divisions: 60,
                onChanged: (v) {
                  setState(() => latency = v);
                  ctrl.setLatencyCompMs(v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }

  void _showExportSheet(ProjectController ctrl) {
    if (!ctrl.hasAudio) {
      _showSnack('Primero graba o importa una pista.', isError: true);
      return;
    }
    ExportFormat format = ExportFormat.wav;
    int mp3Bitrate = 192;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isMp3 = format == ExportFormat.mp3;
          final ext = format.extension;
          final title = isMp3
              ? 'Exportar mezcla (MP3 · $mp3Bitrate kbps)'
              : 'Exportar mezcla (WAV 16-bit)';

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<ExportFormat>(
                    segments: const [
                      ButtonSegment<ExportFormat>(
                        value: ExportFormat.wav,
                        label: Text('WAV'),
                        icon: Icon(Icons.high_quality_outlined),
                      ),
                      ButtonSegment<ExportFormat>(
                        value: ExportFormat.mp3,
                        label: Text('MP3'),
                        icon: Icon(Icons.audio_file_outlined),
                      ),
                    ],
                    selected: {format},
                    onSelectionChanged: (sel) {
                      setSheetState(() => format = sel.first);
                    },
                  ),
                  if (isMp3) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Calidad MP3',
                      style: TextStyle(fontSize: 12.5, color: Colors.white60),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: kMp3Bitrates.map((b) {
                        return ChoiceChip(
                          label: Text('$b kbps'),
                          selected: mp3Bitrate == b,
                          onSelected: (_) {
                            setSheetState(() => mp3Bitrate = b);
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.save_alt),
                    title: const Text('Guardar en el dispositivo'),
                    subtitle: Text('Elegir carpeta y nombre (.$ext)'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final res = await ctrl.exportSave(
                        format: format,
                        mp3BitrateKbps: mp3Bitrate,
                      );
                      if (res == null) return;
                      if (res.startsWith('OK:')) {
                        _showSnack('Mezcla $ext guardada correctamente.');
                      } else {
                        _showSnack(res, isError: true);
                      }
                    },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.share),
                    title: const Text('Compartir'),
                    subtitle: Text('Enviar mezcla.$ext a otra app'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final err = await ctrl.exportShare(
                        format: format,
                        mp3BitrateKbps: mp3Bitrate,
                      );
                      if (err != null) _showSnack(err, isError: true);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showAccountSheet(AuthController auth) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final user = auth.user;
        final photoUrl = user?.photoUrl;
        final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (user != null) ...[
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        backgroundImage:
                            hasPhoto ? NetworkImage(photoUrl) : null,
                        onBackgroundImageError: hasPhoto ? (_, _) {} : null,
                        child: hasPhoto
                            ? null
                            : Text(
                                user.initial,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.black,
                                ),
                              ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (user.email != null && user.email!.isNotEmpty)
                              Text(
                                user.email!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Colors.white60,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      await auth.signOut();
                    },
                    icon: const Icon(Icons.logout, color: Colors.redAccent),
                    label: const Text(
                      'Cerrar sesión',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.redAccent),
                    ),
                  ),
                ] else ...[
                  const Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: Color(0xFF1A1D24),
                        child: Icon(
                          Icons.person_outline,
                          color: Colors.white70,
                        ),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Modo invitado',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Inicia sesión con Google para asociar tu cuenta',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.white60,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      final ok = await auth.signInWithGoogle();
                      if (!mounted) return;
                      if (ok) {
                        _showSnack(
                          'Sesión iniciada como ${auth.user?.displayLabel ?? 'usuario'}.',
                        );
                      } else if (auth.errorMessage != null) {
                        _showSnack(auth.errorMessage!, isError: true);
                      }
                    },
                    icon: const Icon(Icons.login),
                    label: const Text('Iniciar sesión con Google'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      auth.returnToLogin();
                    },
                    child: const Text('Ir a la pantalla de inicio'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Offset _toViewportLocal(Offset globalPos) {
    final ctx = _timelineViewportKey.currentContext;
    if (ctx != null) {
      final box = ctx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        return box.globalToLocal(globalPos);
      }
    }
    return globalPos;
  }

  void _onPointerDown(PointerDownEvent event, ProjectController ctrl) {
    final wasPinching = _pointers.length >= 2;
    _pointers[event.pointer] = event.position;
    if (_pointers.length == 2) {
      final pts = _pointers.values.toList();
      final p1 = _toViewportLocal(pts[0]);
      final p2 = _toViewportLocal(pts[1]);
      _pinchStartDist = (p1 - p2).distance.clamp(1.0, double.infinity);
      _pinchStartPps = ctrl.pixelsPerSecond;
      final focalX = (p1.dx + p2.dx) * 0.5;
      final scrollOff = _hScroll.hasClients ? _hScroll.offset : 0.0;
      _pinchFocalTimeSec =
          (scrollOff + focalX).clamp(0.0, double.infinity) / _pinchStartPps;
      setState(() {});
    } else if (!wasPinching && _pointers.length > 2) {
      setState(() {});
    }
  }

  void _onPointerMove(PointerMoveEvent event, ProjectController ctrl) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.position;
    if (_pointers.length == 2 && _pinchStartDist != null) {
      final pts = _pointers.values.toList();
      final p1 = _toViewportLocal(pts[0]);
      final p2 = _toViewportLocal(pts[1]);
      final currDist = (p1 - p2).distance.clamp(1.0, double.infinity);
      final newPps =
          (_pinchStartPps * (currDist / _pinchStartDist!)).clamp(15.0, 600.0);
      ctrl.setZoom(newPps);

      final focalX = (p1.dx + p2.dx) * 0.5;
      final targetOffset =
          (_pinchFocalTimeSec * newPps - focalX).clamp(0.0, double.infinity);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_hScroll.hasClients) return;
        final maxExtent = _hScroll.position.maxScrollExtent;
        _hScroll.jumpTo(targetOffset.clamp(0.0, maxExtent));
      });
    }
  }

  void _onPointerEnd(PointerEvent event) {
    final hadPinch = _pointers.length >= 2;
    _pointers.remove(event.pointer);
    if (_pointers.length < 2) {
      _pinchStartDist = null;
      if (hadPinch) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<ProjectController>();
    final auth = context.watch<AuthController>();
    final user = auth.user;
    final photoUrl = user?.photoUrl;
    final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;
    final selectedClip = ctrl.selectedClip;
    final selectedClipTrackId = ctrl.selectedClipTrackId;
    final isPinching = _pointers.length >= 2;
    final scrollPhysics = isPinching ? const NeverScrollableScrollPhysics() : null;

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final bool isNarrow = screenWidth < 380;
    final double headerWidth = isNarrow
        ? 128.0
        : (screenWidth >= 600 ? 156.0 : TrackLane.defaultHeaderWidth);

    final totalSec = math.max(
      30.0,
      (ctrl.project.totalSamples / kSampleRate) + 15.0,
    );
    final playheadX = (ctrl.playheadSample / kSampleRate) * ctrl.pixelsPerSecond;
    final bool busy = ctrl.isRendering || ctrl.isSaving || ctrl.isLoadingProject;
    final compactActionConstraints =
        const BoxConstraints(minWidth: 34, minHeight: 34);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 10,
        title: GestureDetector(
          onTap: () => _showRenameProjectDialog(ctrl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Flexible(
                    child: Text(
                      'Canlab',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (busy) ...[
                    const SizedBox(width: 6),
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
              Text(
                '${ctrl.projectName}${ctrl.hasUnsavedChanges ? ' •' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: Colors.white60),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Guardar proyecto',
            padding: EdgeInsets.zero,
            constraints: compactActionConstraints,
            icon: const Icon(Icons.save_outlined, size: 21),
            onPressed: ctrl.isRecording || ctrl.isSaving
                ? null
                : () => _handleSaveProject(ctrl, auth),
          ),
          IconButton(
            tooltip: 'Mis proyectos',
            padding: EdgeInsets.zero,
            constraints: compactActionConstraints,
            icon: const Icon(Icons.folder_outlined, size: 21),
            onPressed: ctrl.isRecording ? null : _openProjectsScreen,
          ),
          IconButton(
            tooltip: 'Importar audio',
            padding: EdgeInsets.zero,
            constraints: compactActionConstraints,
            icon: const Icon(Icons.file_download_outlined, size: 21),
            onPressed: ctrl.isRecording
                ? null
                : () async {
                    final err = await ctrl.importAudio();
                    if (err != null) _showSnack(err, isError: true);
                  },
          ),
          IconButton(
            tooltip: 'Exportar audio',
            padding: EdgeInsets.zero,
            constraints: compactActionConstraints,
            icon: const Icon(Icons.file_upload_outlined, size: 21),
            onPressed: ctrl.isRecording ? null : () => _showExportSheet(ctrl),
          ),
          SizedBox(
            width: 34,
            child: PopupMenuButton<String>(
              tooltip: 'Más opciones',
              padding: EdgeInsets.zero,
              iconSize: 21,
              onSelected: (value) {
                switch (value) {
                  case 'master_fx':
                    _openMasterFx(ctrl);
                    break;
                  case 'lyrics':
                    setState(() => _showLyricsPanel = true);
                    break;
                  case 'save_as':
                    if (!ctrl.isRecording) {
                      _showSaveProjectDialog(ctrl, auth, saveAsNew: true);
                    }
                    break;
                  case 'new_project':
                    if (!ctrl.isRecording) _confirmNewProject(ctrl);
                    break;
                  case 'settings':
                    _showSettingsDialog(ctrl);
                    break;
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'master_fx',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.graphic_eq),
                    title: Text('Master FX'),
                  ),
                ),
                PopupMenuItem(
                  value: 'lyrics',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.lyrics_outlined),
                    title: Text('Letra de la canción'),
                  ),
                ),
                PopupMenuItem(
                  value: 'save_as',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.save_as_outlined),
                    title: Text('Guardar copia como…'),
                  ),
                ),
                PopupMenuItem(
                  value: 'new_project',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.note_add_outlined),
                    title: Text('Nuevo proyecto'),
                  ),
                ),
                PopupMenuItem(
                  value: 'settings',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.settings_outlined),
                    title: Text('Ajustes'),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: user != null ? 'Cuenta (${user.displayLabel})' : 'Cuenta',
            padding: EdgeInsets.zero,
            constraints: compactActionConstraints,
            onPressed: () => _showAccountSheet(auth),
            icon: user != null
                ? CircleAvatar(
                    radius: 12,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    backgroundImage: hasPhoto ? NetworkImage(photoUrl) : null,
                    onBackgroundImageError: hasPhoto ? (_, _) {} : null,
                    child: hasPhoto
                        ? null
                        : Text(
                            user.initial,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                  )
                : const Icon(Icons.account_circle_outlined, size: 22),
          ),
          const SizedBox(width: 2),
        ],
      ),
      body: Column(
        children: [
          // Main split timeline: pinned left headers + horizontally scrollable right lanes.
          // Pinch-to-zoom is attached strictly to the track timeline lanes only.
          Expanded(
            flex: _showLyricsPanel ? (_lyricsExpanded ? 2 : 5) : 1,
            child: Stack(
              children: [
                ctrl.tracks.isEmpty
                    ? Center(
                        child: Text(
                          'Pulsa "+ Pista" o importa un audio para empezar.',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: Colors.white54),
                        ),
                      )
                    : LayoutBuilder(
                    builder: (context, bodyConstraints) {
                      final double bodyHeight = bodyConstraints.maxHeight;
                      final double tracksHeight =
                          ctrl.tracks.length * (TrackLane.laneHeight + 4.0);
                      final double bottomSpacerHeight =
                          math.max(96.0, bodyHeight - 26.0 - tracksHeight);

                      return SingleChildScrollView(
                        controller: _vScroll,
                        physics: scrollPhysics,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Sticky left track headers column; swiping horizontally
                            // outside sliders forwards scroll to the timeline.
                            GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onHorizontalDragUpdate: (details) {
                                if (!_hScroll.hasClients ||
                                    _pointers.length >= 2) {
                                  return;
                                }
                                final double next =
                                    (_hScroll.offset - details.delta.dx).clamp(
                                  0.0,
                                  _hScroll.position.maxScrollExtent,
                                );
                                _hScroll.jumpTo(next);
                              },
                              child: SizedBox(
                                width: headerWidth,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: bodyHeight,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: headerWidth,
                                        height: 26,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        alignment: Alignment.centerLeft,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFF09090C),
                                          border: Border(
                                            right: BorderSide(
                                                color: Colors.white12),
                                            bottom: BorderSide(
                                                color: Colors.white12),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Text(
                                              'PISTAS',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: 0.6,
                                                color: Colors.white54,
                                              ),
                                            ),
                                            const Spacer(),
                                            GestureDetector(
                                              onTap: () => ctrl.setZoom(
                                                ctrl.pixelsPerSecond / 1.35,
                                              ),
                                              child: const Icon(
                                                Icons.zoom_out,
                                                size: 16,
                                                color: Colors.white54,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            GestureDetector(
                                              onTap: () => ctrl.setZoom(
                                                ctrl.pixelsPerSecond * 1.35,
                                              ),
                                              child: const Icon(
                                                Icons.zoom_in,
                                                size: 16,
                                                color: Colors.white54,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      for (final track in ctrl.tracks)
                                        TrackHeader(
                                          track: track,
                                          selected:
                                              track.id == ctrl.selectedTrackId,
                                          width: headerWidth,
                                          onSelect: () =>
                                              ctrl.selectTrack(track.id),
                                          onToggleMute: () =>
                                              ctrl.toggleMute(track.id),
                                          onToggleSolo: () =>
                                              ctrl.toggleSolo(track.id),
                                          onVolumeChanged: (v) =>
                                              ctrl.setTrackVolume(track.id, v),
                                          onPanChanged: (p) =>
                                              ctrl.setTrackPan(track.id, p),
                                          onOpenFx: () =>
                                              _openTrackFx(ctrl, track),
                                          onOpenAutoPitch: () =>
                                              _openAutoPitch(ctrl, track),
                                          onRename: () =>
                                              _showRenameDialog(ctrl, track),
                                          onDelete: () =>
                                              _deleteTrack(ctrl, track.id),
                                        ),
                                      SizedBox(height: bottomSpacerHeight),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Right horizontally scrollable timeline viewport (no visible scrollbar)
                            Expanded(
                              child: LayoutBuilder(
                                key: _timelineViewportKey,
                                builder: (context, constraints) {
                                  final double viewportWidth =
                                      constraints.maxWidth;
                                  final double timelineWidth = math.max(
                                    viewportWidth,
                                    totalSec * ctrl.pixelsPerSecond,
                                  );

                                  // Follow playhead automatically while playing or recording
                                  if ((ctrl.isPlaying || ctrl.isRecording) &&
                                      !isPinching &&
                                      ctrl.playheadSample !=
                                          _lastAutoScrollSample &&
                                      _hScroll.hasClients) {
                                    final double curOffset = _hScroll.offset;
                                    if (playheadX >
                                            curOffset + viewportWidth - 36 ||
                                        playheadX < curOffset) {
                                      _lastAutoScrollSample =
                                          ctrl.playheadSample;
                                      final double target =
                                          (playheadX - viewportWidth * 0.25)
                                              .clamp(0.0, double.infinity);
                                      WidgetsBinding.instance
                                          .addPostFrameCallback(
                                        (_) {
                                          if (!mounted || !_hScroll.hasClients) {
                                            return;
                                          }
                                          _hScroll.jumpTo(target.clamp(
                                            0.0,
                                            _hScroll.position.maxScrollExtent,
                                          ));
                                        },
                                      );
                                    }
                                  }

                                  return SingleChildScrollView(
                                    controller: _hScroll,
                                    scrollDirection: Axis.horizontal,
                                    physics: scrollPhysics,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: bodyHeight,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          // Ruler strip (outside pinch-to-zoom listener)
                                          GestureDetector(
                                            onTapUp: (details) {
                                              final double sec =
                                                  (details.localPosition.dx /
                                                          ctrl.pixelsPerSecond)
                                                      .clamp(0.0, 36000.0);
                                              ctrl.seek(
                                                  (sec * kSampleRate).round());
                                            },
                                            child: Container(
                                              width: timelineWidth,
                                              height: 26,
                                              decoration: const BoxDecoration(
                                                color: Color(0xFF09090C),
                                                border: Border(
                                                  bottom: BorderSide(
                                                    color: Colors.white12,
                                                  ),
                                                ),
                                              ),
                                              child: Stack(
                                                children: [
                                                  CustomPaint(
                                                    size:
                                                        Size(timelineWidth, 26),
                                                    painter: _RulerPainter(
                                                      pixelsPerSecond:
                                                          ctrl.pixelsPerSecond,
                                                      bpm: ctrl.bpm,
                                                      showBeatGrid:
                                                          ctrl.metronomeEnabled,
                                                    ),
                                                  ),
                                                  Positioned(
                                                    left: playheadX - 4,
                                                    top: 16,
                                                    child: const Icon(
                                                      Icons.arrow_drop_down,
                                                      size: 16,
                                                      color: Colors.redAccent,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          // Track lanes ONLY: pinch-to-zoom listener scoped here
                                          Listener(
                                            behavior:
                                                HitTestBehavior.translucent,
                                            onPointerDown: (e) =>
                                                _onPointerDown(e, ctrl),
                                            onPointerMove: (e) =>
                                                _onPointerMove(e, ctrl),
                                            onPointerUp: _onPointerEnd,
                                            onPointerCancel: _onPointerEnd,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                for (final track in ctrl.tracks)
                                                  TrackTimelineLane(
                                                    track: track,
                                                    selected: track.id ==
                                                        ctrl.selectedTrackId,
                                                    selectedClipId: track.id ==
                                                            selectedClipTrackId
                                                        ? ctrl.selectedClipId
                                                        : null,
                                                    pixelsPerSecond:
                                                        ctrl.pixelsPerSecond,
                                                    timelineWidth:
                                                        timelineWidth,
                                                    playheadSample:
                                                        ctrl.playheadSample,
                                                    bpm: ctrl.bpm,
                                                    showBeatGrid:
                                                        ctrl.metronomeEnabled,
                                                    onSelect: () => ctrl
                                                        .selectTrack(track.id),
                                                    onSelectClip: (clipId) =>
                                                        ctrl.selectClip(
                                                            track.id, clipId),
                                                    onClipLongPress: (clipId) {
                                                      for (final c
                                                          in track.clips) {
                                                        if (c.id == clipId) {
                                                          _showClipActionsSheet(
                                                              ctrl,
                                                              track.id,
                                                              c);
                                                          break;
                                                        }
                                                      }
                                                    },
                                                    onClearClipSelection:
                                                        ctrl.clearClipSelection,
                                                    onMoveClip:
                                                        (clipId, start) =>
                                                            ctrl.moveClip(
                                                                track.id,
                                                                clipId,
                                                                start),
                                                    onSeek: (sample) =>
                                                        ctrl.seek(sample),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          // Full-height empty area below tracks:
                                          // scrollable horizontally, outside pinch-to-zoom listener.
                                          SizedBox(
                                            width: timelineWidth,
                                            height: bottomSpacerHeight,
                                            child: const ColoredBox(
                                              color: Colors.transparent,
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
                        ),
                      );
                    },
                  ),
                if (ctrl.isCountingIn)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.45),
                        alignment: Alignment.center,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 36,
                            vertical: 22,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF111217),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${ctrl.countInBeat}',
                                style: TextStyle(
                                  fontSize: 56,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context).colorScheme.primary,
                                  height: 1.0,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Preparado…',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Docked lyrics panel (visible while playing or recording)
          if (_showLyricsPanel)
            Expanded(
              flex: _lyricsExpanded ? 5 : 4,
              child: LyricsPanel(
                lyrics: ctrl.lyrics,
                currentTimeSec: ctrl.playheadSample / kSampleRate,
                expanded: _lyricsExpanded,
                onChanged: ctrl.setLyrics,
                onImport: () async {
                  final err = await ctrl.importLyrics();
                  if (!mounted) return;
                  if (err != null) {
                    _showSnack(err, isError: true);
                  } else if (ctrl.hasLyrics) {
                    _showSnack('Letra importada.');
                  }
                },
                onClear: ctrl.clearLyrics,
                onSeekSec: (sec) => ctrl.seek((sec * kSampleRate).round()),
                onToggleExpand: () =>
                    setState(() => _lyricsExpanded = !_lyricsExpanded),
                onClose: () => setState(() => _showLyricsPanel = false),
              ),
            ),
          // Contextual bar for selected clip
          if (selectedClip != null &&
              selectedClipTrackId != null &&
              !ctrl.isRecording)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              decoration: const BoxDecoration(
                color: Color(0xFF0E0F13),
                border: Border(top: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.graphic_eq,
                      size: 16, color: Colors.white70),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${selectedClip.name} · ${_formatDurationShort(selectedClip.length)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Renombrar fragmento',
                    icon: const Icon(Icons.edit_outlined, size: 19),
                    onPressed: () => _showRenameClipDialog(
                      ctrl,
                      selectedClipTrackId,
                      selectedClip,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _deleteClip(
                      ctrl,
                      selectedClipTrackId,
                      selectedClip.id,
                    ),
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: Colors.redAccent,
                    ),
                    label: const Text(
                      'Eliminar',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close, size: 18, color: Colors.white54),
                    onPressed: ctrl.clearClipSelection,
                  ),
                ],
              ),
            ),
          // Input level meter while recording
          if (ctrl.isRecording)
            Container(
              height: 6,
              color: const Color(0xFF08080B),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: ctrl.inputLevel.clamp(0.02, 1.0),
                child: Container(
                  color: ctrl.inputLevel > 0.85
                      ? Colors.redAccent
                      : Colors.greenAccent,
                ),
              ),
            ),
          // Transport bar
          Container(
            padding: EdgeInsets.fromLTRB(
              isNarrow ? 8 : 16,
              10,
              isNarrow ? 8 : 16,
              14,
            ),
            decoration: const BoxDecoration(
              color: Color(0xFF08080B),
              border: Border(top: BorderSide(color: Colors.white12)),
            ),
            child: SafeArea(
              top: false,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: math.max(
                      0.0,
                      screenWidth - (isNarrow ? 16 : 32),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Time display
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: isNarrow ? 6 : 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF13151B),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _formatTime(ctrl.playheadSample),
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: isNarrow ? 12 : 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          SizedBox(width: isNarrow ? 4 : 8),
                          // Metronome toggle + BPM sheet trigger
                          Container(
                            decoration: BoxDecoration(
                              color: ctrl.metronomeEnabled
                                  ? Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.18)
                                  : const Color(0xFF13151B),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: ctrl.metronomeEnabled
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.white12,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  borderRadius: const BorderRadius.horizontal(
                                    left: Radius.circular(8),
                                  ),
                                  onTap: () => ctrl.toggleMetronome(),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isNarrow ? 5 : 7,
                                      vertical: 6,
                                    ),
                                    child: Icon(
                                      Icons.timer_outlined,
                                      size: isNarrow ? 16 : 18,
                                      color: ctrl.metronomeEnabled
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : Colors.white60,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  borderRadius: const BorderRadius.horizontal(
                                    right: Radius.circular(8),
                                  ),
                                  onTap: () => _showMetronomeSheet(ctrl),
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      0,
                                      6,
                                      isNarrow ? 6 : 9,
                                      6,
                                    ),
                                    child: Text(
                                      '${ctrl.bpm}',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: isNarrow ? 11.5 : 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: ctrl.metronomeEnabled
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: isNarrow ? 2 : 4),
                          IconButton(
                            tooltip: 'Letra de la canción',
                            padding: EdgeInsets.zero,
                            style: isNarrow
                                ? IconButton.styleFrom(
                                    minimumSize: const Size(34, 34),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  )
                                : null,
                            onPressed: () => setState(
                              () => _showLyricsPanel = !_showLyricsPanel,
                            ),
                            icon: Icon(
                              Icons.lyrics_outlined,
                              size: isNarrow ? 20 : 22,
                              color: (_showLyricsPanel || ctrl.hasLyrics)
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white60,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Live mic monitor toggle
                          IconButton(
                            tooltip: 'Monitoreo de voz (usa auriculares)',
                            padding: EdgeInsets.zero,
                            style: isNarrow
                                ? IconButton.styleFrom(
                                    minimumSize: const Size(34, 34),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  )
                                : null,
                            onPressed: () async {
                              await ctrl.toggleMonitor();
                              if (ctrl.monitorEnabled && mounted) {
                                _showSnack(
                                  'Monitoreo activado (usa auriculares para evitar eco)',
                                  duration: const Duration(seconds: 2),
                                );
                              }
                            },
                            icon: Icon(
                              ctrl.monitorEnabled
                                  ? Icons.headphones
                                  : Icons.headset_off_outlined,
                              size: isNarrow ? 21 : 24,
                              color: ctrl.monitorEnabled
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white60,
                            ),
                          ),
                          SizedBox(width: isNarrow ? 2 : 4),
                          // Rewind
                          IconButton(
                            iconSize: isNarrow ? 24 : 30,
                            padding: EdgeInsets.zero,
                            style: isNarrow
                                ? IconButton.styleFrom(
                                    minimumSize: const Size(34, 34),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  )
                                : null,
                            tooltip: 'Ir al inicio',
                            icon: const Icon(Icons.skip_previous),
                            onPressed: ctrl.isRecording || ctrl.isCountingIn
                                ? null
                                : () => ctrl.rewind(),
                          ),
                          SizedBox(width: isNarrow ? 4 : 8),
                          // Play / Pause
                          IconButton.filled(
                            iconSize: isNarrow ? 26 : 32,
                            tooltip: ctrl.isPlaying ? 'Pausar' : 'Reproducir',
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  Theme.of(context).colorScheme.primary,
                              foregroundColor: Colors.black,
                              minimumSize: isNarrow
                                  ? const Size(40, 40)
                                  : const Size(48, 48),
                              tapTargetSize: isNarrow
                                  ? MaterialTapTargetSize.shrinkWrap
                                  : null,
                            ),
                            icon: Icon(
                              ctrl.isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                            onPressed: ctrl.isRecording || ctrl.isCountingIn
                                ? null
                                : () => ctrl.togglePlayPause(),
                          ),
                          SizedBox(width: isNarrow ? 6 : 12),
                          // Record
                          IconButton.filled(
                            iconSize: isNarrow ? 24 : 30,
                            tooltip: ctrl.isCountingIn
                                ? 'Cancelar cuenta regresiva'
                                : (ctrl.isRecording
                                    ? 'Detener grabación'
                                    : 'Grabar'),
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  ctrl.isRecording || ctrl.isCountingIn
                                      ? Colors.redAccent
                                      : Colors.red.shade900,
                              foregroundColor: Colors.white,
                              minimumSize: isNarrow
                                  ? const Size(40, 40)
                                  : const Size(48, 48),
                              tapTargetSize: isNarrow
                                  ? MaterialTapTargetSize.shrinkWrap
                                  : null,
                            ),
                            icon: Icon(
                              ctrl.isRecording || ctrl.isCountingIn
                                  ? Icons.stop
                                  : Icons.fiber_manual_record,
                            ),
                            onPressed: () async {
                              final err = await ctrl.toggleRecord();
                              if (err != null) _showSnack(err, isError: true);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(
          bottom: selectedClip != null && !ctrl.isRecording ? 124 : 74,
        ),
        child: FloatingActionButton.extended(
          onPressed: ctrl.isRecording ? null : () => ctrl.addTrack(),
          icon: const Icon(Icons.add),
          label: const Text('Pista'),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double pixelsPerSecond;
  final int bpm;
  final bool showBeatGrid;

  _RulerPainter({
    required this.pixelsPerSecond,
    this.bpm = 120,
    this.showBeatGrid = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final tickPaint = Paint()
      ..color = Colors.white30
      ..strokeWidth = 1.0;
    final subTickPaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1.0;

    final Rect bounds = canvas.getLocalClipBounds();

    if (showBeatGrid) {
      final int safeBpm = bpm.clamp(40, 240);
      final double beatPx = (60.0 / safeBpm) * pixelsPerSecond;
      final double barPx = beatPx * 4.0;
      final int barLabelStep = barPx < 28 ? 4 : (barPx < 48 ? 2 : 1);
      final bool drawBeatTicks = beatPx >= 18;

      final int startBeat = math.max(0, (bounds.left / beatPx).floor() - 1);
      final int endBeat = math.min(
        (size.width / beatPx).ceil(),
        (bounds.right / beatPx).ceil() + 1,
      );

      for (int b = startBeat; b <= endBeat; b++) {
        final bool isBar = b % 4 == 0;
        if (!isBar && !drawBeatTicks) continue;
        final double x = b * beatPx;
        canvas.drawLine(
          Offset(x, isBar ? size.height - 12 : size.height - 5),
          Offset(x, size.height),
          isBar ? tickPaint : subTickPaint,
        );
        if (isBar) {
          final int barNum = (b ~/ 4) + 1;
          if ((barNum - 1) % barLabelStep == 0) {
            final tp = TextPainter(
              text: TextSpan(
                text: '$barNum',
                style: const TextStyle(fontSize: 9, color: Colors.white60),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(canvas, Offset(x + 3, 2));
          }
        }
      }
      return;
    }

    final int startSec =
        math.max(0, (bounds.left / pixelsPerSecond).floor() - 1);
    final int endSec = math.min(
      (size.width / pixelsPerSecond).ceil(),
      (bounds.right / pixelsPerSecond).ceil() + 1,
    );

    final int labelStep =
        pixelsPerSecond < 35 ? 5 : (pixelsPerSecond < 60 ? 2 : 1);
    final int subDivs = pixelsPerSecond >= 160
        ? 4
        : (pixelsPerSecond >= 100 ? 2 : 1);
    final bool labelHalfSec = pixelsPerSecond >= 160;

    for (int s = startSec; s <= endSec; s++) {
      final double x = s * pixelsPerSecond;
      final bool major = s % labelStep == 0;
      canvas.drawLine(
        Offset(x, major ? size.height - 12 : size.height - 6),
        Offset(x, size.height),
        major ? tickPaint : subTickPaint,
      );
      if (major) {
        final mins = s ~/ 60;
        final secs = s % 60;
        final label = mins > 0
            ? '$mins:${secs.toString().padLeft(2, '0')}'
            : '${secs}s';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(fontSize: 9, color: Colors.white54),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
      }

      if (subDivs > 1 && s < endSec) {
        for (int k = 1; k < subDivs; k++) {
          final double frac = k / subDivs;
          final double sx = (s + frac) * pixelsPerSecond;
          final bool isHalf = (frac - 0.5).abs() < 1e-6;
          canvas.drawLine(
            Offset(sx, isHalf ? size.height - 8 : size.height - 5),
            Offset(sx, size.height),
            subTickPaint,
          );
          if (labelHalfSec && isHalf) {
            final mins = s ~/ 60;
            final secs = s % 60;
            final label = mins > 0
                ? '$mins:${secs.toString().padLeft(2, '0')}.5'
                : '$secs.5s';
            final tp = TextPainter(
              text: TextSpan(
                text: label,
                style: const TextStyle(fontSize: 8, color: Colors.white38),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(canvas, Offset(sx + 2, 3));
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter oldDelegate) =>
      oldDelegate.pixelsPerSecond != pixelsPerSecond ||
      oldDelegate.bpm != bpm ||
      oldDelegate.showBeatGrid != showBeatGrid;
}
