import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/project.dart';
import '../state/auth_controller.dart';
import '../state/project_controller.dart';
import 'autopitch_sheet.dart';
import 'fx_sheet.dart';
import 'track_lane.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ScrollController _hScroll = ScrollController();

  @override
  void dispose() {
    _hScroll.dispose();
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

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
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
        onChanged: (fx) => ctrl.updateTrackFx(track.id, fx),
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
        isMaster: true,
        onChanged: (fx) => ctrl.updateMasterFx(
          MasterFx(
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
          ),
        ),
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
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  'Exportar mezcla (WAV 16-bit)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.save_alt),
                title: const Text('Guardar en el dispositivo'),
                subtitle: const Text('Elegir carpeta y nombre (.wav)'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final res = await ctrl.exportSave();
                  if (res == null) return;
                  if (res.startsWith('OK:')) {
                    _showSnack('Mezcla guardada correctamente.');
                  } else {
                    _showSnack(res, isError: true);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.share),
                title: const Text('Compartir'),
                subtitle: const Text('Enviar mezcla.wav a otra app'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final err = await ctrl.exportShare();
                  if (err != null) _showSnack(err, isError: true);
                },
              ),
            ],
          ),
        ),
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
                        onBackgroundImageError: hasPhoto ? (_, __) {} : null,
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
                        backgroundColor: Color(0xFF2B313D),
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

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<ProjectController>();
    final auth = context.watch<AuthController>();
    final user = auth.user;
    final photoUrl = user?.photoUrl;
    final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;
    final totalSec = math.max(
      30.0,
      (ctrl.project.totalSamples / kSampleRate) + 10.0,
    );
    final timelineWidth = totalSec * ctrl.pixelsPerSecond;
    final playheadX = (ctrl.playheadSample / kSampleRate) * ctrl.pixelsPerSecond;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Pocket Studio'),
            if (ctrl.isRendering) ...[
              const SizedBox(width: 10),
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 6),
              const Text(
                'Procesando…',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Master FX',
            icon: const Icon(Icons.graphic_eq),
            onPressed: () => _openMasterFx(ctrl),
          ),
          IconButton(
            tooltip: 'Importar audio',
            icon: const Icon(Icons.file_upload_outlined),
            onPressed: ctrl.isRecording
                ? null
                : () async {
                    final err = await ctrl.importAudio();
                    if (err != null) _showSnack(err, isError: true);
                  },
          ),
          IconButton(
            tooltip: 'Exportar WAV',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: ctrl.isRecording ? null : () => _showExportSheet(ctrl),
          ),
          IconButton(
            tooltip: 'Ajustes',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _showSettingsDialog(ctrl),
          ),
          IconButton(
            tooltip: user != null ? 'Cuenta (${user.displayLabel})' : 'Cuenta',
            onPressed: () => _showAccountSheet(auth),
            icon: user != null
                ? CircleAvatar(
                    radius: 13,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    backgroundImage: hasPhoto ? NetworkImage(photoUrl) : null,
                    onBackgroundImageError: hasPhoto ? (_, __) {} : null,
                    child: hasPhoto
                        ? null
                        : Text(
                            user.initial,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.black,
                            ),
                          ),
                  )
                : const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          // Main timeline area
          Expanded(
            child: ctrl.tracks.isEmpty
                ? Center(
                    child: Text(
                      'Pulsa "+ Pista" o importa un audio para empezar.',
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: Colors.white54),
                    ),
                  )
                : SingleChildScrollView(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Scrollable synchronized track area (header + timeline inside single horizontal scroll)
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _hScroll,
                            scrollDirection: Axis.horizontal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Ruler row
                                Row(
                                  children: [
                                    Container(
                                      width: TrackLane.headerWidth,
                                      height: 26,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      alignment: Alignment.centerLeft,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF15181E),
                                        border: Border(
                                          right: BorderSide(color: Colors.white12),
                                          bottom: BorderSide(color: Colors.white12),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Text(
                                            'PISTAS',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.8,
                                              color: Colors.white54,
                                            ),
                                          ),
                                          const Spacer(),
                                          GestureDetector(
                                            onTap: () => ctrl.setZoom(ctrl.pixelsPerSecond - 20),
                                            child: const Icon(Icons.zoom_out, size: 16, color: Colors.white54),
                                          ),
                                          const SizedBox(width: 4),
                                          GestureDetector(
                                            onTap: () => ctrl.setZoom(ctrl.pixelsPerSecond + 20),
                                            child: const Icon(Icons.zoom_in, size: 16, color: Colors.white54),
                                          ),
                                        ],
                                      ),
                                    ),
                                    GestureDetector(
                                      onTapUp: (details) {
                                        final double sec =
                                            (details.localPosition.dx / ctrl.pixelsPerSecond)
                                                .clamp(0.0, 36000.0);
                                        ctrl.seek((sec * kSampleRate).round());
                                      },
                                      child: Container(
                                        width: timelineWidth,
                                        height: 26,
                                        color: const Color(0xFF15181E),
                                        child: Stack(
                                          children: [
                                            CustomPaint(
                                              size: Size(timelineWidth, 26),
                                              painter: _RulerPainter(
                                                pixelsPerSecond: ctrl.pixelsPerSecond,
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
                                  ],
                                ),
                                // Track lanes
                                for (final track in ctrl.tracks)
                                  TrackLane(
                                    track: track,
                                    selected: track.id == ctrl.selectedTrackId,
                                    pixelsPerSecond: ctrl.pixelsPerSecond,
                                    timelineWidth: timelineWidth,
                                    playheadSample: ctrl.playheadSample,
                                    onSelect: () => ctrl.selectTrack(track.id),
                                    onToggleMute: () => ctrl.toggleMute(track.id),
                                    onToggleSolo: () => ctrl.toggleSolo(track.id),
                                    onVolumeChanged: (v) => ctrl.setTrackVolume(track.id, v),
                                    onPanChanged: (p) => ctrl.setTrackPan(track.id, p),
                                    onOpenFx: () => _openTrackFx(ctrl, track),
                                    onOpenAutoPitch: () => _openAutoPitch(ctrl, track),
                                    onDelete: () => ctrl.removeTrack(track.id),
                                    onRename: () => _showRenameDialog(ctrl, track),
                                    onMoveClip: (clipId, start) =>
                                        ctrl.moveClip(track.id, clipId, start),
                                    onSeek: (sample) => ctrl.seek(sample),
                                  ),
                                const SizedBox(height: 80),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          // Input level meter while recording
          if (ctrl.isRecording)
            Container(
              height: 6,
              color: const Color(0xFF14171D),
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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: const BoxDecoration(
              color: Color(0xFF14171D),
              border: Border(top: BorderSide(color: Colors.white12)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  // Time display
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E232B),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _formatTime(ctrl.playheadSample),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  // Rewind
                  IconButton(
                    iconSize: 30,
                    tooltip: 'Ir al inicio',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: ctrl.isRecording ? null : () => ctrl.rewind(),
                  ),
                  const SizedBox(width: 8),
                  // Play / Pause
                  IconButton.filled(
                    iconSize: 32,
                    tooltip: ctrl.isPlaying ? 'Pausar' : 'Reproducir',
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Colors.black,
                    ),
                    icon: Icon(ctrl.isPlaying ? Icons.pause : Icons.play_arrow),
                    onPressed: ctrl.isRecording ? null : () => ctrl.togglePlayPause(),
                  ),
                  const SizedBox(width: 12),
                  // Record
                  IconButton.filled(
                    iconSize: 30,
                    tooltip: ctrl.isRecording ? 'Detener grabación' : 'Grabar',
                    style: IconButton.styleFrom(
                      backgroundColor: ctrl.isRecording
                          ? Colors.redAccent
                          : Colors.red.shade900,
                      foregroundColor: Colors.white,
                    ),
                    icon: Icon(ctrl.isRecording ? Icons.stop : Icons.fiber_manual_record),
                    onPressed: () async {
                      final err = await ctrl.toggleRecord();
                      if (err != null) _showSnack(err, isError: true);
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 74),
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

  _RulerPainter({required this.pixelsPerSecond});

  @override
  void paint(Canvas canvas, Size size) {
    final tickPaint = Paint()
      ..color = Colors.white30
      ..strokeWidth = 1.0;
    final subTickPaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1.0;

    final int totalSecs = (size.width / pixelsPerSecond).ceil();
    final int labelStep = pixelsPerSecond < 35 ? 5 : (pixelsPerSecond < 60 ? 2 : 1);

    for (int s = 0; s <= totalSecs; s++) {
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
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter oldDelegate) =>
      oldDelegate.pixelsPerSecond != pixelsPerSecond;
}
