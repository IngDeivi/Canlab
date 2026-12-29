import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/project.dart';

class TrackLane extends StatelessWidget {
  final Track track;
  final bool selected;
  final String? selectedClipId;
  final double pixelsPerSecond;
  final double timelineWidth;
  final int playheadSample;
  final VoidCallback onSelect;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleSolo;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<double> onPanChanged;
  final VoidCallback onOpenFx;
  final VoidCallback onOpenAutoPitch;
  final VoidCallback onDelete;
  final VoidCallback onRename;
  final ValueChanged<String> onSelectClip;
  final ValueChanged<String> onClipLongPress;
  final VoidCallback onClearClipSelection;
  final void Function(String clipId, int newStartSample) onMoveClip;
  final ValueChanged<int> onSeek;

  static const double headerWidth = 148.0;
  static const double laneHeight = 112.0;

  const TrackLane({
    super.key,
    required this.track,
    required this.selected,
    required this.selectedClipId,
    required this.pixelsPerSecond,
    required this.timelineWidth,
    required this.playheadSample,
    required this.onSelect,
    required this.onToggleMute,
    required this.onToggleSolo,
    required this.onVolumeChanged,
    required this.onPanChanged,
    required this.onOpenFx,
    required this.onOpenAutoPitch,
    required this.onDelete,
    required this.onRename,
    required this.onSelectClip,
    required this.onClipLongPress,
    required this.onClearClipSelection,
    required this.onMoveClip,
    required this.onSeek,
  });

