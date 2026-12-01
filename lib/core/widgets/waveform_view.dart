import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

Future<List<double>> _extractPeaksIsolate(String path) async {
  final file = File(path);
  if (!await file.exists()) return const [];
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) return const [];

  const bucketCount = 140;
  final step = math.max(1, bytes.length ~/ bucketCount);
  final peaks = <double>[];

  for (int i = 0; i < bucketCount; i++) {
    final start = i * step;
    if (start >= bytes.length) break;
    final end = math.min(bytes.length, start + step);
    int maxVal = 0;
    for (int j = start; j < end; j += 2) {
      final v = (bytes[j] - 128).abs();
      if (v > maxVal) maxVal = v;
    }
    peaks.add((maxVal / 128.0).clamp(0.08, 1.0));
  }
  return peaks;
}

class WaveformRangeSelector extends StatefulWidget {
  final String filePath;
  final Duration totalDuration;
  final double startFraction;
  final double endFraction;
  final double? playheadFraction;
  final ValueChanged<RangeValues> onRangeChanged;

  const WaveformRangeSelector({
    super.key,
    required this.filePath,
    required this.totalDuration,
    required this.startFraction,
    required this.endFraction,
    this.playheadFraction,
    required this.onRangeChanged,
  });

  @override
  State<WaveformRangeSelector> createState() => _WaveformRangeSelectorState();
}

class _WaveformRangeSelectorState extends State<WaveformRangeSelector> {
  List<double> _peaks = const [];

  @override
  void initState() {
    super.initState();
    _loadPeaks();
  }

  @override
  void didUpdateWidget(covariant WaveformRangeSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _loadPeaks();
    }
  }

  Future<void> _loadPeaks() async {
    final data = await compute(_extractPeaksIsolate, widget.filePath);
    if (mounted) {
      setState(() => _peaks = data);
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final ms = (d.inMilliseconds.remainder(1000) ~/ 100).toString();
    return '$m:$s.$ms';
  }

  @override
  Widget build(BuildContext context) {
    final startDur = Duration(
      milliseconds: (widget.totalDuration.inMilliseconds * widget.startFraction).round(),
    );
    final endDur = Duration(
      milliseconds: (widget.totalDuration.inMilliseconds * widget.endFraction).round(),
    );
    final primary = Theme.of(context).colorScheme.primary;
    final secondary = Theme.of(context).colorScheme.secondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Start: ${_fmt(startDur)}', style: TextStyle(color: primary, fontWeight: FontWeight.w600)),
            Text('End: ${_fmt(endDur)}', style: TextStyle(color: secondary, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 84,
          width: double.infinity,
          child: CustomPaint(
            painter: _WaveformPainter(
              peaks: _peaks,
              startFraction: widget.startFraction,
              endFraction: widget.endFraction,
              playheadFraction: widget.playheadFraction,
              activeColor: primary,
              inactiveColor: Colors.white24,
            ),
          ),
        ),
        RangeSlider(
          values: RangeValues(widget.startFraction, widget.endFraction),
          min: 0.0,
          max: 1.0,
          divisions: 200,
          onChanged: (r) {
            if ((r.end - r.start) >= 0.01) {
              widget.onRangeChanged(r);
            }
          },
        ),
      ],
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> peaks;
  final double startFraction;
  final double endFraction;
  final double? playheadFraction;
  final Color activeColor;
  final Color inactiveColor;

  _WaveformPainter({
    required this.peaks,
    required this.startFraction,
    required this.endFraction,
    required this.playheadFraction,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isNotEmpty) {
      final barWidth = size.width / peaks.length;
      final midY = size.height / 2;

      for (int i = 0; i < peaks.length; i++) {
        final pos = i / peaks.length;
        final selected = pos >= startFraction && pos <= endFraction;
        final paint = Paint()
          ..color = selected ? activeColor : inactiveColor
          ..strokeWidth = math.max(1.5, barWidth * 0.6)
          ..strokeCap = StrokeCap.round;

        final amp = peaks[i] * (size.height * 0.44);
        final x = i * barWidth + barWidth / 2;
        canvas.drawLine(Offset(x, midY - amp), Offset(x, midY + amp), paint);
      }
    }

    if (playheadFraction != null) {
      final px = (playheadFraction!.clamp(0.0, 1.0)) * size.width;
      final headPaint = Paint()
        ..color = Colors.white
        ..strokeWidth = 2.0;
      canvas.drawLine(Offset(px, 0), Offset(px, size.height), headPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.peaks != peaks ||
      oldDelegate.startFraction != startFraction ||
      oldDelegate.endFraction != endFraction ||
      oldDelegate.playheadFraction != playheadFraction;
}