import 'package:flutter/material.dart';

import '../models/lyrics.dart';

class LyricsPanel extends StatefulWidget {
  final String lyrics;
  final double currentTimeSec;
  final bool expanded;
  final ValueChanged<String> onChanged;
  final Future<void> Function() onImport;
  final VoidCallback onClear;
  final ValueChanged<double> onSeekSec;
  final VoidCallback onToggleExpand;
  final VoidCallback onClose;

  const LyricsPanel({
    super.key,
    required this.lyrics,
    required this.currentTimeSec,
    required this.expanded,
    required this.onChanged,
    required this.onImport,
    required this.onClear,
    required this.onSeekSec,
    required this.onToggleExpand,
    required this.onClose,
  });

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  bool _editing = false;
  double _fontSize = 16.0;
  late final TextEditingController _textCtrl;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.lyrics);
  }

  @override
  void didUpdateWidget(covariant LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lyrics != _textCtrl.text) {
      _textCtrl.text = widget.lyrics;
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  String _formatLrcStamp(double timeSec) {
    final int totalTenths = (timeSec * 10).floor();
    final int mins = totalTenths ~/ 600;
    final int secs = (totalTenths ~/ 10) % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final lrcLines = parseLrcLines(widget.lyrics);
    final hasLyrics = widget.lyrics.trim().isNotEmpty;
    const compactConstraints = BoxConstraints(minWidth: 32, minHeight: 32);
    final compactStyle = IconButton.styleFrom(
      minimumSize: const Size(32, 32),
      maximumSize: const Size(36, 36),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0A0A0D),
        border: Border(top: BorderSide(color: Colors.white12)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: const BoxDecoration(
              color: Color(0xFF09090C),
              border: Border(bottom: BorderSide(color: Colors.white10)),
            ),
            child: Row(
              children: [
                Icon(Icons.lyrics_outlined, size: 17, color: primary),
                const SizedBox(width: 6),
                const Text(
                  'Letra',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (lrcLines.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: primary.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      'LRC',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: primary,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (!_editing && hasLyrics) ...[
                  IconButton(
                    tooltip: 'Reducir tamaño de texto',
                    style: compactStyle,
                    constraints: compactConstraints,
                    onPressed: _fontSize > 13
                        ? () => setState(
                              () => _fontSize = (_fontSize - 2).clamp(13, 28),
                            )
                        : null,
                    icon: const Text(
                      'A-',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Aumentar tamaño de texto',
                    style: compactStyle,
                    constraints: compactConstraints,
                    onPressed: _fontSize < 28
                        ? () => setState(
                              () => _fontSize = (_fontSize + 2).clamp(13, 28),
                            )
                        : null,
                    icon: const Text(
                      'A+',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                if (_editing && hasLyrics)
                  IconButton(
                    tooltip: 'Limpiar letra',
                    style: compactStyle,
                    constraints: compactConstraints,
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: Colors.redAccent,
                    ),
                    onPressed: widget.onClear,
                  ),
                IconButton(
                  tooltip: 'Importar letra (.txt / .lrc)',
                  style: compactStyle,
                  constraints: compactConstraints,
                  icon: const Icon(Icons.upload_file_outlined, size: 19),
                  onPressed: widget.onImport,
                ),
                IconButton(
                  tooltip: _editing ? 'Modo lectura' : 'Editar letra',
                  style: compactStyle,
                  constraints: compactConstraints,
                  icon: Icon(
                    _editing ? Icons.visibility_outlined : Icons.edit_outlined,
                    size: 19,
                    color: _editing ? primary : null,
                  ),
                  onPressed: () => setState(() => _editing = !_editing),
                ),
                IconButton(
                  tooltip: widget.expanded ? 'Compactar letra' : 'Ampliar letra',
                  style: compactStyle,
                  constraints: compactConstraints,
                  icon: Icon(
                    widget.expanded
                        ? Icons.close_fullscreen
                        : Icons.open_in_full,
                    size: 18,
                  ),
                  onPressed: widget.onToggleExpand,
                ),
                IconButton(
                  tooltip: 'Cerrar letra',
                  style: compactStyle,
                  constraints: compactConstraints,
                  icon: const Icon(Icons.close, size: 19, color: Colors.white60),
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
          Expanded(
            child: _buildBody(primary, lrcLines, hasLyrics),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    Color primary,
    List<TimedLyricLine> lrcLines,
    bool hasLyrics,
  ) {
    if (_editing) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: TextField(
          controller: _textCtrl,
          expands: true,
          maxLines: null,
          minLines: null,
          textAlignVertical: TextAlignVertical.top,
          style: TextStyle(fontSize: _fontSize, height: 1.5),
          decoration: InputDecoration(
            hintText:
                'Escribe o pega la letra aquí, o importa un archivo .txt / .lrc…',
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 13.5),
            filled: true,
            fillColor: const Color(0xFF111217),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: primary),
            ),
            contentPadding: const EdgeInsets.all(12),
          ),
          onChanged: widget.onChanged,
        ),
      );
    }

    if (!hasLyrics) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.lyrics_outlined,
                size: 32,
                color: Colors.white24,
              ),
              const SizedBox(height: 8),
              const Text(
                'Sin letra todavía',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: widget.onImport,
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    label: const Text('Importar .txt / .lrc'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _editing = true),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Escribir letra'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (lrcLines.isNotEmpty) {
      final activeIdx = activeLrcLineIndex(lrcLines, widget.currentTimeSec);
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: lrcLines.length,
        itemBuilder: (ctx, index) {
          final line = lrcLines[index];
          final isActive = index == activeIdx;
          return InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => widget.onSeekSec(line.timeSec),
            child: Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isActive
                    ? primary.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _formatLrcStamp(line.timeSec),
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      color: isActive ? primary : Colors.white38,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      line.text,
                      style: TextStyle(
                        fontSize: _fontSize,
                        height: 1.4,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w400,
                        color: isActive ? primary : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Align(
        alignment: Alignment.topLeft,
        child: SelectableText(
          widget.lyrics,
          style: TextStyle(
            fontSize: _fontSize,
            height: 1.55,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