  @override
  Widget build(BuildContext context) {
    final trackColor = Color(track.colorValue);
    final playheadX = (playheadSample / kSampleRate) * pixelsPerSecond;

    return Container(
      height: laneHeight,
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF232833) : const Color(0xFF191D24),
        border: Border(
          left: BorderSide(
            color: selected ? trackColor : Colors.transparent,
            width: 3,
          ),
          bottom: const BorderSide(color: Colors.white10),
        ),
      ),
      child: Row(
        children: [
          // Track header
          GestureDetector(
            onTap: onSelect,
            child: Container(
              width: headerWidth,
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 4),
              decoration: const BoxDecoration(
                color: Color(0xFF1D222B),
                border: Border(right: BorderSide(color: Colors.white12)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: trackColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: GestureDetector(
                          onDoubleTap: onRename,
                          child: Text(
                            track.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          iconSize: 15,
                          tooltip: 'Eliminar pista',
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.white54),
                          onPressed: onDelete,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      _SmallToggle(
                        label: 'M',
                        active: track.mute,
                        activeColor: Colors.amber.shade700,
                        onTap: onToggleMute,
                      ),
                      const SizedBox(width: 4),
                      _SmallToggle(
                        label: 'S',
                        active: track.solo,
                        activeColor: Colors.cyan.shade600,
                        onTap: onToggleSolo,
                      ),
                      const SizedBox(width: 4),
                      _SmallToggle(
                        label: 'FX',
                        active: track.fx.hasAnyActive,
                        activeColor: Colors.deepPurpleAccent,
                        onTap: onOpenFx,
                      ),
                      const SizedBox(width: 4),
                      _SmallToggle(
                        label: 'AP',
                        active: track.autoPitch.on,
                        activeColor: Colors.tealAccent.shade700,
                        onTap: onOpenAutoPitch,
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.volume_up,
                          size: 13, color: Colors.white54),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5),
                            overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 10),
                          ),
                          child: Slider(
                            value: track.volume.clamp(0.0, 1.5),
                            min: 0.0,
                            max: 1.5,
                            onChanged: onVolumeChanged,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Text('L',
                          style:
                              TextStyle(fontSize: 9, color: Colors.white38)),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2,
                            activeTrackColor: Colors.white38,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white70,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 4.5),
                            overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 9),
                          ),
                          child: Slider(
                            value: track.pan.clamp(-1.0, 1.0),
                            min: -1.0,
                            max: 1.0,
                            onChanged: onPanChanged,
                          ),
                        ),
                      ),
                      const Text('R',
                          style:
                              TextStyle(fontSize: 9, color: Colors.white38)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Clip lane (aligned inside parent horizontal scroll)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              onClearClipSelection();
              onSelect();
              final double sec = (details.localPosition.dx / pixelsPerSecond)
                  .clamp(0.0, 36000.0);
              onSeek((sec * kSampleRate).round());
            },
            child: SizedBox(
              width: timelineWidth,
              height: laneHeight,
              child: Stack(
                children: [
                  // Subtle vertical time markers
                  CustomPaint(
                    size: Size(timelineWidth, laneHeight),
                    painter: _GridPainter(pixelsPerSecond: pixelsPerSecond),
                  ),
                  // Clips
                  for (final clip in track.clips)
                    _ClipWidget(
                      clip: clip,
                      color: trackColor,
                      selected: clip.id == selectedClipId,
                      pixelsPerSecond: pixelsPerSecond,
                      laneHeight: laneHeight,
                      onTap: () => onSelectClip(clip.id),
                      onLongPress: () => onClipLongPress(clip.id),
                      onMove: (newStart) => onMoveClip(clip.id, newStart),
                    ),
                  // Playhead line
                  Positioned(
                    left: playheadX,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        width: 1.5,
                        color: Colors.redAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallToggle extends StatelessWidget {
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  const _SmallToggle({
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? activeColor : const Color(0xFF2B313D),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: active ? activeColor : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _ClipWidget extends StatefulWidget {
  final Clip clip;
  final Color color;
  final bool selected;
  final double pixelsPerSecond;
  final double laneHeight;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueChanged<int> onMove;

  const _ClipWidget({
    required this.clip,
    required this.color,
    required this.selected,
    required this.pixelsPerSecond,
    required this.laneHeight,
    required this.onTap,
    required this.onLongPress,
    required this.onMove,
  });

  @override
  State<_ClipWidget> createState() => _ClipWidgetState();
}

class _ClipWidgetState extends State<_ClipWidget> {
  double _dragDeltaPx = 0.0;

  @override
  Widget build(BuildContext context) {
    final double baseLeft =
        (widget.clip.startSample / kSampleRate) * widget.pixelsPerSecond;
    final double width =
        (widget.clip.length / kSampleRate) * widget.pixelsPerSecond;
    final double left = (baseLeft + _dragDeltaPx).clamp(0.0, double.infinity);

    return Positioned(
      left: left,
      top: 8,
      width: width < 8 ? 8 : width,
      height: widget.laneHeight - 16,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onHorizontalDragUpdate: (details) {
          setState(() {
            _dragDeltaPx += details.delta.dx;
          });
        },
        onHorizontalDragEnd: (_) {
          final double newLeft =
              (baseLeft + _dragDeltaPx).clamp(0.0, double.infinity);
          final int newStart =
              ((newLeft / widget.pixelsPerSecond) * kSampleRate).round();
          setState(() => _dragDeltaPx = 0.0);
          widget.onMove(newStart);
        },
        onHorizontalDragCancel: () => setState(() => _dragDeltaPx = 0.0),
        child: Container(
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: widget.selected ? 0.36 : 0.24),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: widget.selected ? Colors.white : widget.color,
              width: widget.selected ? 2.0 : 1.2,
            ),
          ),
          clipBehavior: ui.Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _WaveformPainter(
                    samples: widget.clip.samples,
                    peaks: widget.clip.peaks,
                    color: widget.color.withValues(alpha: 0.9),
                    pixelsPerSecond: widget.pixelsPerSecond,
                  ),
                ),
              ),
              Positioned(
                left: 5,
                top: 2,
                right: 5,
                child: Text(
                  widget.clip.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    shadows: [Shadow(blurRadius: 2, color: Colors.black87)],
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

class _WaveformPainter extends CustomPainter {
  final Float32List samples;
  final Float32List peaks;
  final Color color;
  final double pixelsPerSecond;

  _WaveformPainter({
    required this.samples,
    required this.peaks,
    required this.color,
    required this.pixelsPerSecond,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final bool useHighDetail = pixelsPerSecond > 100.0 && samples.isNotEmpty;
    if (!useHighDetail && peaks.isEmpty) return;

    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..isAntiAlias = false;

    final double midY = size.height * 0.54;
    final double halfH = size.height * 0.42;
    final int cols = size.width.ceil();
    final Rect bounds = canvas.getLocalClipBounds();
    final int startX = math.max(0, bounds.left.floor());
    final int endX = math.min(cols, bounds.right.ceil());
    if (startX >= endX) return;

    if (useHighDetail) {
      final int totalSamples = samples.length;
      for (int x = startX; x < endX; x++) {
        final int startS = (x * totalSamples) ~/ cols;
        int endS = ((x + 1) * totalSamples) ~/ cols;
        if (endS <= startS) endS = startS + 1;
        if (endS > totalSamples) endS = totalSamples;

        double mn = 0.0;
        double mx = 0.0;
        for (int i = startS; i < endS; i++) {
          final double v = samples[i];
          if (v < mn) mn = v;
          if (v > mx) mx = v;
        }
        final double y1 = midY - mx * halfH;
        final double y2 = midY - mn * halfH;
        canvas.drawLine(
            Offset(x.toDouble(), y1), Offset(x.toDouble(), y2), paint);
      }
      return;
    }

    final int buckets = peaks.length ~/ 2;
    for (int x = startX; x < endX; x++) {
      final int startB = (x * buckets) ~/ cols;
      int endB = ((x + 1) * buckets) ~/ cols;
      if (endB <= startB) endB = startB + 1;
      if (endB > buckets) endB = buckets;

      double mn = 0.0;
      double mx = 0.0;
      for (int b = startB; b < endB; b++) {
        final double lo = peaks[b * 2];
        final double hi = peaks[b * 2 + 1];
        if (lo < mn) mn = lo;
        if (hi > mx) mx = hi;
      }
      final double y1 = midY - mx * halfH;
      final double y2 = midY - mn * halfH;
      canvas.drawLine(
          Offset(x.toDouble(), y1), Offset(x.toDouble(), y2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.samples != samples ||
      oldDelegate.peaks != peaks ||
      oldDelegate.color != color ||
      oldDelegate.pixelsPerSecond != pixelsPerSecond;
}

class _GridPainter extends CustomPainter {
  final double pixelsPerSecond;

  _GridPainter({required this.pixelsPerSecond});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1.0;
    final subPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.03)
      ..strokeWidth = 1.0;

    final Rect bounds = canvas.getLocalClipBounds();
    final int startSec =
        math.max(0, (bounds.left / pixelsPerSecond).floor() - 1);
    final int endSec =
        math.min((size.width / pixelsPerSecond).ceil(),
            (bounds.right / pixelsPerSecond).ceil() + 1);

    final int subDivs = pixelsPerSecond >= 220
        ? 4
        : (pixelsPerSecond >= 110 ? 2 : 1);

    for (int s = startSec; s <= endSec; s++) {
      final double x = s * pixelsPerSecond;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      if (subDivs > 1 && s < endSec) {
        for (int k = 1; k < subDivs; k++) {
          final double sx = (s + k / subDivs) * pixelsPerSecond;
          canvas.drawLine(Offset(sx, 0), Offset(sx, size.height), subPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      oldDelegate.pixelsPerSecond != pixelsPerSecond;
}
