import 'dart:typed_data';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'file_drop_bridge.dart';

typedef OnFileDropped = void Function(String filename, Uint8List bytes);

class FileDropZone extends StatefulWidget {
  final bool loading;
  final VoidCallback onTapBrowse;
  final OnFileDropped onFileDropped;

  const FileDropZone({
    super.key,
    required this.loading,
    required this.onTapBrowse,
    required this.onFileDropped,
  });

  @override
  State<FileDropZone> createState() => _FileDropZoneState();
}

class _FileDropZoneState extends State<FileDropZone> {
  bool _hovering = false;

  @override
  void initState() {
    super.initState();
    attachFileDropListener(
      onHover: (hovering) {
        if (mounted && _hovering != hovering) {
          setState(() => _hovering = hovering);
        }
      },
      onDrop: (filename, bytes) {
        if (!widget.loading) {
          widget.onFileDropped(filename, bytes);
        }
      },
    );
  }

  @override
  void dispose() {
    detachFileDropListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) {
        if (mounted) setState(() => _hovering = true);
      },
      onDragExited: (_) {
        if (mounted) setState(() => _hovering = false);
      },
      onDragDone: (details) async {
        if (mounted) setState(() => _hovering = false);
        if (widget.loading || details.files.isEmpty) return;
        final file = details.files.first;
        final bytes = await file.readAsBytes();
        widget.onFileDropped(file.name, bytes);
      },
      child: InkWell(
        onTap: widget.loading ? null : widget.onTapBrowse,
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: _hovering ? const Color(0xFF1574F6) : const Color(0xFF93C1FA),
            radius: 14,
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hovering
                    ? const [Color(0xFFDCEBFF), Color(0xFFCDE2FF)]
                    : const [Color(0xFFEAF3FF), Color(0xFFE0EDFF)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2B95FF), Color(0xFF0E68E8)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1574F6).withValues(alpha: 0.30),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(LucideIcons.cloudUpload, color: Colors.white, size: 22),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Drag & Drop an Audio, Video, or Image File Here',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F1D3A)),
                ),
                const SizedBox(height: 3),
                const Text(
                  'or click to browse  •  .wav, .mp3, .m4a, .mpeg, .mp4, .mov, .webm, .jpg, .png, .webp',
                  style: TextStyle(fontSize: 12, color: Color(0xFF4C658F)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      const dash = 6.0;
      const gap = 5.0;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}
